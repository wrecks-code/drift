"""`drift logs` and `drift report`.

logs: the journal of Drift's units since this boot, all of them or the ones named (a part id like
`bar`, a service like `drift-bar` or `drift-bar.service`), `--since` and `-f` passed on.

report: one text file for a bug report. Versions (Drift, Hyprland, Quickshell, the system), `drift
doctor`, the units' states and the last lines of each unit's journal. Settings appear by key only:
every string value of settings.json (the calendar's address among them) is cut out of the whole
text, also where a log line or doctor quoted it; a choice a part offers (`pop`, `always`) is no
personal data and stays. The home folder is written as ~.

report --for-agent: a short Markdown report for a coding agent, about one failed unit:
which unit and why, the versions, its last journal lines and `drift doctor --json`, under the same
cuts. On the clipboard (wl-copy) or, with --print, on stdout. The failure notice's "Copy report"
runs it; with driftUpdates.crashReport on, `drift heal --failed` also writes it to
~/.local/state/drift/last-crash.md for an agent started later. Nothing runs an agent."""
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path

from .common import run
from .paths import DRIFT_SETTINGS, DRIFT_STATE, HOME, REPO
from .registry import all_parts, defaults_of, read_defaults, registry

TAIL = 40
HIDDEN = "«value»"


def drift_units(reg=None):
    """Every unit of Drift's parts (services and their extra units, such as cliphist), in part order."""
    out = []
    for p in all_parts(reg or registry()):
        for u in ([p["service"]] if p.get("service") else []) + p.get("units", []):
            u = u if "." in u else f"{u}.service"
            if u not in out:
                out.append(u)
    return out


def unit_of(name, reg):
    """`bar`, `drift-bar` or `drift-bar.service` -> the unit."""
    if "." in name:
        return name
    for p in all_parts(reg):
        if name == p["id"] and p.get("service"):
            return f"{p['service']}.service"
    return f"{name}.service"


def journal_argv(units, since="", follow=False, lines=0):
    argv = ["journalctl", "--user", "--no-hostname"]
    argv += ["--since", since] if since else ["-b"]
    for u in units:
        argv += ["-u", u]
    if follow:
        argv.append("-f")
    if lines:
        argv += ["-n", str(lines), "--no-pager"]
    return argv


def logs_cmd(names, since="", follow=False):
    reg = registry()
    units = [unit_of(n, reg) for n in names] or drift_units(reg)
    argv = journal_argv(units, since, follow)
    try:
        os.execvp(argv[0], argv)
    except OSError as e:
        print(f"journalctl: {e}", file=sys.stderr)
        return 1


def choices(reg=None):
    """The words Drift's own parts offer as options or ship as defaults ("pop", "always", "dayLong"):
    they are in the code, so cutting them would only garble doctor's lines."""
    words = set()

    def walk(v):
        if isinstance(v, str):
            words.add(v)
        elif isinstance(v, (list, dict)):
            for x in v.values() if isinstance(v, dict) else v:
                walk(x)
    for p in all_parts(reg or registry()):
        words.add(p["id"])  # the bar's layouts name widgets by it
        for d in (p.get("settings") or {}).values():
            if isinstance(d.get("options"), list):
                walk([o.get("value") for o in d["options"]])
        if p.get("store"):
            walk(read_defaults(defaults_of(p))[0] or {})
    return words


def secrets(store):
    """Every string value in the settings store that is no choice of Drift's own, longest first (so
    one inside another goes whole): an address, a name, a path, a feed URL, a title."""
    found, own = set(), choices()

    def walk(v):
        if isinstance(v, dict):
            for x in v.values():
                walk(x)
        elif isinstance(v, list):
            for x in v:
                walk(x)
        elif isinstance(v, str) and len(v.strip()) >= 3 and v not in own:
            found.add(v)
    walk(store)
    return sorted(found, key=len, reverse=True)


def keys_only(store):
    """The store as `id: key, key …` lines, no values."""
    return [f"  {sid}: {', '.join(sorted(v)) if isinstance(v, dict) else '(not a table)'}"
            for sid, v in sorted(store.items()) if not sid.startswith("$")]


def scrub(text, values, home=None):
    for v in values:
        text = text.replace(v, HIDDEN)
    home = str(HOME if home is None else home).rstrip("/")
    # The home as ~, at a path's start only (not /home/anna in /home/annabel).
    return re.sub(re.escape(home) + r"(?=/|\b|$)", "~", text) if home not in ("", "/") else text


