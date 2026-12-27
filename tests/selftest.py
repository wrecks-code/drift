#!/usr/bin/python3
"""Self-test for `drift`: install a copy of the repo into a fake home, break it in every way
lint and doctor must notice, scaffold new parts and check they come out healthy, install the
run the migration.

Hermetic: a copy of the repo and a fake $HOME; never the live ones.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SRC = Path(__file__).resolve().parents[1]
IGNORE = shutil.ignore_patterns(".git", ".claude", "usage.json", "recent.json", "launches.json", "pins.json", "*.tmp", "__pycache__")
def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2))


def sandbox(install=True, parts=None):
    """(root, repo, home): a copy of the repo and a fake home with a settings store, optionally installed."""
    root = Path(tempfile.mkdtemp(prefix="drift-test-"))
    repo, home = root / "repo", root / "home"
    shutil.copytree(SRC, repo, symlinks=True, ignore=IGNORE)
    store = {"$version": 1, "driftStyle": {"style": "pop", "speed": 100, "cascade": False},
             "driftPerformanceMonitor": {"cpuShow": "always", "gpuShow": "always", "ramShow": "always", "ramThreshold": 60}}
    write(home / ".config/drift/settings.json", store)
    if install:
        code, out = cli(repo, home, "install", *(parts or []))
        assert code == 0, out
    return root, repo, home


def clean_env():
    """os.environ without git's GIT_DIR, GIT_INDEX_FILE & co.: run from the pre-commit hook they
    would point a sandbox's git at the real repo."""
    return {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}


def cli(repo, home, *args, syntax=False):
    env = {**clean_env(), "DRIFT_HOME": str(home)}
    env.pop("DRIFT_REPO", None)
    if not syntax:
        env["DRIFT_SKIP_SYNTAX"] = "1"
    r = subprocess.run([sys.executable, str(repo / "bin/drift"), *args], env=env, capture_output=True, text=True, timeout=120)
    return r.returncode, r.stdout + r.stderr


def edit_json(path, fn):
    d = json.loads(path.read_text())
    fn(d)
    write(path, d)


def edit(path, old, new):
    t = path.read_text()
    assert old in t, f"{path}: {old!r} not found"
    path.write_text(t.replace(old, new, 1))


def has_qmlformat():
    return os.path.exists("/usr/lib/qt6/bin/qmlformat") or shutil.which("qmlformat6")


W = lambda r, part: r / "parts" / part / "Widget.qml"
S = lambda r, part: r / "parts" / part / "Settings.qml"
D = lambda r, part: r / "parts" / part / "defaults.js"
J = lambda r, part: r / "parts" / part / "part.json"

