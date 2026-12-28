"""`drift lint`: the programs Drift runs against what it declares.

Two rules:
- **Declared:** a program in a command (a QML `command:`, `execDetached`, `Launch.app`, a Python
  `subprocess` or `run` call, a Lua `exec_cmd`) of a part or of `bin/drift_lib` is a deps.json program, a
  program of the base system (BASE) or Drift's own. Without the entry `drift deps` cannot name it on a
  machine that lacks it, and nothing says why a click does nothing.
- **Needed:** a part whose files name a deps.json program has that entry in its part.json `needs`, so
  a part's folder takes what it runs with it. `kit/` is left out: the parts that use a kit piece name
  what it runs (the core part would otherwise need every program of every service). Hyprland's and
  Quickshell's programs (SESSION) are the session itself: no part names them for `hyprctl` or `qs`. A
  shell helper's words are all read (its own commands are too free-form to find).

A line that names a program it does not run (a window rule's class, a process it only looks for)
says so: `needs-exempt: <why>` on the line or in the comment right above it.
"""
import re
from functools import lru_cache

from . import common
from .common import exempt_mark, load_json, rel, report
from .paths import KIT, REPO
from .registry import all_parts, part_files

# The base system every machine has: systemd, coreutils, util-linux, procps, git, the shells, grep/sed/
# awk/find, Python, glibc's getent, fontconfig's fc-list (fonts are what fontconfig finds).
BASE = set("""
systemctl systemd-run systemd-inhibit systemd-cat systemd-notify systemd-path journalctl loginctl busctl
timedatectl localectl hostnamectl udevadm
sh bash env sleep rm mv cp cat ls ln mkdir rmdir touch date stat readlink realpath basename dirname head
tail sort uniq wc tr cut tee printf echo true false test nproc id nice mktemp sha1sum sha256sum base64
chmod df du timeout kill sync stty seq
lsblk findmnt flock setsid setpriv rfkill logger ionice renice mount umount
ps pgrep pkill pidof free uptime
git grep sed awk find xargs which python3 getent fc-list sudo
""".split())
# Programs that come with a driver or a game and are asked only where they exist.
WHERE_PRESENT = {
    "nvidia-smi": "comes with the NVIDIA driver; GPU load only where it is installed",
}
SESSION = {"hyprland", "quickshell"}
# Files of the core part that run for another part: their programs are that part's `needs`.
FOR_PART = {
    "hypr/drift/games.lua": "games",  # Hyprland's half of drift · Games, active only while Games is on
}
DRIFT_OWN = re.compile(r"^(?:drift|drift-[\w-]+|qs)$")
LANGS = {".qml": "js", ".js": "js", ".py": "py", ".lua": "lua", ".sh": "sh"}
# Command positions in QML, JS and Python: the first literal of the list a command is made of.
COMMAND = re.compile(r"(?:\bcommand\s*[:=]|execDetached\(|Launch\.app\(|\.exec\(|subprocess\.\w+\(|(?<![\w.])run\(|Popen\(|"
                     r"\bargv\s*=|\bcmd\s*=)\s*\[\s*[\"']([A-Za-z/~$][^\"'\s]*)[\"']")
LUA_EXEC = re.compile(r"exec_cmd\(\s*(?:\[\[|\")([^\"\]]*)")
WORD = re.compile(r"(?<![\w.+/$-])([A-Za-z][\w+-]*)(?![\w.+-])")
EXEMPT = "needs-exempt:"
COMMENT = {"js": re.compile(r"(?:^|\s)//.*$"), "py": re.compile(r"(?:^|\s)#.*$"),
           "sh": re.compile(r"(?:^|\s)#.*$"), "lua": re.compile(r"(?:^|\s)--.*$")}
# Words of the shell that are not programs.
SHELL_WORDS = {"if", "then", "else", "elif", "fi", "for", "while", "do", "done", "case", "esac", "command",
               "test", "[", "exit", "return", "local", "export", "set", "wait", "trap", "cd", "read", "eval"}


def lang(f):
    if f.suffix in LANGS:
        return LANGS[f.suffix]
    first = f.read_text(errors="ignore").split("\n", 1)[0]
    return "py" if "python" in first else "sh" if first.startswith("#!") and "sh" in first else None


def programs(data):
    """{program: deps.json entry} for every program an entry checks or lists under `commands`."""
    out = {}
    for e in data.get("deps", []):
        for c in [e.get("check", {}).get("command")] + list(e.get("commands", [])):
            if c:
                out[c] = e
    return out


@lru_cache(maxsize=None)
def lines(f, kind):
    """[(number, line without its comment, whether it is exempt)] for a file."""
    return list(numbered(f, kind))