def system_name():
    try:
        for line in Path("/etc/os-release").read_text().splitlines():
            if line.startswith("PRETTY_NAME="):
                return line.split("=", 1)[1].strip('"')
    except OSError:
        pass
    return "unknown"


# What this machine runs: Settings → Updates' About card, `drift version --json` and the
# report's Versions block, one list. The DMI fields some firmware leaves at a placeholder.
DMI = Path("/sys/class/dmi/id")
NOT_A_NAME = {"", "none", "default string", "to be filled by o.e.m.", "system product name", "system version", "not applicable", "not specified", "0", "1.0"}
ABOUT = (("computer", "Computer"), ("system", "System"), ("kernel", "Kernel"), ("hyprland", "Hyprland"),
         ("quickshell", "Quickshell"), ("qt", "Qt"), ("drift", "Drift"), ("commit", "Commit"))


def computer_name(dmi=DMI):
    """"Lenovo Example 14 X1": the vendor and the model's name, where the firmware gives the
    name in product_version (Lenovo) and a type number in product_name; "unknown" without DMI."""
    def read(name):
        try:
            text = (dmi / name).read_text().strip()
        except OSError:
            return ""
        return "" if text.lower() in NOT_A_NAME else text
    vendor, name, version = read("sys_vendor"), read("product_name"), read("product_version")
    vendor = vendor.capitalize() if vendor.isupper() and len(vendor) > 4 else vendor
    model = version if version and not version.isdigit() else name
    if vendor and model.lower().startswith(vendor.lower()):
        vendor = ""
    return " ".join(x for x in (vendor, model) if x) or "unknown"


def program_version(argv):
    """The first dotted version in what `argv` prints ("Quickshell 0.3.2 (revision …)" → "0.3.2")."""
    code, text = run(argv, timeout=15)
    m = re.search(r"\d+(?:\.\d+)+", text) if code == 0 else None
    return m.group(0) if m else "not found"


def hyprland_version():
    """The running Hyprland's (`hyprctl version -j`), else the installed one's."""
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        code, text = run(["hyprctl", "version", "-j"], timeout=15)
        try:
            return json.loads(text)["version"] if code == 0 else program_version(["Hyprland", "--version"])
        except (ValueError, KeyError, TypeError):
            pass
    return program_version(["Hyprland", "--version"])


def qt_version():
    """The Qt Quickshell runs on: the file libQt6Core resolves to (no Qt tools needed)."""
    code, text = run(["sh", "-c", 'ldd "$(command -v qs)"'], timeout=15)
    m = re.search(r"=>\s*(\S*libQt6Core\.so\S*)", text) if code == 0 else None
    if m:
        found = re.search(r"\.so\.(\d+\.\d+\.\d+)$", os.path.realpath(m.group(1)))
        if found:
            return found.group(1)
    return program_version(["qtpaths6", "--qt-version"])


def about():
    """{computer, system, kernel, hyprland, quickshell, qt, drift, commit}: what this machine runs."""
    from .update import describe
    code, commit = run(["git", "-C", str(REPO), "rev-parse", "--short", "HEAD"], timeout=15)
    return {"computer": computer_name(), "system": system_name(), "kernel": os.uname().release,
            "hyprland": hyprland_version(), "quickshell": program_version(["qs", "--version"]), "qt": qt_version(),
            "drift": describe(REPO), "commit": commit.strip() if code == 0 else "unknown"}


def about_lines(info):
    return [f"{label}: {info.get(key, '-')}" for key, label in ABOUT]


def report_text(reg=None, doctor_text=None, live=True):
    from .update import describe
    reg = reg or registry()
    try:
        store = json.loads(DRIFT_SETTINGS.read_text())
    except (OSError, ValueError):
        store = {}
    units = drift_units(reg)
    out = [f"Drift report, {time.strftime('%Y-%m-%d %H:%M')}", "",
           "== Versions"]
    out += ["  " + l for l in about_lines(about() if live else {"drift": describe(REPO), "system": system_name()})]
    out += ["", "== drift doctor"]
    if doctor_text is None:
        doctor_text = run([str(REPO / "bin/drift"), "doctor"], timeout=300)[1]
    out += ["  " + l for l in doctor_text.rstrip().splitlines()] + ["", "== Settings (keys only)"] + keys_only(store) + [""]
    if live:
        out.append("== Units")
        out += ["  " + l for l in run(["systemctl", "--user", "list-units", *units, "--all", "--plain", "--no-legend"])[1].rstrip().splitlines()]
        for u in units:
            text = run(journal_argv([u], lines=TAIL), timeout=30)[1].rstrip()
            out += ["", f"== {u}: the last {TAIL} lines of this boot"] + ["  " + l for l in text.splitlines()]
    return scrub("\n".join(out) + "\n", secrets(store))