# (name, break it (repo, home), expected exit code, text the output must contain; None = no FAIL/WARN at all)
CASES = [
    ("clean install is healthy", lambda r, h: None, 0, None),
    ("broken part.json", lambda r, h: J(r, "style").write_text("{nope"), 1, "parts/style/part.json"),
    ("part.json with a key nobody reads", lambda r, h: edit_json(J(r, "time"), lambda d: d.update(colour="red")), 1, "colour: unknown key"),
    ("part.json with a value of the wrong type", lambda r, h: edit_json(J(r, "dock"), lambda d: d.update(optional="yes")), 1, "optional: should be boolean"),
    ("part folder without part.json", lambda r, h: (r / "parts/ghost").mkdir(), 1, "parts/ghost has no part.json"),
    ("settings.json corrupt", lambda r, h: (h / ".config/drift/settings.json").write_text('{"driftStyle": '), 1, "settings.json unreadable"),
    ("orphan settings key", lambda r, h: edit_json(h / ".config/drift/settings.json", lambda d: d.update(driftGhost={"x": 1})), 0, "no part reads driftGhost"),
    ("bad motion values", lambda r, h: edit_json(h / ".config/drift/settings.json", lambda d: d["driftStyle"].update(style="wobble", speed="fast")), 0, 'driftStyle.style: "wobble" not one of'),
    ("no settings file yet is healthy", lambda r, h: (h / ".config/drift/settings.json").unlink(), 0, "none yet"),
    ("repo link broken", lambda r, h: ((r / "surfaces/dock/kit").unlink(), os.symlink("../nowhere", r / "surfaces/dock/kit")), 1, "links in the repo missing, wrong or dangling"),
    ("repo link missing", lambda r, h: (r / "surfaces/dock/parts").unlink(), 1, "surfaces/dock/parts"),
    ("a surface links more than kit and parts", lambda r, h: os.symlink("kit/qs", r / "surfaces/dock/common"), 1, "a surface links only kit and parts"),
    ("a gone part's caches", lambda r, h: (r / "parts/ghost/__pycache__").mkdir(parents=True), 0, ""),
    ("surface no part claims", lambda r, h: (r / "surfaces/ghost").mkdir(), 1, "surfaces/ghost is no part's surface"),
    ("service no part claims", lambda r, h: shutil.copy(r / "systemd/drift-dock.service", r / "systemd/drift-ghost.service"), 1, "systemd/drift-ghost.service belongs to no part"),
    ("half-installed part", lambda r, h: (h / ".config/systemd/user/drift-dock.service").unlink(), 1, "dock: half installed"),
    ("real folder instead of the install link", lambda r, h: ((h / ".config/quickshell/dock").unlink(), (h / ".config/quickshell/dock").mkdir()), 1, "is a real folder"),
    ("two parts on one store id", lambda r, h: edit_json(J(r, "date"), lambda d: d.update(store="driftTime")), 1, "store 'driftTime' used by another part too"),
    ("widget reads a key defaults.js lacks", lambda r, h: edit(D(r, "date"), "    muted: false\n", ""), 1, "reads muted, not in defaults.js"),
    ("default nothing reads", lambda r, h: edit(D(r, "time"), "var defaults = {\n", "var defaults = {\n    ghostKey: 1,\n"), 1, "offers ghostKey, nothing reads it"),
    ("a unit runs a helper no part links", lambda r, h: edit_json(J(r, "streaming"), lambda d: d.pop("helpers")), 1, "runs ~/.local/bin/drift-streaming, which no part links there"),
    ("a list default as comma text", lambda r, h: edit(D(r, "calendar"), '    cancelledPrefixes: ["Canceled", "Cancelled"],', '    cancelledPrefixes: "Canceled, Cancelled",'), 1, "cancelledPrefixes is a list written as comma text"),
    ("defaults.js not one key per line", lambda r, h: D(r, "time").write_text(".pragma library\nvar defaults = { a: b };\n"), 1, "parts/time/defaults.js"),
    ("settings page store copy-pasted", lambda r, h: edit(S(r, "time"), 'store: "driftTime"', 'store: "driftDate"'), 1, "`store` isn't the store id 'driftTime'"),
    ("a bar widget reads look by an old size name", lambda r, h: edit(r / "parts/windowTitle/TitlePill.qml", "spacing: root.look.spaceS", "spacing: root.look.gapS"), 1, "a size step by its old name"),
    ("a settings row reads Ui by an old size name", lambda r, h: edit(r / "kit/DriftCard.qml", "x: Ui.spaceS", "x: Ui.spacingS"), 1, "a size step by its old name"),
    ("page with its own defaults map", lambda r, h: edit(S(r, "time"), "defaults: D.defaults", "defaults: ({ bold: true })"), 1, "must take `defaults: D.defaults`"),
    ("fixed duration", lambda r, h: edit(W(r, "time"), "    id: root\n", "    id: root\n    NumberAnimation on opacity { duration: 250 }\n"), 1, "fixed duration"),
    ("fixed duration, marked exempt, the kept number raised", lambda r, h: [edit(W(r, "time"), "    id: root\n", "    id: root\n    NumberAnimation on opacity { duration: 250 } // motion-exempt: test\n"), edit_json(r / "bin/drift_lib/exemptions.json", lambda d: d.update(motion=d["motion"] + 1))], 0, None),
    ("an exemption beyond the kept number", lambda r, h: edit(W(r, "time"), "    id: root\n", "    id: root\n    NumberAnimation on opacity { duration: 250 } // motion-exempt: test\n"), 1, "kept in bin/drift_lib/exemptions.json"),
    ("Behavior without a motion token", lambda r, h: edit(W(r, "time"), "    id: root\n", "    id: root\n    Behavior on opacity {\n        NumberAnimation {}\n    }\n"), 1, "Behavior without a motion.js token"),
    ("kit helper written again in a part", lambda r, h: edit(W(r, "time"), "    id: root\n", "    id: root\n    function rrect(ctx, x, y, w, h, r) {}\n"), 1, "the kit has this; use kit/bar/draw.js"),
    ("block copied between two parts", lambda r, h: [edit(W(r, part), anchor, anchor + "".join(f"    readonly property int copied{i}: {i}\n" for i in range(12))) for part, anchor in (("time", "    id: root\n"), ("date", "DatePill {\n"))], 1, "identical lines in"),
    ("stale docs table", lambda r, h: edit_json(J(r, "time"), lambda d: d.update(what="Something else")), 1, "parts table is stale"),
    ("a part switched off is healthy", lambda r, h: (h / ".config/drift/off").write_text("# list\ndock\nosd\n"), 0, "switched off on this machine: dock, osd"),
    ("the bar can't be switched off", lambda r, h: (h / ".config/drift/off").write_text("bar\n"), 0, "bar can't be switched off"),
    ("optional part without a note", lambda r, h: edit_json(J(r, "dock"), lambda d: d.pop("offNote")), 1, "parts/dock/part.json: an optional part needs"),
    ("pill text coloured by hand", lambda r, h: edit(r / "parts/date/DatePill.qml", "        id: day\n", "        id: day\n        font.weight: Font.Bold\n"), 1, "parts/date/DatePill.qml:25: font.weight set on BarText in a bar pill; use BarText"),
    ("a plain Text in a pill", lambda r, h: edit(r / "parts/workTime/WorkPill.qml", "        BarDetail {\n", "        Text {\n            text: root.v.icon\n            font { family: root.look.fontFamily }\n        }\n\n        BarDetail {\n"), 1, "Text in a bar pill; use BarText"),
    ("an icon dimmed by hand", lambda r, h: edit(r / "parts/allDayEvents/AllDayPill.qml", '                kind: "allday"\n', '                kind: "allday"\n                opacity: 0.5\n'), 1, "opacity set on Glyph in a bar pill; a pill's icon is a FamilyIcon"),
    ("an icon in one family only", lambda r, h: edit(r / "parts/allDayEvents/AllDayPill.qml", "        FamilyIcon {\n", '        BarIcon { name: "event" }\n\n        FamilyIcon {\n'), 1, "BarIcon outside a FamilyIcon in a bar pill"),
    ("the time's bold elsewhere", lambda r, h: edit(r / "parts/date/DatePill.qml", "    property var conf: ({})\n", "    property var conf: ({})\n    clock: true\n"), 1, "the time's bold alone"),
    ("a popout in Widget.qml is no pill", lambda r, h: edit(W(r, "workTime"), "        Popout {\n", "        Popout {\n            PopoutText {\n                font.weight: Font.Bold\n            }\n"), 0, None),
    ("a Text in a popout", lambda r, h: edit(W(r, "workTime"), "        Popout {\n", "        Popout {\n            Text {\n                textFormat: Text.PlainText\n            }\n"), 1, "a Text in a popout; use PopoutText"),
    ("a drop-in's pill text coloured by hand", lambda r, h: [shutil.copytree(r / "templates/drop-in", h / ".config/drift/widgets/agenda"), edit(h / ".config/drift/widgets/agenda/Widget.qml", "        text: widget.conf.label ?? \"Example\"\n", "        text: widget.conf.label ?? \"Example\"\n        color: \"red\"\n")], 1, "~/.config/drift/widgets/agenda/Widget.qml:41: color set on BarText"),
    ("an example's pill text coloured by hand", lambda r, h: edit(r / "examples/widgets/textFile/Widget.qml", "text: line.kept", "color: \"red\""), 1, "examples/widgets/textFile/Widget.qml:"),
    ("an example's widget.json with a key it has not", lambda r, h: edit_json(r / "examples/widgets/quickLinks/widget.json", lambda d: d.update(colour="red")), 1, "examples/widgets/quickLinks/widget.json (schemas/widget.schema.json): colour: unknown key"),
    ("a drop-in's widget.json with a zone the bar has not", lambda r, h: [shutil.copytree(r / "templates/drop-in", h / ".config/drift/widgets/agenda"), edit_json(h / ".config/drift/widgets/agenda/widget.json", lambda d: d.update(zone="top"))], 1, "zone: one of \"left\", \"center\", \"right\", not \"top\""),
    ("a drop-in widget's settings are no leftover", lambda r, h: ((h / ".config/drift/widgets/agenda").mkdir(parents=True), write(h / ".config/drift/settings.json", {"$version": 1, "widget:agenda": {"hours": 4}})), 0, "settings store: ~/.config/drift/settings.json"),
]
CASES += [
    ("deps.json entry without an Ubuntu answer", lambda r, h: edit_json(r / "deps.json", lambda d: d["deps"][0].pop("ubuntu")), 1, "no ubuntu"),
    ("deps.json: not in apt and no recipe", lambda r, h: edit_json(r / "deps.json", lambda d: d["deps"][0].update(ubuntu=None)), 1, "not in apt and no `source` recipe"),
    ("deps.json names the parts that need a program", lambda r, h: edit_json(r / "deps.json", lambda d: d["deps"][0].update(parts=["updates"])), 1, "deps[0].parts: unknown key"),
    ("a part needs a program deps.json lacks", lambda r, h: edit_json(J(r, "time"), lambda d: d.update(needs=["ghost"])), 1, "needs 'ghost', which deps.json does not have"),
    ("a program no part needs any more", lambda r, h: edit_json(J(r, "networkTraffic"), lambda d: d.update(needs=["nmcli"])), 0, "nethogs: no part needs it any more"),
    ("deps.json corrupt", lambda r, h: (r / "deps.json").write_text("{nope"), 1, "deps.json:"),
    # A surface is its folder and its part.json.
    ("a surface bound by hand in binds.lua", lambda r, h: (r / "hypr/drift/binds.lua").open("a").write(
        'if drift.on("dock") then\n\thl.bind("SUPER + Y", drift.toggle("dock"), { description = "dock" })\nend\n'), 1, "binds for dock by hand"),
    ("a layer rule by hand in rules.lua", lambda r, h: (r / "hypr/drift/rules.lua").open("a").write(
        'hl.layer_rule({ match = { namespace = "^slurp$" }, no_anim = true })\n'), 1, "has a layer rule for ^slurp$"),
    ("a key fires a shortcut its part doesn't list", lambda r, h: edit_json(J(r, "clipboard"), lambda d: d["keys"].append(
        {"key": "SUPER + Y", "shortcut": "paste", "description": "paste"})), 1, "fires driftclipboard:paste-<monitor>, which `shortcuts` doesn't list"),
    ("a key two parts declare", lambda r, h: edit_json(J(r, "dock"), lambda d: d.update(keys=[{"key": "SUPER + V", "run": "true", "description": "x"}])), 1,
     "key SUPER + V is declared by parts/clipboard/part.json too"),
    ("a page placed after no page", lambda r, h: edit_json(J(r, "dock"), lambda d: d.update(pageAfter="driftGhost")), 1, "`pageAfter` driftGhost is no other page"),
    # Shared or this machine's: every name in machineKeys is a setting of the part.
    ("a machine key the part does not have", lambda r, h: edit_json(J(r, "dock"), lambda d: d.update(machineKeys=["monitors", "screens"])), 1,
     "`machineKeys` screens is no setting of this part's defaults.js"),
]


