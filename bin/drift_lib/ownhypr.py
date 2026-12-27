"""The user's own Hyprland files (hyprland.lua and what it requires, Drift's module left out): what
in them does again what Drift already does. Plain-text reading only, the files are never run."""
import re
from pathlib import Path

from .helpers import REQUIRE

# hl.on("hyprland.start", …) / hl.on("window.open", …)
ON = re.compile(r"""hl\.on\s*\(\s*["']([\w.]+)["']""")
# A Lua string literal: "…", '…' or [[…]] (also [=[…]=]).
STRING = re.compile(r"""\[(=*)\[(.*?)\]\1\]|"((?:\\.|[^"\\\n])*)"|'((?:\\.|[^'\\\n])*)'""", re.S)
# hl.bind / Drift's helpers whose first argument is the key; hl.unbind gives a key back to the user.
BINDERS = r"hl\.bind|drift\.run"
COMMENT = re.compile(r"""--\[(=*)\[.*?\]\1\]|--[^\n]*|\[(=*)\[.*?\]\2\]|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'""", re.S)
MODS = {"SUPER": "SUPER", "WIN": "SUPER", "MOD4": "SUPER", "LOGO": "SUPER", "META": "SUPER",
        "CTRL": "CTRL", "CONTROL": "CTRL", "ALT": "ALT", "MOD1": "ALT", "SHIFT": "SHIFT"}


def own_files(hypr):
    """hyprland.lua and every module it requires, directly or through its own files, in the order
    first met; Drift's module (drift, drift.*) and what it requires are not followed."""
    out, seen, todo = [], set(), ["hyprland"]
    while todo:
        name = todo.pop(0)
        f = hypr / (name.replace(".", "/") + ".lua")
        if name in seen or name == "drift" or name.startswith("drift.") or not f.is_file():
            continue
        seen.add(name)
        out.append(f)
        todo += [n for n in REQUIRE.findall(code(f.read_text())) if n not in seen]
    return out


def code(text):
    """The text with Lua comments blanked out (strings kept, line numbers kept)."""
    out, i = [], 0
    while i < len(text):
        m = COMMENT.search(text, i)
        if not m:
            out.append(text[i:])
            break
        out.append(text[i:m.start()])
        s = m.group(0)
        out.append(re.sub(r"[^\n]", " ", s) if s.startswith("--") else s)
        i = m.end()
    return "".join(out)


def call_end(text, open_at):
    """The index after the ")" that closes the "(" at `open_at` (strings skipped), or len(text)."""
    depth, i = 0, open_at
    while i < len(text):
        m = STRING.match(text, i)
        if m:
            i = m.end()
            continue
        if text[i] == "(":
            depth += 1
        elif text[i] == ")":
            depth -= 1
            if depth == 0:
                return i + 1
        i += 1
    return len(text)


def line_of(text, at):
    return text.count("\n", 0, at) + 1


def handlers(text, event):
    """[(start, end)] of every hl.on(event, …) call in `text`."""
    out = []
    for m in ON.finditer(text):
        if m.group(1) == event:
            out.append((m.start(), call_end(text, text.index("(", m.start()))))
    return out


def first_string(call):
    """The first string literal in a call's text, or None when its first argument is not one."""
    m = re.match(r"\s*\(\s*", call)
    s = STRING.match(call, m.end()) if m else None
    return next(g for g in s.groups()[1:] if g is not None) if s else None


def norm_key(key):
    """"SUPER + SHIFT + t" and "SHIFT+SUPER+T" are one key."""
    bits = [b.strip() for b in key.split("+") if b.strip()]
    if not bits:
        return key
    mods = sorted({MODS.get(b.upper(), b.upper()) for b in bits[:-1]})
    last = bits[-1].upper() if len(bits[-1]) == 1 else bits[-1]
    return " + ".join(mods + [last])


def binds(text, names=BINDERS):
    """[(key, line, call text)] of the binds in `text` whose key is a string literal."""
    out = []
    for m in re.finditer(rf"(?<![\w.])(?:{names})\s*(?=\()", text):
        open_at = m.end()
        call = text[open_at:call_end(text, open_at)]
        key = first_string(call)
        if key is not None:
            out.append((key, line_of(text, m.start()), call))
    return out


def drift_keys(module):
    """The keys Drift binds outright (`hl.bind`, `drift.run`): a second bind of one runs both. Not
    the basic window and workspace keys, wheel and swap keys included (drift.bind_free: yours if you
    bind them), and not the non-consuming helpers (a Tab or Alt release: everyone gets it). The
    parts' own keys too: binds.lua binds their part.json `keys`."""
    from .partlua import entries
    from .registry import registry
    keys = {norm_key(k["key"]) for k in entries(registry())[0]}
    for f in sorted(module.glob("*.lua")):
        text = code(f.read_text())
        for key, _, call in binds(text):
            if not re.search(r"non_consuming\s*=\s*true", call):
                keys.add(norm_key(key))
    return keys


def starts(text):
    """[(line, command)] of hl.exec_cmd calls with a literal command inside a hyprland.start
    handler. A command held in a variable (a script path) is not read: nothing to say about it."""
    out = []
    for a, b in handlers(text, "hyprland.start"):
        part = text[a:b]
        for m in re.finditer(r"hl\.exec_cmd\s*(?=\()", part):
            call = part[m.end():call_end(part, m.end())]
            literal = STRING.search(call)
            if not literal:
                continue
            cmd = next(g for g in literal.groups()[1:] if g is not None).strip()
            if "drift-" in cmd:  # Drift's own (drift-autostart, drift-session)
                continue
            out.append((line_of(text, a + m.start()), cmd))
    return out


def moves(text):
    """[line] of every hl.on("window.open", …) that moves a window to a workspace."""
    return [line_of(text, a) for a, b in handlers(text, "window.open")
            if re.search(r"hl\.dsp\.window\.move\s*\(\s*\{[^}]*\bworkspace\s*=", text[a:b])]


def program(cmd):
    """The program a command starts, for the report ("sleep 3 && code" -> "code")."""
    for piece in reversed(re.split(r"&&|;|\|\|", cmd)):
        words = [w for w in piece.replace('"', " ").split() if "=" not in w]
        if words and words[0] not in ("sleep", "exec", "env", "nohup", "bash", "sh", "-c"):
            return Path(words[0]).name
    return cmd.split()[0] if cmd.split() else cmd


def findings(hypr, module):
    """{"autostart": [...], "moves": [...], "keys": [...]}, each item (file, line, what)."""
    found = {"autostart": [], "moves": [], "keys": []}
    taken = drift_keys(module) if module.is_dir() else set()
    texts = {f: code(f.read_text()) for f in own_files(hypr)}
    # A key you hl.unbind anywhere in your files is yours on purpose (hypr/drift.lua says how).
    given_back = {norm_key(k) for t in texts.values() for k, _, _ in binds(t, r"hl\.unbind")}
    for f, text in texts.items():
        for line, cmd in starts(text):
            found["autostart"].append((f, line, program(cmd)))
        for line in moves(text):
            found["moves"].append((f, line, ""))
        for key, line, _ in binds(text, r"hl\.bind"):
            if norm_key(key) in taken and norm_key(key) not in given_back:
                found["keys"].append((f, line, key))
    return found