def numbered(f, kind):
    raw = f.read_text(errors="ignore").splitlines()
    for i, line in enumerate(raw):
        exempt = bool(exempt_mark(line, "needs") or (i and exempt_mark(raw[i - 1], "needs")
                                                       and COMMENT[kind].sub("", raw[i - 1]).strip() == ""))
        yield i + 1, COMMENT[kind].sub("", line), exempt


STRING = re.compile(r"\"((?:[^\"\\]|\\.)*)\"|'((?:[^'\\]|\\.)*)'|\[\[(.*?)\]\]")
WHICH = re.compile(r"which\(\s*[\"']([\w.+-]+)[\"']")


def shell_commands(text):
    """The first word of each command of a line of shell (a Lua `exec_cmd`): after ; && || | $( exec,
    then, else; assignments and the shell's own words left out."""
    out = []
    for piece in re.split(r";|&&|\|\||\||\$\(|(?<![\w-])(?:then|else|exec)(?![\w-])", text):
        words = [w for w in piece.split() if not re.match(r"^\w+=", w)]
        if words and re.fullmatch(r"[A-Za-z/~$][\w./~${}+-]*", words[0]) and words[0] not in SHELL_WORDS:
            out.append(words[0])
    return out


def commands_in(f, kind):
    """(line number, program) for what a QML, JS, Python or Lua file runs in a command position. Shell
    helpers are left out: what they run is read word for word (`named_in`)."""
    for n, line, exempt in lines(f, kind):
        if exempt or kind == "sh":
            continue
        if kind == "lua":
            for m in LUA_EXEC.finditer(line):
                for p in shell_commands(re.sub(r"^sh -c '", "", m.group(1))):
                    yield n, p
            continue
        for m in COMMAND.finditer(line):
            if kind == "py" or not m.group(0).startswith("run("):
                yield n, m.group(1)


def named_in(f, kind, progs):
    """(line number, program) for the deps.json programs a file names where it could run them: words in
    the strings of QML, JS and Lua, the commands and `which()` of Python, every word of a shell helper."""
    for n, line, exempt in lines(f, kind):
        if exempt:
            continue
        if kind == "py":
            found = [m.group(1) for m in COMMAND.finditer(line)] + WHICH.findall(line)
        elif kind == "sh":
            found = WORD.findall(line)
        else:
            found = [w for m in STRING.finditer(line) for w in WORD.findall(m.group(1) or m.group(2) or m.group(3) or "")]
        for w in found:
            if w in progs:
                yield n, w


def known(p, progs):
    name = p.rsplit("/", 1)[-1]
    return p in BASE or name in BASE or p in progs or name in progs or p in WHERE_PRESENT \
        or bool(DRIFT_OWN.match(name)) or p.startswith(("~/", "$HOME", "${HOME}"))


def lint_programs(reg):
    before = common.fails
    data, err = load_json(REPO / "deps.json")
    if data is None:
        return  # lint_deps names it
    progs = programs(data)
    # Mentions count for `needs` only for the programs a part runs, not the tools of drift test.
    # Nor an optional program: no part needs it, what uses it checks for it first.
    named = {p: e for p, e in progs.items() if e.get("group") not in ("test", "dev") and e["id"] not in SESSION and not e.get("optional")}
    files = runs = 0

    def declared(f, kind, own=()):
        nonlocal runs
        for n, prog in commands_in(f, kind):
            runs += 1
            if not known(prog, progs) and prog not in own:
                report("FAIL", f"{rel(f)}:{n}: runs {prog!r}, which deps.json does not have (add it, with the parts "
                               f"that need it; base system programs: lint_programs.BASE)")

    for f in sorted((REPO / "bin/drift_lib").glob("*.py")):
        files += 1
        declared(f, "py")
    parts = all_parts(reg)
    needs = {p["id"]: set(p.get("needs", [])) for p in parts}
    missing = {}
    for p in parts:
        own = set(p.get("helpers", []))
        for f in part_files(p, (".qml", ".js", ".py", ".lua", ".sh", "")):
            kind = lang(f)
            if not kind:
                continue
            files += 1
            declared(f, kind, own)
            if KIT in f.parents:
                continue
            pid = FOR_PART.get(rel(f), p["id"])
            for n, prog in named_in(f, kind, named):
                if named[prog]["id"] not in needs.get(pid, ()):
                    missing.setdefault((pid, named[prog]["id"]), f"{rel(f)}:{n}")
    for (pid, dep), where in sorted(missing.items()):
        report("FAIL", f"parts/{pid}/part.json: needs no {dep!r}, which {where} runs (add it to `needs`, "
                       f"or `{EXEMPT} <why>` on a line that names a program it does not run)")
    if common.fails == before:
        report("ok", f"programs: {runs} commands in {files} files are in deps.json or the base system, "
                     "and each part names what it runs in its `needs`")