CASES += [
    ("the session target missing", lambda r, h: (h / ".config/systemd/user/drift-session.target").unlink(), 1, "drift-session.target is missing"),
    ("a hand-made hyprland-session.target", lambda r, h: (h / ".config/systemd/user/hyprland-session.target").write_text("[Unit]\nRequires=graphical-session.target\n"), 0,
     "hyprland-session.target is not Drift's and nothing starts it"),
    ("a Drift unit on graphical-session.target in the repo", lambda r, h: edit(r / "systemd/drift-dock.service", "WantedBy=drift-session.target", "WantedBy=graphical-session.target"), 1,
     "systemd/drift-dock.service: a Drift unit hangs on drift-session.target, never on graphical-session.target"),
]
if os.path.exists("/usr/lib/qt6/bin/qsb") or shutil.which("qsb6") or shutil.which("qsb"):
    CASES.append(("a shader changed without a new .qsb", lambda r, h: edit(r / "surfaces/dock/outline.frag", "0.85", "0.75"), 1, "outline.frag.qsb is not built from outline.frag as it is now"))
if has_qmlformat():
    CASES.append(("QML syntax error", lambda r, h: edit(W(r, "date"), "DatePill {", "DatePill {{"), 1, "QML doesn't parse"))


def clean(out):
    """doctor has nothing to say. On a machine without qsb (GitHub's runner) it says so, and only that."""
    return not [x for x in out.splitlines() if ("FAIL" in x or "WARN" in x) and "shaders: qsb is not installed" not in x]


def run_case(case):
    name, breakit, want_code, want_text = case
    root, repo, home = sandbox()
    try:
        breakit(repo, home)
        code, out = cli(repo, home, "doctor", syntax=name == "QML syntax error")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    ok = code == want_code and (want_text is None or want_text in out)
    if want_text is None:
        ok = ok and clean(out)
    return None if ok else f"FAIL {name}: exit {code}, expected {want_code} + {want_text!r}\n{out}"


def scaffold():
    """`new widget` / `new surface` give installed parts that pass every check; clashes and bad
    names are refused; `install` repairs and refuses to clobber."""
    errors = []
    root, repo, home = sandbox()

    def expect(name, ok, out=""):
        if not ok:
            errors.append(f"FAIL scaffold: {name}\n{out}")
    try:
        code, out = cli(repo, home, "new", "widget", "Probe", "Shows a probe")
        expect("new widget exits 0", code == 0, out)
        expect("widget files", all((repo / "parts/probe" / f).is_file() for f in ("part.json", "defaults.js", "Settings.qml", "Widget.qml", "README.md")), out)
        readme = (repo / "parts/probe/README.md").read_text()
        expect("new widget's README in the outline (drift lint below checks it)", readme.startswith("# Probe\n\nReference for `parts/probe/`") and "\n## Settings\n" in readme, readme)
        code, out = cli(repo, home, "new", "surface", "probex", "A probe surface")
        expect("new surface exits 0", code == 0, out)
        q = repo / "surfaces/probex"
        expect("surface files + links", all((q / f).exists() for f in ("shell.qml", "Config.qml", "Probex.qml", "ProbexState.qml", "Card.qml", "kit/motion/Appear.qml", "kit/qs/DriftSettings.qml", "parts/probex/defaults.js"))
               and all((repo / "parts/probex" / f).is_file() for f in ("part.json", "Settings.qml")) and (repo / "systemd/drift-probex.service").is_file(), out)
        body = "".join((q / f).read_text() for f in ("Probex.qml", "ProbexState.qml", "Card.qml") if (q / f).is_file())
        expect("surface built on the kit: SurfaceState and Overlay, no own window, font or colour",
               "SurfaceState {" in body and "Overlay {" in body and "PanelWindow" not in body and "Manrope" not in body and '"white"' not in body
               and "toggleHere()" in (q / "shell.qml").read_text(), body)
        unit = (repo / "systemd/drift-probex.service").read_text()
        ref = (repo / "systemd/drift-clipboard.service").read_text()
        norm = lambda t, a, b: [l.replace(a, "@N").replace(b, "@D") for l in t.splitlines()]
        expect("new surface unit equals drift-clipboard.service but for name and description",
               [l for l in norm(unit, "probex", "A probe surface") if not l.startswith("Description=")]
               == [l for l in norm(ref, "clipboard", "Clipboard history on Super+V: text, images and copied files with previews; Enter pastes") if not l.startswith("Description=")], unit)
        code, out = cli(repo, home, "lint")
        expect("drift lint passes with the new surface", "FAIL" not in out, out)
        part = json.loads((repo / "parts/probex/part.json").read_text())
        key = (part.get("keys") or [{}])[0].get("key", "")
        expect("new surface declares its key and its page's place", key.startswith("SUPER + ALT + ") and part.get("group") == "Desktop" and part.get("pageAfter") == "driftNotifications", json.dumps(part))
        lua = (home / ".config/drift/parts.lua").read_text() if (home / ".config/drift/parts.lua").is_file() else ""
        expect("install wrote its key to parts.lua", 'part = "probex"' in lua and f'key = "{key}"' in lua, lua)
        code, out = cli(repo, home, "test", "nosuchsuite")
        expect("its own test is a suite: drift test probex", (repo / "tests/qml/probex/shell.qml").is_file() and " probex" in out, out)
        for what, old, new in (("a path in front of qs", "ExecStart=qs", "ExecStart=/usr/bin/qs"), ("no OnFailure=", "OnFailure=drift-failed@%n.service\n", ""),
                               ("no start limit", "StartLimitBurst=5\n", ""), ("no RestartMode", "RestartMode=direct\n", "")):
            (repo / "systemd/drift-probex.service").write_text(unit.replace(old, new))
            code, out = cli(repo, home, "lint")
            expect(f"lint fails a surface unit with {what}", code == 1 and "systemd/drift-probex.service" in out, out)
        (repo / "systemd/drift-probex.service").write_text(unit)
        expect("surface installed", all((home / x).is_symlink() for x in (".config/quickshell/probex", ".config/systemd/user/drift-probex.service")), out)
        code, out = cli(repo, home, "doctor", syntax=True)
        expect("doctor fully healthy with both new parts", code == 0 and clean(out), out)
        doc = (repo / "docs/PARTS.md").read_text()
        expect("docs table lists both", "| Probe | Shows a probe |" in doc and "| Probex | A probe surface |" in doc, doc[-1500:])
        code, out = cli(repo, home, "new", "widget", "Probe", "again")
        expect("second `new widget Probe` refused", code == 1 and "exists already" in out, out)
        code, out = cli(repo, home, "new", "widget", "probe2")
        expect("lowercase widget name refused", code == 1 and "CamelCase" in out, out)
        code, out = cli(repo, home, "new", "surface", "Bad-Name")
        expect("bad surface name refused", code == 1 and "lowercase" in out, out)
        (home / ".config/quickshell/dock").unlink()
        code, out = cli(repo, home, "install")
        expect("install repairs a missing link", code == 0 and "linked ~/.config/quickshell/dock" in out, out)
        (home / ".config/quickshell/dock").unlink()
        (home / ".config/quickshell/dock").mkdir()
        (home / ".config/quickshell/dock/pins.json").write_text('["firefox"]')
        code, out = cli(repo, home, "install")
        expect("install refuses to clobber a real folder", code == 1 and "is in the way" in out, out)
        code, out = cli(repo, home, "install", "--replace")
        expect("install --replace backs it up, links, keeps the dock's pins", code == 0 and (home / ".config/quickshell/dock").is_symlink()
               and any((home / ".local/share/drift-backups").rglob("dock")) and (repo / "surfaces/dock/pins.json").read_text() == '["firefox"]', out)
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 17


