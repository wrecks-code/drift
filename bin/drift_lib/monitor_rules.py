"""Which `hl.monitor` rules of the Hyprland config win (shared by drift-displays and `drift
doctor`): the files the config runs, in Hyprland's order (require, pcall(require), dofile), every
`hl.monitor({…})` in them, and the rules of later files that override monitors.lua."""
import re
from pathlib import Path


def blocks(text):
    """Every `hl.monitor({…})` that is not commented out: (start, end, {key: Lua source})."""
    found = []
    for m in re.finditer(r"hl\.monitor\s*\(\s*\{", text):
        if "--" in text[text.rfind("\n", 0, m.start()) + 1:m.start()]:
            continue
        depth, quote, i = 1, "", m.end()
        while i < len(text) and depth:
            c = text[i]
            if quote:
                if c == "\\":
                    i += 1
                elif c == quote:
                    quote = ""
            elif c in "\"'":
                quote = c
            elif c == "-" and text.startswith("--", i):
                i = text.find("\n", i)
                if i < 0:
                    i = len(text)
            else:
                depth += (c == "{") - (c == "}")
            i += 1
        close = re.compile(r"\s*\)").match(text, i)
        if depth or not close:
            continue
        body = re.sub(r"--[^\n\"']*$", "", text[m.end():i - 1], flags=re.M)
        pairs = re.findall(r"""(\w+)\s*=\s*("(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\{[^{}]*\}|[^,\n}]+)""", body)
        found.append((m.start(), close.end(), {k: v.strip() for k, v in pairs}))
    return found


def description(m):
    return re.sub(r"\s*\([A-Za-z]+-[\w-]+\)$", "", m["description"])


REPO_HYPR = Path(__file__).resolve().parents[2] / "hypr"
LOADS = re.compile(r"""\b(?:(require)\s*\(?\s*|pcall\s*\(\s*(require)\s*,\s*|(dofile)\s*\(\s*)(?:"((?:\\.|[^"\\\n])*)"|'((?:\\.|[^'\\\n])*)')""")
STRING = re.compile(r""""((?:\\.|[^"\\\n])*)"|'((?:\\.|[^'\\\n])*)'""")
BLOCK = re.compile(r"\b(if|while|for|do|function|repeat|until|end)\b")
OUTPUT = re.compile(r"""\boutput\s*=\s*((?:"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|[^,\n}"'])+)""")


def without_comments(text):
    """The Lua source with its comments blanked out; offsets and line numbers stay."""
    out, i, quote = [], 0, ""
    while i < len(text):
        c = text[i]
        if quote:
            if c == "\\":
                out.append(text[i:i + 2])
                i += 2
                continue
            if c in (quote, "\n"):
                quote = ""
        elif c in "\"'":
            quote = c
        elif text.startswith("--", i):
            long = re.match(r"--\[(=*)\[", text[i:])
            if long:
                end = text.find("]" + long.group(1) + "]", i)
                end = len(text) if end < 0 else end + len(long.group(1)) + 2
            else:
                end = text.find("\n", i)
                end = len(text) if end < 0 else end
            out.append(re.sub(r"[^\n]", " ", text[i:end]))
            i = end
            continue
        out.append(c)
        i += 1
    return "".join(out)


def guarded(text, at):
    """Whether the code at `at` may not run when the file loads: it is inside an `if` or a `while`,
    in a function passed as an argument (a callback: `hl.on(…, function() … end)`), or in a named
    function the file never calls. A `do` block, a `for` loop and a function the file calls run."""
    code = STRING.sub(lambda m: " " * len(m.group(0)), text)
    stack, loop = [], False
    for m in BLOCK.finditer(code, 0, at):
        word = m.group(1)
        if word in ("while", "for"):
            stack.append(word == "while")
            loop = True
        elif word == "do":
            if not loop:
                stack.append(False)
            loop = False
        elif word == "if":
            stack.append(True)
        elif word == "repeat":
            stack.append(False)
        elif word == "function":
            stack.append(not called(code, m.start()))
        elif stack:
            stack.pop()
    return any(stack)


def called(code, at):
    """Whether the function whose `function` keyword is at `at` runs when the file loads: it has a
    name and the file calls it by that name somewhere else."""
    before = code[:at].rstrip()
    if before.endswith(("(", ",")):
        return False
    after = re.match(r"function\s+([\w.:]+)", code[at:])
    assigned = re.search(r"([\w.]+)\s*=\s*$", before)
    name = after.group(1) if after else assigned.group(1) if assigned else ""
    calls = re.compile(r"(?<![\w.:])" + re.escape(name) + r"\s*\(").finditer(code, at + len("function"))
    return bool(name) and any(not re.search(r"function\s+$", code[:c.start()]) for c in calls)


def text_of(m):
    return m.group(1) if m.group(1) is not None else m.group(2)


