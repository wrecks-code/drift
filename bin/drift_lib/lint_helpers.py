"""`drift lint`: the helper programs read settings, log and are checked the same way.

- **Settings:** a helper (a program outside bin/drift_lib/ and tests/) reads settings.json only
  through drift_lib.settings (`conf`, `typed`, `load_store`), shell helpers through `drift settings
  get`: a `json.load` of settings.json of its own is a FAIL.
- **Logging:** one form for every helper, `<name>: <text>` on stderr: drift_lib.helpers.log in
  Python, `drift_log` (bin/drift_lib/log.sh) in shell. A `def log(` of its own, `logger` or
  `systemd-cat` in a helper is a FAIL.
- **Shell:** shellcheck over every shell helper (tests/ aside: the showcase scripts are the tests'
  own), when it is installed (deps.json, test group); a finding is fixed or carries a
  `# shellcheck disable=SC<n> # <why>` line.
"""
import re
import shutil
import subprocess

from . import common
from .common import rel, report
from .paths import REPO

RAW_READ = re.compile(r"json\.loads?\(.*(settings\.json|\bSETTINGS\b)")
OWN_LOG = re.compile(r"^def log\(")
SHELL_LOG = re.compile(r"^\s*[^#]*\b(logger|systemd-cat)\b")
LOG_SH = REPO / "bin/drift_lib/log.sh"


def kind(f, text):
    """"python", "shell" or None for a file of the repo."""
    first = text.split("\n", 1)[0]
    if f.suffix == ".py" or (first.startswith("#!") and "python" in first):
        return "python"
    if f.suffix == ".sh" or (first.startswith("#!") and re.search(r"\b(ba)?sh$", first)):
        return "shell"
    return None


def helpers(files, read_text, root=REPO):
    """[(file, kind, text)] of the helper programs: outside bin/drift_lib/ and tests/."""
    out = []
    for f in files:
        r = f.relative_to(root).parts
        if f.is_symlink() or not f.is_file() or r[0] in ("tests", "docs") or r[:2] == ("bin", "drift_lib"):
            continue
        try:
            text = read_text(f)
        except (OSError, UnicodeDecodeError):
            continue
        k = kind(f, text)
        if k:
            out.append((f, k, text))
    return out


def shell_files(files, read_text, root=REPO):
    """The shell helpers and bin/drift_lib/log.sh: what shellcheck reads."""
    out = [f for f, k, _ in helpers(files, read_text, root) if k == "shell"]
    return out + [LOG_SH] if LOG_SH.is_file() else out


def lint_helpers(files, read_text, root=REPO):
    before = common.fails
    found = helpers(files, read_text, root)
    for f, k, text in found:
        for i, line in enumerate(text.splitlines(), 1):
            if k == "python" and RAW_READ.search(line):
                report("FAIL", f"{rel(f)}:{i}: reads settings.json itself; use drift_lib.settings (conf, typed, load_store)")
            if k == "python" and OWN_LOG.search(line):
                report("FAIL", f"{rel(f)}:{i}: a log() of its own; use drift_lib.helpers.log (log = partial(log, \"<name>\"))")
            if k == "shell" and SHELL_LOG.search(line):
                report("FAIL", f"{rel(f)}:{i}: logs through {SHELL_LOG.search(line).group(1)} itself; use drift_log (bin/drift_lib/log.sh)")
    shells = shell_files(files, read_text, root)
    if shutil.which("shellcheck") is None:
        report("ok", f"shell helpers: shellcheck is not installed, the {len(shells)} scripts went unchecked (`drift deps`, test group)")
    else:
        r = subprocess.run(["shellcheck", "-x", "-f", "gcc", *map(str, shells)], cwd=root, capture_output=True, text=True)
        for line in (r.stdout + r.stderr).splitlines():
            report("FAIL", f"shellcheck: {line.replace(str(root) + '/', '')}")
    if common.fails == before:
        report("ok", f"helpers: {len(found)} programs read settings through drift_lib.settings and log one way; "
               f"shellcheck finds nothing in {len(shells)} shell scripts")