def onoff():
    """`drift parts off/on` keeps ~/.config/drift/off (comments kept), refuses parts that can't
    be switched, and `drift parts` shows the state. The sandbox is not live: no systemctl."""
    errors = []
    root, repo, home = sandbox()
    off = home / ".config/drift/off"
    try:
        code, out = cli(repo, home, "parts", "off", "dock", "osd")
        text = off.read_text() if off.exists() else ""
        if not (code == 0 and text.startswith("#") and text.splitlines()[1:] == ["dock", "osd"]):
            errors.append(f"FAIL parts off: writes the list\n{out}\n{text}")
        code, out = cli(repo, home, "parts")
        row = next((l for l in out.splitlines() if l.startswith("dock ")), "")
        if not row.rstrip().endswith("off") or not next((l for l in out.splitlines() if l.startswith("launcher ")), "").rstrip().endswith("on"):
            errors.append(f"FAIL parts: shows on and off\n{out}")
        code, out = cli(repo, home, "parts", "off", "bar")
        if code != 2 or "can't switch bar" not in out or "bar" in off.read_text().split():
            errors.append(f"FAIL parts off bar: refused\n{out}")
        code, out = cli(repo, home, "parts", "on", "dock")
        if code != 0 or off.read_text().splitlines()[1:] != ["osd"]:
            errors.append(f"FAIL parts on: takes it out of the list\n{out}\n{off.read_text()}")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 4


def uninstall():
    """`drift uninstall` after an install: --dry-run changes nothing; then no link into the
    checkout and no enabled Drift unit is left, the generated files are gone and the settings stay;
    --purge takes the settings too."""
    errors = []
    root, repo, home = sandbox()

    def into_checkout():
        out = []
        for d, dirs, files in os.walk(home):
            for n in dirs + files:
                f = Path(d) / n
                if f.is_symlink() and os.path.realpath(f).startswith(str(repo.resolve()) + os.sep):
                    out.append(str(f.relative_to(home)))
        return sorted(out)

    try:
        units = home / ".config/systemd/user"
        wants = units / "drift-session.target.wants"   # what `systemctl --user enable drift-bar` makes
        wants.mkdir(parents=True, exist_ok=True)
        os.symlink(units / "drift-bar.service", wants / "drift-bar.service")
        before = into_checkout()
        c0, o0 = cli(repo, home, "uninstall", "--dry-run")
        dry_ok = c0 == 0 and into_checkout() == before and (wants / "drift-bar.service").is_symlink() and "would have removed" in o0
        c1, o1 = cli(repo, home, "uninstall")
        left = into_checkout()
        enabled = [str(l.relative_to(home)) for l in units.rglob("*") if l.is_symlink() and l.parent.name.endswith((".wants", ".requires"))]
        checks = [
            ("uninstall --dry-run lists and changes nothing", before and dry_ok),
            ("uninstall: no link into the checkout left", c1 == 0 and left == []),
            ("uninstall: no enabled Drift unit left", enabled == []),
            ("uninstall: the generated files are gone, the settings stay",
             not (home / ".config/drift/hypr-settings.lua").exists() and not (home / ".config/drift/parts.lua").exists()
             and (home / ".config/drift/settings.json").is_file() and "left: your settings" in o1),
        ]
        c2, o2 = cli(repo, home, "uninstall", "--purge")
        checks.append(("uninstall --purge removes the settings and the state", c2 == 0 and not (home / ".config/drift").exists()))
        for name, ok in checks:
            if not ok:
                errors.append(f"FAIL {name}\n{before}\n{left}\n{enabled}\n{o0}\n{o1}\n{o2}")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 5


