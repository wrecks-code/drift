"""Output (report and its counters), running commands, reading JSON."""
import json
import os
import re
import subprocess
import threading
from pathlib import Path

from .paths import HOME, REPO


quiet = False
# `--json`: reports are collected in `items` instead of printed (drift doctor --json).
json_out = False
fails = 0
warns = 0
items = []
_lock = threading.Lock()
# Fails reported by the current thread: which of `drift test`'s parallel suites failed.
local = threading.local()


def fix(*argv, root=False):
    """What repairs a problem: a command, run by `drift doctor --fix` and Settings → Updates'
    Fix button. `root`: it needs root (the password dialog); doctor --fix only names those."""
    return {"argv": list(argv), "root": root}


def report(level, msg, fix=None):
    global fails, warns
    with _lock:
        if level == "FAIL":
            fails += 1
            local.fails = getattr(local, "fails", 0) + 1
        elif level == "WARN":
            warns += 1
        items.append({"level": level, "text": msg, **({"fix": fix} if fix else {})})
        if json_out:
            return
        if quiet and level == "ok":
            return
        print(f"{level:4}  {msg}", flush=True)


def run(cmd, timeout=30, env=None):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=env)
        return r.returncode, r.stdout + r.stderr
    except (OSError, subprocess.TimeoutExpired) as e:
        return 99, str(e)


# Set by git for hooks (the pre-commit hook runs `drift test`): they would point every git call at
# the repo being committed to, whatever its -C or cwd says.
GIT_LOCATION = ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_OBJECT_DIRECTORY",
                "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_PREFIX", "GIT_NAMESPACE")


def git_env(**extra):
    """os.environ without the variables that tie git to another repo."""
    env = {k: v for k, v in os.environ.items() if k not in GIT_LOCATION}
    env.update(extra)
    return env


def load_json(path):
    try:
        return json.loads(path.read_text()), None
    except (OSError, ValueError) as e:
        return None, str(e)


def rel(path):
    for base, label in ((REPO, ""), (HOME, "~/")):
        try:
            return label + str(Path(path).relative_to(base))
        except ValueError:
            pass
    return str(path)


# The one parser of exemption marks: `<kind>-exempt: <why>` on the line it excuses or
# on a comment line before it, `<kind>-exempt-file: <why>` for a whole file. Group 1 is the kind,
# 2 `-file`, 3 the reason. lint.py, lint_programs.py (needs) and lint_surfaces.py (registry) read it.
EXEMPT_MARK = re.compile(r"\b([a-z]+)-exempt(-file)?\b(?::[ \t]*(\S.*))?")


def exempt_mark(line, kind):
    """The `<kind>-exempt:` mark on one line (its match), or None."""
    if "-exempt" not in line:
        return None
    return next((m for m in EXEMPT_MARK.finditer(line)
                 if m.group(1) == kind and not m.group(2) and line.startswith(":", m.start() + len(kind) + len("-exempt"))), None)