LAST_CRASH = DRIFT_STATE / "last-crash.md"
AGENT_TAIL = 30


def unit_state(unit):
    """{Description, Result, NRestarts, ActiveState} of a user unit ({} when systemctl does not answer)."""
    code, out = run(["systemctl", "--user", "show", "-p", "Description,Result,NRestarts,ActiveState", unit])
    return dict(l.split("=", 1) for l in out.splitlines() if "=" in l) if code == 0 else {}


def last_failed(reg=None):
    """The Drift unit that is in the failed state, the one that failed last; "" when none is."""
    code, out = run(["systemctl", "--user", "list-units", "--failed", "--plain", "--no-legend", *drift_units(reg or registry())])
    units = [l.split()[0] for l in out.splitlines() if l.split()]
    if not units:
        return ""
    when = {}
    for u in units:
        when[u] = run(["systemctl", "--user", "show", "-p", "InactiveEnterTimestampMonotonic", "--value", u])[1].strip()
    return max(units, key=lambda u: int(when[u]) if when[u].isdigit() else 0)


def agent_text(unit, state=None, versions=None, journal=None, doctor=None, store=None):
    """The report for a coding agent about `unit`, Markdown, cut as report_text is. Every part can
    be given (tests); otherwise it is read from this machine."""
    if store is None:
        try:
            store = json.loads(DRIFT_SETTINGS.read_text())
        except (OSError, ValueError):
            store = {}
    state = unit_state(unit) if state is None and unit else (state or {})
    versions = about_lines(about()) if versions is None else versions
    if journal is None and unit:
        journal = run(journal_argv([unit], lines=AGENT_TAIL), timeout=30)[1]
    if doctor is None:
        doctor = run([str(REPO / "bin/drift"), "doctor", "--json"], timeout=300)[1]
    out = [f"# Drift crash report, {time.strftime('%Y-%m-%d %H:%M')}", "",
           "For a coding agent: read AGENTS.md in the checkout (`drift version` names it) before changing anything. "
           "Restarting the unit or the session interrupts the user: ask first. Settings by key only, no values.", ""]
    if unit:
        out += ["## Failed unit", "", f"- unit: {unit}"]
        out += [f"- {k}: {state[k]}" for k in ("Description", "Result", "NRestarts", "ActiveState") if state.get(k)]
        out.append("")
    else:
        out += ["## Failed unit", "", "None is in the failed state now.", ""]
    out += ["## Versions", ""] + [f"- {l}" for l in versions] + [""]
    if unit:
        out += [f"## The last {AGENT_TAIL} journal lines of {unit}", "", "```text", (journal or "").rstrip(), "```", ""]
    out += ["## drift doctor --json", "", "```json", (doctor or "").rstrip(), "```", ""]
    return scrub("\n".join(out), secrets(store))


def write_last_crash(text, path=None):
    """last-crash.md for an agent started later (driftUpdates.crashReport)."""
    from .helpers import write_atomic
    path = path or LAST_CRASH
    path.parent.mkdir(parents=True, exist_ok=True)
    write_atomic(path, text)
    return path


def agent_cmd(unit="", show=False):
    """`drift report --for-agent [--unit u] [--print]`."""
    unit = unit_of(unit, registry()) if unit else last_failed()
    text = agent_text(unit)
    if show:
        sys.stdout.write(text)
        return 0
    try:
        r = subprocess.run(["wl-copy"], input=text, text=True, capture_output=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired) as e:
        print(f"not copied ({e}); `drift report --for-agent --print` prints it", file=sys.stderr)
        return 1
    if r.returncode:
        print(f"not copied: {r.stderr.strip() or r.returncode}; `drift report --for-agent --print` prints it", file=sys.stderr)
        return 1
    print(f"copied a report on {unit or 'no failed unit'} ({len(text.splitlines())} lines): paste it into your agent. Settings by key only, no values.")
    return 0


def report_cmd(path=""):
    target = Path(path) if path else HOME / f"drift-report-{time.strftime('%Y%m%d-%H%M')}.txt"
    from .paths import LIVE
    text = report_text(live=LIVE)
    target.write_text(text)
    print(f"wrote {target} ({len(text.splitlines())} lines): settings by key only, no values. Read it before you send it.")
    return 0