def doctor_fix():
    """`drift doctor --fix`: a home with a missing link and a key a part removed is clean after it."""
    errors = []
    root, repo, home = sandbox()
    try:
        (home / ".config/systemd/user/drift-dock.service").unlink()
        edit_json(home / ".config/drift/settings.json", lambda d: d.setdefault("driftDock", {}).update(itemSpacing=4))
        c0, before = cli(repo, home, "doctor")
        c1, fixed = cli(repo, home, "doctor", "--fix")
        c2, after = cli(repo, home, "doctor")
        kept = json.loads((home / ".local/state/drift/doctor.json").read_text())
        checks = [
            ("doctor --fix: the broken home fails first, naming both", c0 != 0 and "half installed" in before and "old keys" in before),
            ("doctor --fix: runs the fixes once each and ends clean", c1 == 0 and "$ drift install --parts dock" in fixed and "$ drift migrate" in fixed),
            ("doctor --fix: a doctor after it finds neither", c2 == 0 and "half installed" not in after and "old keys" not in after),
            ("doctor --fix: doctor.json carries no problem afterwards", kept["fails"] == 0 and not any("old keys" in x["text"] for x in kept["problems"])),
        ]
        for name, ok in checks:
            if not ok:
                errors.append(f"FAIL {name}\n{before}\n{fixed}\n{after}")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 4


def dry_runs():
    """install, apply and theme --dry-run in a fresh home list what they would do and leave the
    home as it was; `drift version --json` and `drift test --last --json` parse."""
    errors = []
    root, repo, home = sandbox(install=False)
    try:
        before = sorted(str(p.relative_to(home)) for p in home.rglob("*"))
        c1, inst = cli(repo, home, "install", "--dry-run")
        c2, app = cli(repo, home, "apply", "--dry-run")
        c3, thm = cli(repo, home, "theme", "--dry-run")
        after = sorted(str(p.relative_to(home)) for p in home.rglob("*"))
        c4, ver = cli(repo, home, "version", "--json")
        c5, last = cli(repo, home, "test", "--last", "--json")

        def parses(text):
            try:
                return isinstance(json.loads(text.strip().splitlines()[0]), dict)
            except (ValueError, IndexError):
                return False
        checks = [
            ("install --dry-run: lists the links", c1 == 0 and "would link ~/.local/bin/drift" in inst),
            ("apply --dry-run: lists the files", c2 == 0 and "would write" in app and "nothing written" in app),
            ("theme --dry-run: lists the files", c3 == 0 and "would write" in thm),
            ("dry runs: the home is as it was", before == after),
            ("version --json and test --last --json parse", c4 == 0 and parses(ver) and c5 == 0 and parses(last)),
        ]
        for name, ok in checks:
            if not ok:
                errors.append(f"FAIL {name}\n{inst}\n{app}\n{thm}\n{ver}\n{last}\n{set(after) - set(before)}")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 5


def migration():
    """`drift migrate` on a current store keeps its values and changes nothing the second time (since the old store went
    only the parts' key migrations and pins are left); `drift settings` opens a part's page and refuses an unknown one; no code names a path of
    the old shell."""
    errors = []
    root, repo, home = sandbox()
    try:
        store = home / ".config/drift/settings.json"
        before = store.read_text()
        code, out = cli(repo, home, "migrate")
        once = store.read_text()
        code2, out2 = cli(repo, home, "migrate")
        c1, s1 = cli(repo, home, "settings", "time")
        c2, s2 = cli(repo, home, "settings", "nonsense")
        c3, s3 = cli(repo, home, "settings", "windows", "gaps")
        bad = subprocess.run(["grep", "-rnI", "--exclude-dir=__pycache__", r"/DankMaterialShell\|DankMaterialShell/\|state/dms\|\.config/dms\|plugin_settings", "kit", "surfaces", "bin"],
                             cwd=repo, capture_output=True, text=True).stdout
        checks = [
            ("migrate: a current store keeps its values, a second run changes nothing", code == 0 and "FAIL" not in out and code2 == 0 and "settings keys" not in out2
             and json.loads(once)["driftStyle"] == json.loads(before)["driftStyle"] and store.read_text() == once),
            ("settings: a part id opens its part's page", c1 == 0 and "would open driftTime" in s1),
            ("settings: an unknown page is refused", c2 == 2 and "no settings page" in s2),
            ("settings: words after the page open it at their row", c3 == 0 and "would open driftHypr at 'gaps'" in s3),
            ("no code reads a path of the old shell", bad == ""),
        ]
        for name, ok in checks:
            if not ok:
                errors.append(f"FAIL {name}\n{out}\n{out2}\n{s1}\n{s2}\n{s3}\n{bad}")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 5


def hypr_module():
    """doctor notices Drift's Hyprland module installed but not included."""
    errors = []
    root, repo, home = sandbox()
    try:
        hypr = home / ".config/hypr"
        linked = (hypr / "drift.lua").resolve() == (repo / "hypr/drift.lua").resolve()
        folder = (hypr / "drift").resolve() == (repo / "hypr/drift").resolve()
        generated = home / ".config/drift/hypr-settings.lua"
        fresh = generated.is_file() and generated.read_text().startswith("-- generated by drift apply") and "gaps_in = 12," in generated.read_text()
        main = hypr / "hyprland.lua"
        main.write_text('-- require("drift")\nrequire("custom")\n')
        (hypr / "custom.lua").write_text("")
        c1, missing = cli(repo, home, "doctor")
        (hypr / "custom.lua").write_text('local ok, drift = pcall(require, "drift")\n')
        _, indirect = cli(repo, home, "doctor")
        main.write_text('require("drift")\n')
        c2, direct = cli(repo, home, "doctor")
        checks = [
            ("module: install links it into hypr/", linked),
            ("module: install links its folder hypr/drift/", folder),
            ("module: install runs drift apply once: hypr-settings.lua with the defaults", fresh),
            ("module: not included fails with the Drift bar installed", c1 != 0 and "module is not included" in missing),
            ("module: included through a required file counts", "module is included" in indirect),
            ("module: included in hyprland.lua", c2 == 0 and "module is included" in direct),
        ]
        for name, ok in checks:
            if not ok:
                errors.append(f"FAIL {name}\n{missing}\n{indirect}\n{direct}")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 6


def setup():
    """`drift setup` after `drift install`: the units of the parts that are on enabled, the
    colours written, hyprland.lua with the module; a second run has nothing to do; a hyprland.lua of
    the user's is not edited without a typed yes."""
    errors = []
    root, repo, home = sandbox()
    try:
        (home / ".config/drift/off").write_text("dock\n")
        c1, first = cli(repo, home, "setup", "--yes")
        c2, second = cli(repo, home, "setup", "--yes")
        wants = home / ".config/systemd/user/drift-session.target.wants"
        lua = home / ".config/hypr/hyprland.lua"
        written = lua.read_text() if lua.is_file() else ""
        mine = 'require("custom")\n'
        lua.write_text(mine)
        c3, own = cli(repo, home, "setup", "--yes")
        checks = [
            ("setup: the first run ends ok", c1 == 0),
            ("setup: the bar's unit is enabled", (wants / "drift-bar.service").is_symlink()),
            ("setup: a part switched off is not enabled", not (wants / "drift-dock.service").exists()),
            ("setup: the colours are written", (home / ".config/drift/colors.json").is_file()),
            ("setup: a new hyprland.lua loads the module", "require(\"drift\")" in written),
            ("setup: a second run has nothing to do", c2 == 0 and "nothing to do" in second),
            ("setup: your hyprland.lua is not edited with --yes", c3 != 0 and lua.read_text() == mine and "needs a yes in a terminal" in own),
        ]
        for name, ok in checks:
            if not ok:
                errors.append(f"FAIL {name}\n{first}\n{second}\n{own}")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 7