def selectors(source, strings):
    """The `output` values a rule can have. A plain string is itself; one built at runtime
    (`"desc:" .. m.desc` in a loop over a table) can be any string literal of its file."""
    source = source.strip()
    head = STRING.match(source)
    if head and head.end() == len(source):
        return [text_of(head)]
    if head and text_of(head).startswith("desc:") and source[head.end():].lstrip().startswith(".."):
        return [text_of(head) + s for s in strings if len(s) >= 8]
    return [s for s in strings if s]


def selects(selector, m):
    """Hyprland's own test (CMonitor::matchesStaticSelector), without the empty `desc:`."""
    if selector.startswith("desc:"):
        wanted = selector[5:].strip()
        return bool(wanted) and description(m).startswith(wanted)
    return selector == m["name"]


def module_files(name, base):
    """The files `require(name)` runs, as Hyprland finds them; [] for one it does not find there."""
    if name.startswith(("/", "./", "../", "~/")):
        path = Path(name).expanduser() if name.startswith("~/") else base / name
        if any(c in name for c in "*?["):
            return sorted(p for p in path.parent.glob(path.name) if p.is_file())
        candidates = [path, Path(str(path) + ".lua"), path / "init.lua"]
    else:
        stem = base / name.replace(".", "/")
        candidates = [Path(str(stem) + ".lua"), stem / "init.lua"]
    return [p for p in candidates if p.is_file()][:1]


def load_order(entry):
    """Every file the config runs and every `hl.monitor` in it, in the order Hyprland runs them:
    ("file", path, None, None) and ("rule", path, line, (output source, the file's strings, the
    rule's {key: Lua source}, whether it may not run: see guarded))."""
    base, loaded, events = entry.parent, {entry.resolve()}, []

    def follow(path, depth):
        try:
            text = without_comments(path.read_text())
        except (OSError, UnicodeDecodeError):
            return
        events.append(("file", path, None, None))
        strings = [text_of(s) for s in STRING.finditer(text)]
        found = [(m.start(), m) for m in LOADS.finditer(text)]
        found += [(a, (a, b)) for a, b, _ in blocks(text)]
        keys = {a: r for a, _, r in blocks(text)}
        for at, what in sorted(found, key=lambda f: f[0]):
            if isinstance(what, tuple):
                output = OUTPUT.search(text, at, what[1])
                if output:
                    events.append(("rule", path, text.count("\n", 0, at) + 1,
                                   (output.group(1), strings, keys[at], guarded(text, at))))
                continue
            dofile = bool(what.group(3))
            for f in module_files(what.group(4) if what.group(4) is not None else what.group(5), base):
                if depth > 20 or (not dofile and f.resolve() in loaded):
                    continue
                loaded.add(f.resolve())
                follow(f, depth + 1)

    follow(entry, 0)
    return events


def drifts_own(path, hypr):
    """Drift's module (drift.lua, drift/) and monitors.lua itself."""
    try:
        first = path.relative_to(hypr).parts[:1]
    except ValueError:
        first = ()
    return first in (("drift.lua",), ("drift",), ("monitors.lua",)) or path.resolve().is_relative_to(REPO_HYPR)


def overrides(monitors, hypr):
    """{description: where the last rule for that monitor is} for rules in other files of the
    Hyprland config in the folder `hypr` that load after its monitors.lua: {"file", "name": path
    from ~/.config/hypr, "path": with ~, "line", "maybe", "rule"}. A rule that always runs comes
    first; one that may not run (`maybe`, see guarded) is named only for a monitor no such rule
    names. Empty when the config does not load monitors.lua."""
    hypr = Path(hypr)
    entry = hypr / "hyprland.lua"
    if not entry.is_file():
        return {}
    events, mine = load_order(entry), (hypr / "monitors.lua").resolve()
    start = next((i for i, (kind, path, _, _) in enumerate(events) if kind == "file" and path.resolve() == mine), None)
    if start is None:
        return {}
    sure, maybe = {}, {}
    for kind, path, line, rule in events[start + 1:]:
        if kind != "rule" or drifts_own(path, hypr):
            continue
        output, strings, keys, guard = rule
        names = selectors(output, strings)
        found = maybe if guard else sure
        for m in monitors:
            # The file whose rule is last wins; its first rule for the monitor is the one to show.
            if any(selects(s, m) for s in names) and found.get(description(m), {}).get("file") != str(path):
                home = Path.home()
                found[description(m)] = {
                    "file": str(path),
                    "name": str(path.relative_to(hypr)) if path.is_relative_to(hypr) else path.name,
                    "path": "~/" + str(path.relative_to(home)) if path.is_relative_to(home) else str(path),
                    "line": line,
                    "maybe": guard,
                    "rule": keys,
                }
    return {**maybe, **sure}