def idle_and_lid():
    """Screen & Sleep: `drift apply` writes hypridle.conf from the settings (no suspend listener for
    "never suspend") and the lid inhibitor's flag file iff the lid is not "suspend", starts or stops
    drift-lid on every apply, and a broken store never switches the lid back to suspend."""
    errors = []
    root, repo, home = sandbox()
    try:
        cfg = home / ".config/drift"
        idle, flag = cfg / "hypridle.conf", cfg / "lid-inhibit"
        unit = home / ".config/systemd/user/drift-lid.service"
        first = idle.read_text() if idle.is_file() else ""
        fresh = (not idle.is_symlink() and first.startswith("# generated by drift apply")
                 and "timeout = 900" in first and "on-timeout = systemctl suspend" in first and not flag.exists()
                 and "before_sleep_cmd" in first)
        # Never suspend, no lock, screens off after 10, lid = internal screen off (a laptop).
        store = cfg / "settings.json"
        write(store, {"$version": 1, "driftIdle": {"screenOffMinutes": 10, "suspendMinutes": 0, "lockMinutes": 0, "lockBeforeSuspend": False, "lidClosed": "screenOff"}})
        c1, out1 = cli(repo, home, "apply")
        laptop = idle.read_text()
        held = flag.is_file() and "screenOff" in flag.read_text()
        write(store, {"$version": 1, "driftIdle": {"lidClosed": "suspend", "lockMinutes": 5, "lockBeforeSuspend": True}})
        c2, out2 = cli(repo, home, "apply")
        locks, dropped = idle.read_text(), not flag.exists()
        # A hypridle.conf still linked from before it was generated is replaced, not written through.
        idle.unlink()
        idle.symlink_to(repo / "config/hyprlock.conf")
        c3, out3 = cli(repo, home, "apply")
        # A typo in one value keeps what the last apply used for that key, not the default (suspend).
        laptop_values = {"screenOffMinutes": 10, "suspendMinutes": 0, "lockMinutes": 0, "lockBeforeSuspend": False, "lidClosed": "screenOff"}
        write(store, {"$version": 1, "driftIdle": laptop_values})
        cli(repo, home, "apply")
        write(store, {"$version": 1, "driftIdle": {**laptop_values, "lidClosed": "suspnd", "suspendMinutes": "abc"}})
        c4, out4 = cli(repo, home, "apply")
        typo = idle.read_text()
        typo_ok = (c4 == 0 and flag.is_file() and "screenOff" in (cfg / "lid-settings.lua").read_text()
                   and "on-timeout = systemctl suspend" not in typo and "driftIdle.lidClosed" in out4
                   and "driftIdle.suspendMinutes" in out4 and "start drift-lid.service" in out4 and "stop drift-lid" not in out4)
        # Broken JSON: nothing written, nothing stopped.
        store.write_text('{"$version": 1, "driftIdle": {"lidClosed": "suspend",')
        c5, out5 = cli(repo, home, "apply")
        broken_ok = c5 != 0 and "unreadable" in out5 and flag.is_file() and idle.read_text() == typo and "systemctl" not in out5
        # Workspaces: a monitors list of the wrong type keeps the last applied list.
        ws = cfg / "workspaces-settings.lua"
        write(store, {"$version": 1, "driftWorkspaces": {"monitors": [{"desc": "Maker A 0001"}]}})
        cli(repo, home, "apply")
        write(store, {"$version": 1, "driftWorkspaces": {"monitors": "oops"}})
        c6, out6 = cli(repo, home, "apply")
        ws_ok = c6 == 0 and "Maker A 0001" in ws.read_text() and "driftWorkspaces.monitors" in out6
        _, reinstall = cli(repo, home, "install")
        unit_lines = {l.strip() for l in unit.read_text().splitlines() if l.strip() and not l.startswith("#")}
        checks = [
            ("idle: drift-lid never gives up after failed starts and runs only with a Drift session",
             {"StartLimitIntervalSec=0", "PartOf=drift-session.target", "WantedBy=drift-session.target", "ConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE"} <= unit_lines
             and not any("graphical-session" in l or "default.target" in l for l in unit_lines)),
            ("idle: install enables drift-lid (live only; the sandbox reports it)", "not live, skipped: systemctl --user enable drift-lid.service" in reinstall),
            ("idle: apply starts drift-lid for lid != suspend and stops it for suspend, without --reload",
             "not live, skipped: systemctl --user start drift-lid.service" in out1 and "not live, skipped: systemctl --user stop drift-lid.service" in out2),
            ("idle: a bad value keeps the last applied one (lid not back to suspend)", typo_ok),
            ("workspaces: a monitors list of the wrong type warns and keeps the last applied list", ws_ok),
            ("idle: unreadable settings.json writes, starts and stops nothing", broken_ok),
            ("idle: install links drift-lid.service", unit.is_symlink() and unit.resolve() == (repo / "systemd/drift-lid.service").resolve()),
            ("idle: drift-lid.service runs only while the flag file is there", "ConditionPathExists=%h/.config/drift/lid-inhibit" in unit.read_text()
             and "--what=handle-lid-switch" in unit.read_text() and "--mode=block" in unit.read_text()),
            ("idle: install applies the defaults (off 15 min, suspend 60 min, lid = suspend, no inhibitor)", fresh),
            ("idle: never suspend has no suspend listener", c1 == 0 and "on-timeout = systemctl suspend" not in laptop and "timeout = 600" in laptop and "lock-session\n" not in laptop and "before_sleep_cmd" not in laptop),
            ("idle: lid not suspend holds the inhibitor", held),
            ("idle: lid suspend drops it", c2 == 0 and dropped),
            ("idle: lock after 5 min and before suspend", "timeout = 300" in locks and "before_sleep_cmd = loginctl lock-session; " in locks and "pidof hyprlock" in locks.split("before_sleep_cmd")[1].split("\n")[0]),
            ("idle: an old link is replaced", c3 == 0 and not idle.is_symlink() and (repo / "config/hyprlock.conf").read_text() != idle.read_text()),
        ]
        for name, ok in checks:
            if not ok:
                errors.append(f"FAIL {name}\n{first}\n{out1}\n{laptop}\n{out2}\n{locks}\n{out3}\n{out4}\n{typo}\n{out5}\n{reinstall}")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 13


def wallpaper():
    """`drift-wallpaper next` (standalone rotation) steps through the picture's folder in name
    order or at random, only through pictures, and writes nothing but wallpaperPath."""
    errors = []
    root = Path(tempfile.mkdtemp(prefix="drift-wallpaper-"))
    try:
        pics = root / "pics"
        pics.mkdir()
        for name in ("a.jpg", "b.png", "c.webp", "notes.txt"):
            (pics / name).touch()
        session = root / "session.json"
        session.write_text(json.dumps({"wallpaperPath": str(pics / "b.png"), "configVersion": 7}))
        settings = root / "settings.json"
        env = dict(os.environ, DRIFT_WALLPAPER_SESSION=str(session), DRIFT_WALLPAPER_SETTINGS=str(settings))
        seen = []
        for _ in range(3):
            subprocess.run([str(SRC / "bin/drift-wallpaper"), "next"], env=env, check=False)
            seen.append(Path(json.loads(session.read_text())["wallpaperPath"]).name)
        s = json.loads(session.read_text())
        settings.write_text(json.dumps({"$version": 1, "driftWallpaper": {"shuffle": True}}))
        before = s["wallpaperPath"]
        subprocess.run([str(SRC / "bin/drift-wallpaper"), "next"], env=env, check=False)
        after = json.loads(session.read_text())
        checks = [
            ("wallpaper: next goes through the folder in name order, pictures only", seen == ["c.webp", "a.jpg", "b.png"]),
            ("wallpaper: shuffle picks another picture", after["wallpaperPath"] != before and Path(after["wallpaperPath"]).suffix != ".txt"),
            ("wallpaper: the rest of session.json stays", after == dict(s, wallpaperPath=after["wallpaperPath"])),
        ]
        for name, ok in checks:
            if not ok:
                errors.append(f"FAIL {name}: {seen} {after}")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 3


def deps():
    """`drift deps`: missing list per distro (fake os-release and PATH), the one install command,
    source-only entries printed and never run; cliphist's own unit only where the distro has none."""
    errors = []
    root, repo, home = sandbox(install=False)
    data = json.loads((repo / "deps.json").read_text())
    release = root / "os-release"
    fakebin, log = root / "bin", root / "calls"
    fakebin.mkdir()
    # Files deps.json looks for, so the checks don't depend on what this machine has installed.
    sysroot = root / "sys"
    for e in data["deps"]:
        path = next((p for p in e["check"].get("anyPath", []) if p.startswith("/")), None)
        if path:
            f = sysroot / path[1:]
            f.parent.mkdir(parents=True, exist_ok=True)
            f.touch()

    def tool(name, body=None):
        f = fakebin / name
        f.write_text("#!/bin/sh\n" + (body or "exit 0") + "\n")
        f.chmod(0o755)

    def drift(*args, os_id="ubuntu", extra=None, path=None):
        release.write_text(f'ID={os_id}\nPRETTY_NAME="Test {os_id}"\n')
        env = {**os.environ, "DRIFT_HOME": str(home), "DRIFT_OS_RELEASE": str(release), "DRIFT_SYSROOT": str(sysroot),
               "PATH": path if path is not None else str(fakebin), "DRIFT_SKIP_SYNTAX": "1", **(extra or {})}
        env.pop("DRIFT_REPO", None)
        r = subprocess.run([sys.executable, str(repo / "bin/drift"), *args], env=env, capture_output=True, text=True, timeout=120)
        return r.returncode, r.stdout + r.stderr

    def expect(name, ok, out=""):
        if not ok:
            errors.append(f"FAIL deps: {name}\n{out}")
    try:
        # Everything on PATH except jq and the two Ubuntu gaps; tools record their calls.
        for e in data["deps"]:
            if "command" in e["check"] and e["id"] not in ("jq", "grimblast", "awww"):
                tool(e["check"]["command"])
        for name in ("curl", "git", "cargo"):
            tool(name, f'echo "{name} $@" >> {log}')
        # This sudo wants a password: `sudo -n` fails.
        tool("sudo", f'echo "sudo $@" >> {log}\nexit 1')
        tool("pkexec", f'echo "pkexec $@" >> {log}')
        code, out = drift("deps")
        expect("Ubuntu: one apt command with the missing package", "sudo apt-get install -y jq" in out and code == 1, out)
        expect("Ubuntu: grimblast and awww are source recipes, not packages", "Not in the package manager" in out and "hyprwm/contrib" in out and "cargo build" in out, out)
        expect("Ubuntu: a present program is not listed", "wtype " not in out.split("Install:")[0], out)
        code, out = drift("deps", os_id="arch")
        expect("Arch: pacman command, jq in it", "sudo pacman -S --needed jq" in out and "apt-get" not in out.split("Not in the package manager")[0], out)
        expect("Arch: grimblast is AUR, printed and not in the pacman line", "yay -S grimblast-git" in out and "grimblast-git" not in out.split("Install:")[1].split("\n")[1], out)
        code, out = drift("deps", os_id="manjaro")
        expect("unknown distro is refused", code == 1, out)
        # --install runs the package manager only.
        code, out = drift("deps", "--install")
        calls = log.read_text() if log.exists() else ""
        # No terminal here (as from Settings → Updates): the password dialog asks instead of sudo.
        expect("--install without a terminal runs apt through pkexec", "pkexec apt-get install -y jq" in calls and "sudo -n apt-get" not in calls, out + calls)
        expect("--install never downloads or builds", not any(c in calls for c in ("curl", "git ", "cargo")), calls)
        expect("--install still prints the source recipe", "hyprwm/contrib" in out, out)
        log.write_text("")
        tool("sudo", f'echo "sudo $@" >> {log}')
        code, out = drift("deps", "--install")
        calls = log.read_text()
        expect("passwordless sudo: no password dialog", "sudo -n apt-get install -y jq" in calls and "pkexec" not in calls, out + calls)
        # Nothing at all on PATH: Arch and Ubuntu both list everything with a package.
        code, out = drift("deps", path=str(root / "empty"))
        n = out.split("Install:\n  ")[1].split("\n")[0].split()
        # drift · Games is off here: xembedsniproxy (plasma-workspace) is not needed and not installed.
        expect("empty PATH: the install line holds every apt package needed here", {e["ubuntu"] for e in data["deps"] if e["ubuntu"] and "command" in e["check"] and e["id"] != "xembedsniproxy" and not e.get("optional")} <= set(n), out)
        # Optional programs (Blueman) are listed with their command, never installed.
        expect("empty PATH: blueman is optional, listed but not in the install line", "blueman" not in n and "optional, not installed: blueman:" in out, out)
        expect("a program only a part that is off here needs is left out", "plasma-workspace" not in n and "not needed here: xembedsniproxy (games" in out, out)

        # cliphist: the distro's own unit wins; Drift's is linked only without one.
        none, has = root / "units-none", root / "units-has"
        none.mkdir(), has.mkdir()
        (has / "cliphist.service").write_text("[Service]\nExecStart=/bin/true\n")
        link = home / ".config/systemd/user/cliphist.service"
        code, out = drift("install", "--parts", "clipboard", extra={"DRIFT_SYSTEM_UNITS": str(has)})
        expect("cliphist: no link where the system ships a unit", code == 0 and not link.exists() and not link.is_symlink(), out)
        code, out = drift("install", "--parts", "clipboard", extra={"DRIFT_SYSTEM_UNITS": str(none)})
        expect("cliphist: linked where the system has none", code == 0 and link.is_symlink() and link.resolve() == (repo / "systemd/cliphist.service").resolve(), out)
        expect("cliphist unit runs wl-paste --watch drift-clip-store", "ExecStart=wl-paste --watch %h/.local/bin/drift-clip-store\n" in (repo / "systemd/cliphist.service").read_text())
        helper = home / ".local/bin/drift-clip-store"
        expect("drift-clip-store linked with the clipboard", helper.is_symlink() and helper.resolve() == (repo / "parts/clipboard/drift-clip-store").resolve(), out)
        code, out = drift("install", extra={"DRIFT_SYSTEM_UNITS": str(none)})
        code, out = drift("doctor", extra={"DRIFT_SYSTEM_UNITS": str(has)})
        expect("doctor warns when the link shadows a system unit", "shadows the system's own unit" in out, out)
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 13


def update_back():
    """`drift update` of this repo to a commit whose bar does not run (it ends and systemd
    starts it again, as a stand-in systemctl says) goes back to the commit it came from, starts the
    bar again there and says so; a failed step instead offers `drift update --back`."""
    errors = []
    root, repo, home = sandbox()
    env = {**clean_env(), "DRIFT_HOME": str(home), "DRIFT_SKIP_SYNTAX": "1", "DRIFT_SETTLE_S": "0.2",
           "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t"}
    env.pop("DRIFT_REPO", None)
    log, stubs, bar = root / "calls.log", root / "stubs", repo / "surfaces/bar/shell.qml"
    stubs.mkdir()
    for name, body in {
        # The bar runs while its shell.qml has no BROKEN-355 in it; restarts and resets are logged.
        "systemctl": f'case "$*" in\n*is-active*drift-bar*) echo active ;;\n*is-active*) echo inactive ;;\n'
                     f'*ActiveState*) if grep -q BROKEN-355 {bar}; then echo ActiveState=activating; echo MainPID=$$; '
                     'else echo ActiveState=active; echo MainPID=7; fi ;;\n'
                     f'*reset-failed*|*restart*) echo "$2 $3 $(grep -c BROKEN-355 {bar})" >>{log} ;;\nesac\nexit 0',
        "hyprctl": 'echo "{}"', "qs": 'echo "target bar"'}.items():
        (stubs / name).write_text(f"#!/bin/sh\n{body}\n")
        (stubs / name).chmod(0o755)
    env["PATH"] = f"{stubs}:{env['PATH']}"

    def git(cwd, *args):
        return subprocess.run(["git", "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main", *args],
                              cwd=cwd, env=env, capture_output=True, text=True, check=True).stdout.strip()

    def update(*args):
        r = subprocess.run([sys.executable, str(repo / "bin/drift"), "update", "--no-fetch", *args], env=env, capture_output=True, text=True, timeout=300)
        return r.returncode, r.stdout + r.stderr

    try:
        git(repo, "init", "-q")
        git(repo, "add", "-A")
        git(repo, "commit", "-q", "-m", "start")
        git(root, "clone", "-q", "--bare", str(repo), "origin.git")
        git(repo, "remote", "add", "origin", str(root / "origin.git"))
        git(repo, "fetch", "-q", "origin")
        git(repo, "branch", "-q", "-u", "origin/main")
        old = git(repo, "rev-parse", "HEAD")
        git(root, "clone", "-q", "origin.git", "up")
        edit(root / "up/surfaces/bar/shell.qml", "\n", "\n// BROKEN-355\n")
        git(root / "up", "commit", "-q", "-am", "bar: broken")
        git(root / "up", "push", "-q", "origin", "main")
        git(repo, "fetch", "-q", "origin")
        code, out = update()
        calls = log.read_text().splitlines() if log.exists() else []
        if code != 1 or git(repo, "rev-parse", "HEAD") != old:
            errors.append(f"FAIL update back: not on the old commit after a bar that does not run (exit {code})\n{out}")
        if "FAIL  Check the restarted parts run: drift-bar: it stopped and systemd is starting it again" not in out \
                or "ok    Go back to the version before: now " not in out or ", where drift-bar runs" not in out:
            errors.append(f"FAIL update back: the output does not say what happened\n{out}")
        if calls != ["restart drift-bar 1", "reset-failed drift-bar 0", "restart drift-bar 0"]:
            errors.append(f"FAIL update back: the bar was not restarted on the new and then the old file: {calls}\n{out}")
        if (home / ".local/state/drift/updates/pending.json").exists():
            errors.append("FAIL update back: an update is still owed after going back")
        # A step that fails (the new version's install) offers the way back by hand, which works.
        edit(root / "up/surfaces/bar/shell.qml", "// BROKEN-355\n", "")
        edit_json(root / "up/parts/bar/part.json", lambda d: d.update(what=d["what"] + "."))
        edit(root / "up/bin/drift_lib/install.py", "def install(parts, replace=False):\n", "def install(parts, replace=False):\n    raise SystemExit(3)\n")
        git(root / "up", "commit", "-q", "-am", "bar: install fails")
        git(root / "up", "push", "-q", "origin", "main")
        git(repo, "fetch", "-q", "origin")
        code, out = update()
        hint = "FAIL  Link new and changed parts" in out and "`drift update --back` returns to " in out
        code2, out2 = update("--back")
        if not hint or git(repo, "rev-parse", "HEAD") != old or "ok    Go back to the version before: now " not in out2:
            errors.append(f"FAIL update back: --back after a failed step (exit {code}, {code2})\n{out}\n{out2}")
    except (subprocess.CalledProcessError, AssertionError, OSError) as e:
        errors.append(f"FAIL update back: {e}\n{getattr(e, 'stderr', '')}")
    finally:
        shutil.rmtree(root, ignore_errors=True)
    return errors, 6


# In a terminal too: a question of `drift setup` or sudo would wait for an answer nobody gives.
os.dup2(os.open(os.devnull, os.O_RDONLY), 0)
with ThreadPoolExecutor(max_workers=max(min(8, os.cpu_count() or 2), min(16, (os.cpu_count() or 2) // 2))) as pool:
    extra = [pool.submit(f) for f in (scaffold, onoff, uninstall, migration, wallpaper, hypr_module, idle_and_lid, deps, update_back, setup, doctor_fix, dry_runs)]
    case_results = list(pool.map(run_case, CASES))
    extra = [f.result() for f in extra]

failed = [r for r in case_results if r] + [e for errs, _ in extra for e in errs]
for f in failed:
    print(f)
total = len(CASES) + sum(n for _, n in extra)
print(f"{total - len(failed)}/{total} checks: {len(CASES)} breakages caught, scaffold, parts on/off, uninstall, drift migrate, settings store, wallpaper rotation, Hyprland module, idle and lid, deps, update and the way back, setup, doctor --fix, dry runs" if not failed else f"{len(failed)} of {total} checks failed")
sys.exit(1 if failed else 0)
