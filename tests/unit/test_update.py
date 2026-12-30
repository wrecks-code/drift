"""`drift update`: the steps a change needs, and the git states, in sandbox repos (an origin and a
clone of it; the clone's bin/drift is a stand-in that logs what the update asks of it).
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import http.server
import importlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock
from unittest import mock

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import common, deps, doctor, release, update  # noqa: E402
from drift_lib.common import git_env  # noqa: E402
from drift_lib.update import LOG_FORMAT, derive, name_status, whats_new  # noqa: E402

PARTS = {
    "launcher": {"kind": "surface", "qs": "launcher", "service": "drift-launcher"},
    "dock": {"kind": "surface", "qs": "dock", "service": "drift-dock"},
    "bar": {"kind": "surface", "qs": "bar", "service": "drift-bar"},
    "settings": {"kind": "surface", "qs": "settings", "service": "drift-settings", "onDemand": True},
    "landing": {"kind": "page", "host": "launcher", "store": "driftLanding"},
    "time": {"kind": "widget", "store": "driftTime"},
    "hypr": {"kind": "tool", "store": "driftHypr", "apply": True},
}
EVERY = ["drift-bar", "drift-dock", "drift-launcher", "drift-settings"]


def ids(changes):
    return [s["id"] for s in derive(changes, PARTS)]


def restarts(changes, loads=None):
    return next((s["units"] for s in derive(changes, PARTS, loads) if s["id"] == "restart"), [])


class Steps(unittest.TestCase):
    def test_doctor_always_last(self):
        self.assertEqual(ids([("M", "README.md")]), ["doctor"])

    def test_deps(self):
        self.assertEqual(ids([("M", "deps.json")]), ["deps", "doctor"])

    def test_part_json_installs(self):
        self.assertEqual(ids([("M", "parts/dock/part.json")])[0], "install")
        self.assertIn("install", ids([("A", "systemd/drift-new.service")]))
        self.assertIn("install", ids([("A", "bin/drift-new")]))
        self.assertNotIn("install", ids([("M", "bin/drift-calendar"), ("A", "bin/drift_lib/x.py")]))

    def test_part_json_migrates_before_restart(self):
        steps = ids([("M", "parts/dock/part.json"), ("M", "parts/dock/Dock.qml")])
        self.assertIn("migrate", steps)
        self.assertLess(steps.index("migrate"), steps.index("restart"))
        self.assertIn("migrate", ids([("A", "parts/new/part.json")]))
        self.assertNotIn("migrate", ids([("D", "parts/old/part.json")]))
        self.assertNotIn("migrate", ids([("M", "parts/dock/defaults.js")]))
        self.assertEqual(ids([]), ["doctor"])

    def test_migrate_step_line_names_what_moved(self):
        out = "ok    settings keys: driftTime.format moved (`drift reload` for running parts)\n"
        with mock.patch.object(update, "drift", return_value=(0, out)):
            self.assertEqual(update.run_step({"id": "migrate"}, Path("/x"), {}),
                             ("ok", "settings keys: driftTime.format moved"))
        with mock.patch.object(update, "drift", return_value=(0, "ok    settings keys: nothing to migrate\n")):
            self.assertEqual(update.run_step({"id": "migrate"}, Path("/x"), {})[1], "settings keys: nothing to migrate")

    def test_migrate_and_apply(self):
        self.assertIn("migrate", ids([("M", "bin/drift_lib/migrate.py")]))
        self.assertIn("apply", ids([("M", "parts/hypr/defaults.js")]))
        self.assertNotIn("apply", ids([("M", "parts/time/defaults.js")]))
        self.assertIn("apply", ids([("M", "parts/idle/apply.py")]))
        self.assertIn("theme", ids([("M", "theming/gtk4.css")]))

    def test_widget_part_restarts_the_bar(self):
        """a `drift reload` of the bar right after an update had written a widget's files left
        the old popout up until the bar was restarted by hand. So no reload any more: a new, changed or
        removed file in a widget part restarts the bar (and the settings app, where its page is)."""
        for status in "AMD":
            self.assertEqual(restarts([(status, "parts/time/Day.qml")]), ["drift-bar", "drift-settings"], status)
        self.assertEqual(ids([("M", "parts/time/clock.js")]), ["restart", "doctor"])

    def test_a_surface_restarts_for_its_own_files(self):
        self.assertEqual(restarts([("M", "surfaces/launcher/Search.qml")]), ["drift-launcher"])
        self.assertEqual(restarts([("A", "parts/dock/Thing.qml")]), ["drift-dock", "drift-settings"])
        self.assertEqual(restarts([("D", "surfaces/dock/Old.qml")]), ["drift-dock"])

    def test_page_restarts_its_host(self):
        self.assertEqual(restarts([("A", "parts/landing/Grid.qml")]), ["drift-launcher", "drift-settings"])

    def test_kit_restarts_every_surface(self):
        self.assertEqual(restarts([("A", "kit/qs/New.qml")]), EVERY)
        self.assertEqual(restarts([("M", "kit/bar/draw.js")]), EVERY)

    def test_a_surface_that_names_a_part_restarts_with_it(self):
        # The bar's popouts load parts/dock/geometry.js; kit names parts/hypr; the time widget names landing.
        loads = {"surfaces/bar": {"dock", "bar"}, "kit": {"hypr"}, "parts/time": {"landing"}}
        self.assertEqual(restarts([("M", "parts/dock/geometry.js")], loads), ["drift-bar", "drift-dock", "drift-settings"])
        self.assertEqual(restarts([("M", "parts/hypr/x.js")], loads), EVERY)
        self.assertEqual(restarts([("M", "parts/landing/Grid.qml")], loads), ["drift-bar", "drift-launcher", "drift-settings"])

    def test_a_part_no_surface_places_restarts_all(self):
        self.assertEqual(restarts([("M", "parts/hypr/x.js")]), EVERY)
        self.assertEqual(restarts([("D", "parts/gone/Widget.qml")]), EVERY)

    def test_not_code_no_restart(self):
        self.assertEqual(restarts([("A", "surfaces/launcher/seed.json"), ("M", "parts/hypr/binds.lua"),
                                   ("M", "parts/dock/part.json"), ("M", "README.md")]), [])

    def test_order(self):
        all_ = ids([("A", "kit/X.qml"), ("M", "deps.json"), ("M", "parts/hypr/apply.py"), ("M", "parts/dock/part.json"),
                    ("M", "bin/drift_lib/migrate.py"), ("M", "session/start-hyprland-drift")])
        self.assertEqual(all_, ["deps", "install", "migrate", "apply", "restart", "session", "doctor"])

    def test_session_files_only_where_installed(self):
        """The session files are optional; a machine without them has no pending step."""
        change = [("M", "session/start-hyprland-drift")]
        self.assertEqual([s["id"] for s in derive(change, PARTS, session=())], ["doctor"])
        self.assertEqual([s["id"] for s in derive(change, PARTS, session=("session/start-hyprland-drift",))], ["session", "doctor"])
        self.assertEqual([s["id"] for s in derive([("M", "session/drift-greeter")], PARTS)], ["doctor"], "the greeter's own copy")

    def test_a_changed_program_restarts_its_service(self):
        """A service runs the program it read at its start; programs_at gives what each runs."""
        programs = {"drift-heal": {"bin/drift", "bin/drift_lib/heal.py", "bin/drift_lib/common.py"},
                    "drift-night-light": {"bin/drift-night-light"}}
        login = {"drift-session": {"bin/drift-session"}}

        def step(*paths):
            return next((s for s in derive([("M", p) for p in paths], PARTS, None, programs, login) if s["id"] == "restart"), None)

        self.assertEqual(step("bin/drift_lib/common.py")["programs"], ["drift-heal"])
        self.assertEqual(step("bin/drift-night-light", "kit/X.qml")["units"], sorted(EVERY + ["drift-night-light"]))
        self.assertEqual(step("bin/drift-night-light", "kit/X.qml")["programs"], ["drift-night-light"])
        self.assertIsNone(step("bin/drift_lib/lint.py", "bin/drift-calendar"))
        only_login = step("bin/drift-session")
        self.assertEqual((only_login["units"], only_login["login"], only_login["why"]), ([], ["drift-session"], "bin/drift-session"))

    def test_a_changed_helper_restarts_its_surface_only_if_it_runs(self):
        """The bar starts drift-nm-agent and keeps it: a change restarts the bar, but only
        while the helper runs in it; a surface that restarts for its own code needs no such check."""
        kept = {"drift-bar": {"drift-nm-agent": {"bin/drift-nm-agent"}, "drift-calendar": {"bin/drift-calendar"}}}

        def step(*paths):
            return next((s for s in derive([("M", p) for p in paths], PARTS, None, {}, {}, kept) if s["id"] == "restart"), None)

        agent = step("bin/drift-nm-agent")
        self.assertEqual((agent["units"], agent["helpers"], agent["why"]), (["drift-bar"], {"drift-bar": ["drift-nm-agent"]}, "bin/drift-nm-agent"))
        self.assertEqual(step("bin/drift-nm-agent", "kit/X.qml")["helpers"], {})
        self.assertEqual(step("bin/drift-nm-agent", "kit/X.qml")["units"], EVERY)
        self.assertEqual(step("bin/drift-calendar")["helpers"], {"drift-bar": ["drift-calendar"]})
        self.assertIsNone(step("bin/drift-other"))

    def test_lib_imports(self):
        text = "import os\nfrom drift_lib import common, paths\nfrom drift_lib.heal import heal\nimport drift_lib.x\n" \
               "def f():\n    from drift_lib.lazy import y\n"
        self.assertEqual(update.lib_imports(text, False), {"__init__", "common", "paths", "heal", "x", "lazy"})
        self.assertEqual(update.lib_imports("from . import deps\nfrom .paths import REPO\n", True), {"__init__", "deps", "paths"})
        self.assertEqual(update.lib_imports("from . import deps\n", False), set())
        self.assertEqual(update.lib_imports("def (:\n", False), set())

    def test_rename_is_delete_and_add(self):
        self.assertEqual(name_status("R100\ta.qml\tb.qml\nM\tc.js"), [("D", "a.qml"), ("A", "b.qml"), ("M", "c.js")])

    def test_whats_new(self):
        rec = lambda parents, subject, body="": f"{parents}\x1f{subject}\x1f{body}\x1e\n"
        log = (rec("a b", "Merge pull request #12 from x/issue/9-y", "Battery warnings (#9)\n")
               + rec("c", "dock: one pixel lower", "After the merge: drift reload dock\n")
               + rec("d e", "Merge branch 'main' into issue/3-z")
               + rec("f g", "Merge pull request #11 from x/issue/10-y", "Launcher search\n\nAfter the merge: log out and in once\n")
               + rec("h i", "Merge pull request #10 from x/y"))
        self.assertEqual(whats_new(log), (
            ["Battery warnings (#9)", "dock: one pixel lower", "Launcher search (#11)", "Merge pull request #10 from x/y"],
            ["drift reload dock", "log out and in once (#11)"]))
        self.assertEqual(whats_new(""), ([], []))


def detached(proc):
    """A program a surface started with execDetached: reparented to the user's systemd (pid 1 here)."""
    return {"proc": proc, "parent": "1"}


def child(proc, of):
    """A program started by the `of`-th entry (0: the unit's main qs) of the same unit."""
    return {"proc": proc, "parent": of}


class NewPart(unittest.TestCase):
    """A part an update brings with a service of its own is enabled and started, and
    Hyprland reloads once more so the binds for it are there."""
    PARTS = {**PARTS, "desktop": {"kind": "surface", "qs": "desktop", "service": "drift-desktop"},
             "help": {"kind": "surface", "qs": "help", "service": "drift-help", "onDemand": True}}

    def test_an_added_part_with_a_service_is_enabled(self):
        steps = derive([("A", "parts/desktop/part.json"), ("A", "parts/desktop/shell.qml")], self.PARTS)
        step = next(s for s in steps if s["id"] == "enable")
        self.assertEqual(step["units"], ["drift-desktop"])
        ids = [s["id"] for s in steps]
        self.assertLess(ids.index("install"), ids.index("enable"))
        self.assertLess(ids.index("migrate"), ids.index("enable"))

    def test_a_unit_new_to_a_part_here_is_enabled(self):
        """drift-playerctld comes with the media part's part.json `units`; install links it, enable starts it."""
        parts = {**self.PARTS, "media": {"kind": "widget", "units": ["drift-playerctld"]}}
        steps = derive([("M", "parts/media/part.json"), ("A", "systemd/drift-playerctld.service")], parts)
        step = next(s for s in steps if s["id"] == "enable")
        self.assertEqual((step["parts"], step["units"]), (["media"], ["drift-playerctld"]))
        ids = [s["id"] for s in steps]
        self.assertLess(ids.index("install"), ids.index("enable"))
        self.assertNotIn("enable", [s["id"] for s in derive([("M", "systemd/drift-playerctld.service")], parts)])

    def test_a_changed_or_on_demand_part_is_not(self):
        for changes in ([("M", "parts/desktop/part.json")], [("A", "parts/help/part.json")], [("A", "parts/time/part.json")]):
            self.assertNotIn("enable", [s["id"] for s in derive(changes, self.PARTS)], changes)

    def run_enable(self, off=(), code=0, hypr_env=True):
        calls = []

        def run(argv, **kw):
            calls.append(argv)
            return subprocess.CompletedProcess(argv, code, "", "" if code == 0 else "Unit not found")
        env = {"HYPRLAND_INSTANCE_SIGNATURE": "x"} if hypr_env else {}
        step = {"id": "enable", "parts": ["desktop", "dock"], "units": ["drift-desktop", "drift-dock"]}
        with mock.patch.object(update.subprocess, "run", run), mock.patch("drift_lib.registry.off_ids", lambda: list(off)), \
                mock.patch.object(update.hypr, "release", lambda: calls.append(["reload"]) or ""), \
                mock.patch.dict(update.os.environ, env, clear=False):
            if not hypr_env:
                update.os.environ.pop("HYPRLAND_INSTANCE_SIGNATURE", None)
            return update.run_step(step, Path("."), self.PARTS), calls

    def test_enables_starts_and_reloads_hyprland(self):
        (state, text), calls = self.run_enable()
        self.assertEqual(state, "ok")
        self.assertIn(["systemctl", "--user", "enable", "--now", "drift-desktop.service"], calls)
        self.assertEqual(calls[-1], ["reload"])
        self.assertIn("reloaded", text)

    def test_a_part_switched_off_stays_off(self):
        (state, text), calls = self.run_enable(off=["desktop"])
        self.assertNotIn(["systemctl", "--user", "enable", "--now", "drift-desktop.service"], calls)
        self.assertIn("desktop switched off here", text)
        (state, _), calls = self.run_enable(off=["desktop", "dock"])
        self.assertEqual((state, calls), ("skipped", []))

    def test_a_unit_that_does_not_start_fails_the_step(self):
        (state, text), _ = self.run_enable(code=1)
        self.assertEqual(state, "failed")
        self.assertIn("Unit not found", text)


class Restart(unittest.TestCase):
    """run_restart on a made-up cgroup per unit, with the helpers the repo's part.json files list. The
    first program of a unit is its main qs; the others are its children unless detached() or child()."""

    BAR = ["qs", "inotifywait", "nmcli", "nvidia-smi", ("drift-nm-agent", "/usr/bin/python3\0/h/.local/bin/drift-nm-agent")]
    CLIPBOARD = ["qs", ("drift-clip-store", "/usr/bin/python3\0/h/.local/bin/drift-clip-store"), "wl-paste"]

    def restart(self, main=True, **units):
        parts = {i: json.loads((BIN.parent / f"parts/{i}/part.json").read_text()) for i in ("bar", "clipboard", "calendar")}
        restarted, mains = [], {}

        def run(argv, **kw):
            if argv[0] == "hyprctl":
                out = "{}"
            elif "is-active" in argv:
                out = "active\n"
            elif "MainPID" in argv:
                out = (mains[argv[-1]] if main else "0") + "\n"
            elif "show" in argv:
                out = f"/{argv[-1]}\n"
            elif argv[0] == "qs":
                restarted.append("reload " + argv[2])
                out = ""
            else:
                restarted.append(argv[-1])
                out = ""
            return subprocess.CompletedProcess(argv, 0, out, "")

        with tempfile.TemporaryDirectory() as d:
            root, pid = Path(d), 100
            for unit, procs in units.items():
                pids = []
                for p in procs:
                    parent = p.get("parent", 0) if isinstance(p, dict) else 0
                    p = p["proc"] if isinstance(p, dict) else p
                    comm, cmdline = p if isinstance(p, tuple) else (p, p)
                    pid += 1
                    ppid = "1" if not pids else parent if isinstance(parent, str) else pids[parent]
                    pids.append(str(pid))
                    (root / str(pid)).mkdir()
                    (root / str(pid) / "comm").write_text(comm + "\n")
                    (root / str(pid) / "cmdline").write_text(cmdline + "\0")
                    (root / str(pid) / "stat").write_text(f"{pid} ({comm}) S {ppid} {pid} 0\n")
                mains["drift-" + unit] = pids[0]
                cg = root / ("drift-" + unit)
                cg.mkdir()
                (cg / "cgroup.procs").write_text("\n".join(pids))
            with mock.patch.object(update, "CGROUP_ROOT", root), mock.patch.object(update, "PROC", root), \
                    mock.patch.object(update.subprocess, "run", run):
                state, text = update.run_restart(["drift-" + u for u in units], parts)
        return state, text, restarted

    def test_own_helpers_do_not_block(self):
        state, text, done = self.restart(bar=self.BAR, clipboard=self.CLIPBOARD)
        self.assertEqual((state, done), ("ok", ["drift-bar", "drift-clipboard"]), text)

    def test_what_its_qml_runs_does_not_block(self):
        """pw-dump of kit/services/Audio.qml held the bar and the OSD; no name list needed."""
        bar = ["qs", ("pw-dump", "pw-dump"), ("nmcli", "/usr/bin/nmcli\0-t\0monitor"), "inotifywait",
               ("python3", "/usr/bin/python3\0/h/.local/bin/drift-nm-agent"),
               ("python3", "/usr/bin/python3\0/h/.local/bin/drift-bt-agent"),
               "sh", child("some-new-reader", 6)]
        state, text, done = self.restart(bar=bar, osd=["qs", "pw-dump"])
        self.assertEqual((state, done), ("ok", ["drift-bar", "drift-osd"]), text)

    def test_a_program_started_for_the_user_blocks(self):
        state, text, done = self.restart(osd=["qs", "pw-dump", detached("foot")])
        self.assertEqual((state, done), ("pending", []))
        self.assertIn("drift-osd (foot would end with it)", text)

    def test_an_app_or_another_script_blocks(self):
        other = ("python3", "/usr/bin/python3\0/usr/bin/lutris")
        state, text, done = self.restart(bar=self.BAR + [detached("firefox")], clipboard=self.CLIPBOARD + [detached(other)])
        self.assertEqual((state, done), ("pending", ["reload bar", "reload clipboard"]))
        self.assertIn("drift-bar (firefox would end with it), reloaded meanwhile", text)
        self.assertIn("drift-clipboard (lutris would end with it)", text)

    def test_detached_helpers_count_for_their_own_surface_only(self):
        _, text, done = self.restart(bar=self.BAR + [detached("drift-calendar")],
                                     clipboard=self.CLIPBOARD + [detached("nmcli")])
        self.assertEqual(done, ["drift-bar", "reload clipboard"])
        self.assertIn("drift-clipboard (nmcli would end with it)", text)

    def test_keep_awake_blocks(self):
        _, text, done = self.restart(bar=self.BAR + ["systemd-inhibit", child("sleep", 5)])
        self.assertEqual(done, ["reload bar"])
        self.assertIn("(systemd-inhibit would end with it)", text)

    def test_without_a_main_pid_every_unlisted_program_blocks(self):
        _, text, done = self.restart(main=False, osd=["qs", "pw-dump"])
        self.assertIn("drift-osd (pw-dump would end with it)", text)


class ServiceRestart(unittest.TestCase):
    """run_restart for the services that run a program of bin/, with a stand-in systemctl."""

    def restart(self, active, programs=("drift-night-light", "drift-wallpaper"), login=(), since=None, started=0,
                own_cgroup="/user.slice/app.slice/term.scope", fullscreen=True):
        calls = []

        def run(argv, **kw):
            out = ""
            if argv[0] == "hyprctl":
                out = json.dumps({"fullscreen": fullscreen})
            elif "is-active" in argv:
                out = "active\n" if argv[-1] in active else "inactive\n"
            elif "ControlGroup" in argv:
                out = f"/user.slice/app.slice/{argv[-1]}.service\n"
            elif "ActiveEnterTimestampMonotonic" in argv:
                out = f"{started}\n"
            else:
                calls.append(" ".join(argv[2:]))
            return subprocess.CompletedProcess(argv, 0, out, "")

        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "self").mkdir()
            (Path(d) / "self/cgroup").write_text(f"0::{own_cgroup}\n")
            with mock.patch.object(update, "PROC", Path(d)), mock.patch.object(update.subprocess, "run", run):
                state, text = update.run_restart(list(programs), {}, list(programs), list(login), since)
        return state, text, calls

    def test_changed_script_running_unit_restarts(self):
        state, text, calls = self.restart({"drift-night-light", "drift-wallpaper"})
        self.assertEqual((state, calls), ("ok", ["restart drift-night-light", "restart drift-wallpaper"]))
        self.assertEqual(text, "restarted drift-night-light, drift-wallpaper")

    def test_unit_not_running_is_not_started(self):
        state, text, calls = self.restart({"drift-wallpaper"})
        self.assertEqual((state, text, calls), ("ok", "restarted drift-wallpaper", ["restart drift-wallpaper"]))
        self.assertEqual(self.restart(set())[::2], ("skipped", []))

    def test_restarted_since_the_pull_is_left(self):
        """drift-wallpaper ends itself when its file changes; systemd started the new one already."""
        state, text, calls = self.restart({"drift-wallpaper"}, programs=["drift-wallpaper"], since=100.0, started=100_500_000)
        self.assertEqual((state, calls), ("ok", []))
        self.assertEqual(text, "drift-wallpaper had restarted on the new version already")
        _, _, calls = self.restart({"drift-wallpaper"}, programs=["drift-wallpaper"], since=100.0, started=99_000_000)
        self.assertEqual(calls, ["restart drift-wallpaper"])

    def test_the_unit_this_update_runs_in_waits(self):
        state, text, calls = self.restart({"drift-night-light"}, programs=["drift-night-light"],
                                          own_cgroup="/user.slice/app.slice/drift-night-light.service/sub")
        self.assertEqual((state, calls), ("pending", []))
        self.assertIn("restart pending: drift-night-light (this update runs in it)", text)

    def test_a_helper_restarts_its_surface_only_while_it_runs(self):
        names = {"drift-bar": {"qs", "drift-nm-agent"}}
        for running, calls in ((True, ["restart drift-bar"]), (False, [])):
            gone = {"drift-bar": {"qs"}}
            with mock.patch.object(update, "cgroup_names", lambda u: (names if running else gone)[u]), \
                    mock.patch.object(update, "cgroup_strangers", lambda u, h=(): []):
                got = self.restart_surface({"drift-bar"}, {"drift-bar": ["drift-nm-agent"]})
            self.assertEqual(got, calls, running)

    def restart_surface(self, active, helpers):
        calls = []

        def run(argv, **kw):
            out = ""
            if argv[0] == "hyprctl":
                out = json.dumps({"fullscreen": False})
            elif "is-active" in argv:
                out = "active\n" if argv[-1] in active else "inactive\n"
            elif "ControlGroup" in argv:
                out = f"/user.slice/app.slice/{argv[-1]}.service\n"
            else:
                calls.append(" ".join(argv[2:]))
            return subprocess.CompletedProcess(argv, 0, out, "")

        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "self").mkdir()
            (Path(d) / "self/cgroup").write_text("0::/user.slice/app.slice/term.scope\n")
            with mock.patch.object(update, "PROC", Path(d)), mock.patch.object(update.subprocess, "run", run):
                update.run_restart(sorted(helpers), {}, (), (), None, helpers)
        return calls

    def test_login_programs_are_named_not_run(self):
        state, text, calls = self.restart({"drift-night-light"}, programs=[], login=["drift-session"])
        self.assertEqual((state, calls), ("ok", []))
        self.assertEqual(text, "drift-session: the new version runs from the next login")


GIT = ["git", "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false", "-c", "tag.gpgSign=false", "-c", "init.defaultBranch=main"]
STUB = '#!/bin/sh\necho "$*" >>"$DRIFT_TEST_LOG"\n'
# A bin/drift whose `test` (run by `drift update --test` in a clean copy) fails while RED is in the
# commit and, given DRIFT_RACE, runs it meanwhile (main moves on).
RED_STUB = """#!/usr/bin/env python3
import os, subprocess, sys
with open(os.environ["DRIFT_TEST_LOG"], "a") as f:
    f.write(" ".join(sys.argv[1:]) + "\\n")
if sys.argv[1:2] == ["test"]:
    if os.environ.get("DRIFT_RACE"):
        subprocess.run(["sh", os.environ["DRIFT_RACE"]], check=True)
    if os.path.exists("RED"):
        print("FAIL  unit: red")
        print("run again while fixing: drift test unit")
        sys.exit(1)
    print("ok    all")
"""


class Repo(unittest.TestCase):
    """origin (bare), a clone where upstream work lands, and `here` (the machine's checkout)."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-update-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.log = self.root / "calls.log"
        stubs = self.root / "stubs"
        stubs.mkdir()
        # Nothing runs: no unit is active, no fullscreen window.
        # A surface answers its IPC (health check after a restart).
        for name, text in {"systemctl": 'echo inactive', "hyprctl": 'echo "{}"', "qs": 'echo "target x"',
                           "notify-send": 'echo "notify $*" >>"$DRIFT_TEST_LOG"'}.items():
            (stubs / name).write_text(f"#!/bin/sh\n{text}\n")
            (stubs / name).chmod(0o755)
        # Under the pre-commit hook GIT_DIR & co. point at the real repo: never let them through.
        self.env = {**git_env(), "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t",
                    "GIT_COMMITTER_EMAIL": "t@t", "DRIFT_TEST_LOG": str(self.log), "PATH": f"{stubs}:{os.environ['PATH']}",
                    "DRIFT_HOME": str(self.root / "home"), "DRIFT_SETTLE_S": "0.1"}
        self.git(self.root, "init", "-q", "--bare", "origin.git")
        self.up = self.root / "up"
        self.git(self.root, "clone", "-q", "origin.git", "up")
        self.write(self.up, "bin/drift", STUB, exe=True)
        self.write(self.up, "deps.json", '{"deps": [], "sources": {}}')
        self.write(self.up, "parts/style/part.json", json.dumps({"kind": "core"}))
        self.write(self.up, "parts/launcher/part.json", json.dumps({"kind": "surface", "qs": "launcher", "service": "drift-launcher"}))
        self.write(self.up, "surfaces/launcher/shell.qml", "import QtQuick\n")
        self.commit("start")
        self.git(self.up, "tag", "v0.1.0")
        self.git(self.up, "push", "-q", "origin", "main", "--tags")
        self.here = self.root / "here"
        self.git(self.root, "clone", "-q", "origin.git", "here")

    def git(self, cwd, *args):
        subprocess.run(GIT + list(args), cwd=cwd, env=self.env, check=True, capture_output=True)

    def write(self, repo, path, text, exe=False):
        f = repo / path
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_text(text)
        if exe:
            f.chmod(0o755)

    def commit(self, msg, repo=None):
        self.git(repo or self.up, "add", "-A")
        self.git(repo or self.up, "commit", "-q", "-m", msg)

    def upstream_change(self, tag=None):
        """A new surface file on origin/main, as a fast-lane commit."""
        self.write(self.up, "surfaces/launcher/Search.qml", "import QtQuick\nItem {}\n")
        self.commit("launcher: search")
        if tag:
            self.git(self.up, "tag", tag)
        self.git(self.up, "push", "-q", "origin", "main", "--tags")

    def drift(self, *args):
        r = subprocess.run([sys.executable, str(BIN / "drift"), "update", *args], stdin=subprocess.DEVNULL, capture_output=True, text=True,
                           env={**self.env, "DRIFT_REPO": str(self.here)}, timeout=60)
        return r.returncode, r.stdout

    def check(self):
        code, out = self.drift("--check", "--json")
        return code, json.loads(out)

    def head(self):
        return subprocess.run(["git", "rev-parse", "HEAD"], cwd=self.here, capture_output=True, text=True, env=self.env).stdout.strip()

    def origin_main(self):
        return subprocess.run(["git", "rev-parse", "origin/main"], cwd=self.here, capture_output=True, text=True, env=self.env).stdout.strip()

    def calls(self):
        return self.log.read_text().splitlines() if self.log.exists() else []

    def test_a_program_a_part_gained_is_linked_and_one_it_dropped_unlinked(self):
        """after `drift update` an installed part's new program is in ~/.local/bin and doctor
        finds nothing half installed, also when a `git pull` by hand had moved the checkout first."""
        def ship(program, without=""):
            self.write(self.up, "parts/launcher/part.json", json.dumps(
                {"kind": "surface", "qs": "launcher", "service": "drift-launcher", "helpers": [program]}))
            self.write(self.up, f"parts/launcher/{program}", "#!/bin/sh\n", exe=True)
            if without:
                (self.up / "parts/launcher" / without).unlink()
            self.commit(f"launcher: {program}")
            self.git(self.up, "push", "-q", "origin", "main")

        def doctor_says():
            code = "from drift_lib import doctor, registry; doctor.check_install(registry.registry())"
            return subprocess.run([sys.executable, "-c", code], capture_output=True, text=True, check=True,
                                  env={**self.env, "DRIFT_REPO": str(self.here), "PYTHONPATH": str(BIN)}).stdout

        # `install` is the real one (this code, on the sandbox); the rest is only logged.
        self.write(self.up, "bin/drift", STUB + f'[ "$1" != install ] || exec {sys.executable} {BIN / "drift"} install\n', exe=True)
        self.write(self.up, "systemd/drift-launcher.service", "[Service]\nExecStart=qs -c launcher\n")
        self.write(self.up, "config/hyprland-portals.conf", "[preferred]\ndefault=hyprland\n")
        ship("drift-one")
        bins = self.root / "home/.local/bin"
        code, out = self.drift()
        self.assertEqual(code, 0, out)
        self.assertTrue((bins / "drift-one").is_symlink(), out)

        for pulled_by_hand, gone, new in ((False, "drift-one", "drift-two"), (True, "drift-two", "drift-three")):
            with self.subTest(pulled_by_hand=pulled_by_hand):
                ship(new, without=gone)
                if pulled_by_hand:
                    self.git(self.here, "pull", "-q", "--ff-only")
                    self.assertIn("half installed", doctor_says())
                code, out = self.drift()
                self.assertEqual(code, 0, out)
                self.assertTrue((bins / new).is_symlink(), out)
                self.assertFalse((bins / gone).is_symlink(), out)
                self.assertNotIn("half installed", doctor_says())
        before = len(self.calls())
        self.assertEqual(self.drift()[0], 0)
        self.assertEqual(len(self.calls()), before, "links as shipped: nothing runs")

    def test_up_to_date(self):
        code, info = self.check()
        self.assertEqual((code, info["behind"], info["refused"], info["branch"]), (0, 0, "", "main"))
        self.assertTrue(info["checked"] > 0)

    def test_behind_shows_what_is_new_and_update_brings_it(self):
        self.upstream_change()
        code, info = self.check()
        self.assertEqual((code, info["behind"], info["target"]), (0, 1, "origin/main"))
        self.assertEqual((info["entries"], info["manual"]), (["launcher: search"], []))
        self.assertEqual([c["subject"] for c in info["commits"]], ["launcher: search"])
        self.assertEqual([s["id"] for s in info["steps"]], ["restart", "doctor"])
        code, out = self.drift("--json")
        events = [json.loads(l) for l in out.splitlines()]
        self.assertEqual(code, 0, out)
        self.assertEqual(self.head(), self.origin_main())
        self.assertEqual([(e["step"], e["state"]) for e in events if e["state"] != "running"],
                         [("fetch", "ok"), ("pull", "ok"), ("restart", "skipped"), ("doctor", "ok")])
        self.assertEqual(self.calls(), ["doctor -q"])

    def test_a_machine_that_tests_main_waits_for_a_passing_full_run(self):
        """Where the daily run (or `drift test --fresh`) ran, an update to code the full
        `drift test` has not passed here is refused; a pass of that tree, or --untested, lets it go."""
        self.upstream_change()
        self.assertFalse(self.check()[1]["untested"], "no daily-run record: updates as before")
        state = self.root / "home/.local/state/drift"
        state.mkdir(parents=True)
        (state / "daily-test.json").write_text(json.dumps({"tree": "0" * 40, "passed": True, "commit": "0" * 40, "time": 1}))
        code, info = self.check()
        self.assertEqual((code, info["untested"], info["refused"]), (0, True, ""))
        self.assertIn("WARN  the full `drift test` has not passed", self.drift("--check")[1])
        before = self.head()
        code, out = self.drift("--json")
        events = [json.loads(l) for l in out.splitlines()]
        self.assertEqual((code, events[-1]["step"], events[-1]["state"]), (1, "fetch", "failed"), out)
        self.assertIn("drift update --test", events[-1]["text"])
        self.assertEqual(self.head(), before)
        tree = subprocess.run(["git", "rev-parse", "origin/main^{tree}"], cwd=self.here, capture_output=True, text=True,
                              env=self.env).stdout.strip()
        # A pass in a working copy is not enough (an ignored file may have made it pass); a clean one is.
        (state / "test-passed").write_text(f"{tree}\n")
        self.assertTrue(self.check()[1]["untested"])
        (state / "test-passed").write_text(f"{tree} clean\n")
        self.assertFalse(self.check()[1]["untested"])
        (state / "test-passed").unlink()
        (state / "daily-test.json").write_text(json.dumps({"tree": tree, "passed": True, "commit": "0" * 40, "time": 1}))
        self.assertFalse(self.check()[1]["untested"])
        (state / "daily-test.json").write_text(json.dumps({"tree": tree, "passed": False, "commit": "0" * 40, "time": 1}))
        self.assertEqual(self.drift()[0], 1)
        code, out = self.drift("--untested")
        self.assertEqual((code, self.head()), (0, self.origin_main()), out)

    def machine_tests_main(self):
        """This machine tests main: a daily-run record of other code."""
        state = self.root / "home/.local/state/drift"
        state.mkdir(parents=True, exist_ok=True)
        (state / "daily-test.json").write_text(json.dumps({"tree": "0" * 40, "passed": True, "commit": "0" * 40, "time": 1}))
        return state

    def rev(self, what):
        return subprocess.run(["git", "rev-parse", what], cwd=self.here, capture_output=True, text=True, env=self.env).stdout.strip()

    def test_main_moved_after_the_full_run_updates_as_far_as_it_passed(self):
        """`drift test --fresh` passed on main, then main moved on before `drift update`: the
        update goes to the commit that passed instead of refusing, and says the newest is not tested."""
        state = self.machine_tests_main()
        self.upstream_change()
        self.git(self.here, "fetch", "-q", "origin")
        tested = self.rev("origin/main")
        (state / "test-passed").write_text(self.rev("origin/main^{tree}") + " clean\n")
        self.write(self.up, "more.txt", "x\n")
        self.commit("more")
        self.git(self.up, "push", "-q", "origin", "main")
        code, info = self.check()
        self.assertEqual((info["untested"], info["tested"], info["behind"]), (True, tested, 2))
        self.assertIn("goes as far as 0.1.0 (+1), which passed", self.drift("--check")[1])
        code, out = self.drift("--json")
        events = [json.loads(l) for l in out.splitlines()]
        self.assertEqual((code, self.head()), (0, tested), out)
        self.assertEqual(events[1]["text"], "1 new commit(s), 0.1.0 (+1), tested here (0.1.0 (+2) not yet)")
        self.assertNotIn("test --force", self.calls())
        # Nothing passed after it: refused, with the way out.
        code, out = self.drift("--json")
        self.assertEqual((code, self.head(), json.loads(out.splitlines()[-1])["state"]), (1, tested, "failed"))

    def test_test_runs_the_full_test_then_updates_to_the_commit_it_tested(self):
        """`drift update --test` (Settings' "Test and update") tests the new code in a clean
        copy first, as `drift test --fresh`, and then updates to exactly that commit, though main
        moved on while the test ran."""
        state = self.machine_tests_main()
        race = self.root / "race.sh"
        race.write_text(f'cd "{self.up}" && echo y >later.txt && git add -A && git commit -qm later && git push -q origin main'
                        f' && cd "{self.here}" && git fetch -q origin\n')
        # The full test runs the clean copy's bin/drift with Python: red while RED is in the commit.
        self.write(self.up, "bin/drift", RED_STUB, exe=True)
        self.write(self.up, "RED", "")
        self.commit("red")
        self.git(self.up, "push", "-q", "origin", "main")
        before = self.head()
        code, out = self.drift("--json", "--test")
        events = [json.loads(l) for l in out.splitlines()]
        self.assertEqual((code, self.head()), (1, before), out)
        self.assertEqual([(e["step"], e["state"]) for e in events if e["state"] != "running"], [("fetch", "ok"), ("test", "failed")])
        self.assertTrue(events[-1]["text"].startswith("unit  ·  "), events[-1]["text"])
        self.assertIn("Drift: the daily test failed main", "\n".join(self.calls()))
        self.assertEqual(self.check()[1]["testFailed"], ["unit"])
        self.git(self.up, "rm", "-q", "RED")
        self.commit("green")
        self.git(self.up, "push", "-q", "origin", "main")
        self.git(self.here, "fetch", "-q", "origin")
        green = self.rev("origin/main")
        self.env["DRIFT_RACE"] = str(race)
        code, out = self.drift("--json", "--test")
        events = [json.loads(l) for l in out.splitlines()]
        self.assertEqual(code, 0, out)
        self.assertEqual([(e["step"], e["state"]) for e in events if e["state"] != "running"],
                         [("fetch", "ok"), ("test", "ok"), ("pull", "ok"), ("doctor", "ok")])
        self.assertIn("test --force", self.calls())
        # The commit it tested, not the one main moved to meanwhile.
        self.assertNotEqual(self.rev("origin/main"), green)
        self.assertEqual(self.head(), green)
        self.assertIn(self.rev("HEAD^{tree}") + " clean", (state / "test-passed").read_text())
        self.assertTrue(json.loads((state / "daily-test.json").read_text())["passed"])
        # The commit main moved to meanwhile is the next one to test.
        code, info = self.check()
        self.assertEqual((info["behind"], info["untested"], info["tested"], info["testFailed"]), (1, True, "", []))

    def test_changed_file_restarts_the_surface_after_the_checkout(self):
        """The running surface that loads a changed file restarts, and only once git has
        written the new version (the stand-in systemctl logs HEAD and the file at the restart)."""
        self.write(self.up, "surfaces/launcher/shell.qml", "import QtQuick\nItem {}\n")
        self.commit("launcher: new look")
        self.git(self.up, "push", "-q", "origin", "main")
        f = self.here / "surfaces/launcher/shell.qml"
        (self.root / "stubs/systemctl").write_text(
            '#!/bin/sh\ncase "$*" in\n*is-active*) echo active ;;\n*ActiveState*) printf "ActiveState=active\\nMainPID=7\\n" ;;\n'
            f'*restart*) echo "restart $3 $(git -C {self.here} rev-parse HEAD) $(tail -n1 {f})" >>"$DRIFT_TEST_LOG" ;;\nesac\n')
        code, out = self.drift()
        self.assertEqual(code, 0, out)
        self.assertIn("ok    Restart what runs changed files: restarted drift-launcher", out)
        self.assertEqual(self.calls(), [f"restart drift-launcher {self.origin_main()} Item {{}}", "doctor -q"])

    def test_changed_script_restarts_its_running_service(self):
        """The units come from systemd/*.service at the target; a distro program's unit
        (cliphist) and a script no unit runs are left; only the running unit restarts."""
        self.write(self.up, "systemd/drift-night-light.service", "[Service]\nExecStart=%h/.local/bin/drift-night-light\n")
        self.write(self.up, "systemd/drift-heal.service", "[Service]\nExecStart=%h/.local/bin/drift heal\n")
        self.write(self.up, "systemd/cliphist.service", "[Service]\nExecStart=wl-paste --watch cliphist store\n")
        self.write(self.up, "bin/drift-night-light", "#!/bin/sh\n", exe=True)
        self.write(self.up, "bin/drift-calendar", "#!/bin/sh\n", exe=True)
        self.write(self.up, "hypr/drift/autostart.lua", 'hl.exec_cmd("$HOME/.local/bin/drift-session")\n')
        self.write(self.up, "bin/drift-session", "#!/bin/sh\n", exe=True)
        self.commit("services")
        self.git(self.up, "push", "-q", "origin", "main")
        self.git(self.here, "pull", "-q")
        self.write(self.up, "bin/drift-night-light", "#!/bin/sh\necho new\n", exe=True)
        self.write(self.up, "bin/drift-calendar", "#!/bin/sh\necho new\n", exe=True)
        self.write(self.up, "bin/drift-session", "#!/bin/sh\necho new\n", exe=True)
        self.commit("night light: new")
        self.git(self.up, "push", "-q", "origin", "main")
        f = self.here / "bin/drift-night-light"
        (self.root / "stubs/systemctl").write_text(
            '#!/bin/sh\ncase "$*" in\n*is-active*drift-night-light*|*is-active*drift-heal*) echo active ;;\n*is-active*) echo inactive ;;\n'
            '*ActiveEnterTimestampMonotonic*) echo 1 ;;\n*ActiveState*) printf "ActiveState=active\\nMainPID=7\\n" ;;\n'
            f'*restart*) echo "restart $3 $(tail -n1 {f})" >>"$DRIFT_TEST_LOG" ;;\nesac\n')
        code, info = self.check()
        step = next(s for s in info["steps"] if s["id"] == "restart")
        self.assertEqual((step["units"], step["programs"], step["login"]), (["drift-night-light"], ["drift-night-light"], ["drift-session"]))
        code, out = self.drift()
        self.assertEqual(code, 0, out)
        self.assertIn("ok    Restart what runs changed files: restarted drift-night-light; "
                      "drift-session: the new version runs from the next login", out)
        self.assertEqual(self.calls(), ["restart drift-night-light echo new", "doctor -q"])

    def test_helpers_and_data_files_of_programs(self):
        """The bar's helpers that exist in bin/ are kept programs of it; a program's files
        include the parts/ data files its own text names, found by that text, not by a list."""
        self.write(self.up, "bin/drift-nm-agent", "#!/usr/bin/env python3\nfrom drift_lib import common\n", exe=True)
        self.write(self.up, "bin/drift_lib/common.py", "X = 1\n")
        self.write(self.up, "bin/drift-night-light", '#!/bin/sh\nf="$d/../parts/nightLight/defaults.js"\n'
                   'x=parts/gone/defaults.js\n', exe=True)
        self.write(self.up, "parts/nightLight/defaults.js", "nightTemp: 3400,\n")
        self.commit("programs")
        parts = {"bar": {"qs": "bar", "service": "drift-bar", "helpers": ["drift-nm-agent", "sh"]}}
        self.assertEqual(update.kept_at(self.up, "HEAD", parts),
                         {"drift-bar": {"drift-nm-agent": {"bin/drift-nm-agent", "bin/drift_lib/__init__.py", "bin/drift_lib/common.py"}}})
        self.assertEqual(update.program_files(self.up, "HEAD", "bin/drift-night-light"),
                         {"bin/drift-night-light", "parts/nightLight/defaults.js"})
        step = next(s for s in derive([("M", "parts/nightLight/defaults.js")], {**PARTS, "nightLight": {"kind": "tool"}}, {"surfaces/bar": set()},
                                      {"drift-night-light": update.program_files(self.up, "HEAD", "bin/drift-night-light")})
                    if s["id"] == "restart")
        self.assertIn("drift-night-light", step["units"])
        self.assertEqual(step["programs"], ["drift-night-light"])

    def test_a_program_in_its_part_is_found_by_unit_and_by_another_parts_helpers(self):
        """A helper one part needs lives in that part; a unit's ExecStart and the bar's
        `helpers` still find it there (parts/wifi/drift-nm-agent, parts/nightLight/drift-night-light)."""
        self.write(self.up, "parts/wifi/drift-nm-agent", "#!/usr/bin/env python3\nfrom drift_lib import common\n", exe=True)
        self.write(self.up, "bin/drift_lib/common.py", "X = 1\n")
        self.write(self.up, "parts/nightLight/drift-night-light", "#!/bin/sh\n", exe=True)
        self.write(self.up, "systemd/drift-night-light.service", "[Service]\nExecStart=%h/.local/bin/drift-night-light\n")
        self.commit("in parts")
        parts = {"bar": {"qs": "bar", "service": "drift-bar", "helpers": ["drift-nm-agent"]}}
        self.assertEqual(update.kept_at(self.up, "HEAD", parts),
                         {"drift-bar": {"drift-nm-agent": {"parts/wifi/drift-nm-agent", "bin/drift_lib/__init__.py", "bin/drift_lib/common.py"}}})
        self.assertEqual(update.programs_at(self.up, "HEAD")[0]["drift-night-light"], {"parts/nightLight/drift-night-light"})
        changes = [("M", "parts/nightLight/drift-night-light")]
        programs = update.programs_for(changes, self.up, "HEAD")[0]
        self.assertEqual(update.restarts(changes, {}, {}, programs), {"drift-night-light": ["parts/nightLight/drift-night-light"]},
                         "a change in the part alone restarts its service")
        self.assertEqual(update.programs_for([("M", "docs/X.md")], self.up, "HEAD"), ({}, {}))

    def test_loads_at_reads_which_parts_a_file_names(self):
        self.write(self.up, "surfaces/launcher/Grid.qml", 'import "parts/dock/geometry.js" as G\n')
        self.write(self.up, "kit/qs/A.qml", "// defaults from parts/style/defaults.js\n")
        self.write(self.up, "parts/time/Widget.qml", 'import "../landing" // parts/landing\n')
        self.commit("names")
        self.assertEqual(update.loads_at(self.up, "HEAD"),
                         {"surfaces/launcher": {"dock"}, "kit": {"style"}, "parts/time": {"landing"}})

    def broken_launcher(self):
        """A stand-in systemctl for a launcher that runs while its shell.qml has no "broken" in it
        and exits at once (systemd starts it again, a new PID) while it has; restarts are logged."""
        f = self.here / "surfaces/launcher/shell.qml"
        (self.root / "stubs/systemctl").write_text(
            '#!/bin/sh\ncase "$*" in\n*is-active*) echo active ;;\n'
            f'*ActiveState*) if grep -q broken {f}; then echo ActiveState=activating; echo MainPID=$$; '
            'else echo ActiveState=active; echo MainPID=7; fi ;;\n'
            '*reset-failed*) echo "reset-failed $3" >>"$DRIFT_TEST_LOG" ;;\n'
            f'*restart*) echo "restart $3 $(tail -n1 {f})" >>"$DRIFT_TEST_LOG" ;;\nesac\n')
        self.write(self.up, "surfaces/launcher/shell.qml", "import QtQuick\nItem { broken }\n")
        self.commit("launcher: broken")
        self.git(self.up, "push", "-q", "origin", "main")

    def test_a_surface_that_does_not_come_up_takes_the_update_back(self):
        """The launcher does not run on the new version: the checkout goes back to the commit
        it came from, the launcher restarts on the old file, and the update says so (exit 1)."""
        old = self.head()
        self.broken_launcher()
        code, out = self.drift("--json")
        events = [(e["step"], e["state"]) for e in map(json.loads, out.splitlines()) if e["state"] != "running"]
        self.assertEqual(code, 1, out)
        self.assertEqual(self.head(), old)
        self.assertEqual(events, [("fetch", "ok"), ("pull", "ok"), ("restart", "ok"), ("health", "failed"),
                                  ("restart", "ok"), ("health", "ok"), ("doctor", "ok"), ("back", "ok")])
        self.assertIn("drift-launcher: it stopped and systemd is starting it again", out)
        self.assertEqual(self.calls(), ["restart drift-launcher Item { broken }", "reset-failed drift-launcher",
                                        "restart drift-launcher import QtQuick", "doctor -q"])
        self.assertFalse((self.root / "home/.local/state/drift/updates/pending.json").exists())
        # The commit that failed is remembered: the next update names it and restarts nothing.
        failed = json.loads((self.root / "home/.local/state/drift/updates/failed.json").read_text())
        self.assertEqual(failed["commit"], self.origin_main())
        self.assertIn("drift-launcher: it stopped and systemd is starting it again", failed["why"])
        self.log.unlink()
        code, out = self.drift()
        self.assertEqual(code, 1, out)
        self.assertIn("FAIL  Look for updates: 0.1.0 (+1) failed here at ", out)
        self.assertIn("(drift-launcher: it stopped", out)
        self.assertIn("`--force` tries this one again", out)
        self.assertEqual((self.head(), self.calls()), (old, []))
        code, info = self.check()
        self.assertEqual((info["behind"], info["refused"]), (1, info["failedHere"]))
        self.assertIn("failed here at", info["failedHere"])
        # A newer commit on origin: tried again.
        self.write(self.up, "surfaces/launcher/shell.qml", "import QtQuick\nItem { fixed }\n")
        self.commit("launcher: fixed")
        self.git(self.up, "push", "-q", "origin", "main")
        code, info = self.check()
        self.assertEqual((info["behind"], info["refused"], info["failedHere"]), (2, "", ""))

    def test_force_tries_the_failed_commit_again(self):
        old = self.head()
        self.broken_launcher()
        self.assertEqual(self.drift()[0], 1)
        self.log.unlink()
        code, out = self.drift("--force")
        self.assertEqual(code, 1, out)
        self.assertEqual(self.head(), old)
        self.assertEqual(self.calls()[0], "restart drift-launcher Item { broken }")
        # It came up this time (the launcher runs with any file): forgotten.
        (self.root / "stubs/systemctl").write_text('#!/bin/sh\ncase "$*" in\n*is-active*) echo active ;;\n'
                                                   '*ActiveState*) echo ActiveState=active; echo MainPID=7 ;;\nesac\n')
        code, out = self.drift("--force")
        self.assertEqual((code, self.head()), (0, self.origin_main()), out)
        self.assertFalse((self.root / "home/.local/state/drift/updates/failed.json").exists())

    def test_one_update_at_a_time(self):
        """A second `drift update` while one runs says which and ends with 1; --check still answers."""
        self.write(self.up, "bin/drift", '#!/bin/sh\necho "$*" >>"$DRIFT_TEST_LOG"\n[ "$1" = install ] && sleep 3\nexit 0\n', exe=True)
        self.write(self.up, "parts/launcher/part.json", json.dumps({"kind": "surface", "qs": "launcher", "service": "drift-launcher", "what": "new"}))
        self.commit("launcher: part.json")
        self.git(self.up, "push", "-q", "origin", "main")
        first = subprocess.Popen([sys.executable, str(BIN / "drift"), "update"], stdout=subprocess.PIPE, text=True,
                                 env={**self.env, "DRIFT_REPO": str(self.here)})
        self.addCleanup(first.stdout.close)
        self.addCleanup(first.wait)
        lock = self.root / "home/.local/state/drift/updates/lock"
        end = time.monotonic() + 20
        while time.monotonic() < end and not (lock.exists() and lock.read_text().strip()):
            time.sleep(0.05)
        code, out = self.drift()
        self.assertEqual(code, 1, out)
        self.assertIn(f"FAIL  Look for updates: an update is running (`drift update`, pid {first.pid}, since ", out)
        code, out = self.drift("--back")
        self.assertIn("an update is running", out)
        self.assertEqual(self.check()[0], 0)
        self.assertEqual(first.wait(60), 0)
        self.assertEqual(lock.read_text(), "")
        self.assertEqual(self.drift()[0], 0)

    def test_a_surface_without_its_own_quickshell_needs_no_ipc_answer(self):
        """A unit that runs a watcher and starts Quickshell only while it shows something; restarted
        with nothing showing it answers no IPC, and the update keeps the new version."""
        self.write(self.up, "parts/toasts/part.json", json.dumps({"kind": "surface", "qs": "toasts", "service": "drift-toasts"}))
        self.write(self.up, "systemd/drift-toasts.service", "[Service]\nExecStart=%h/.local/bin/drift-toasts\n")
        self.write(self.up, "surfaces/toasts/shell.qml", "import QtQuick\n")
        self.commit("toasts")
        self.git(self.up, "push", "-q", "origin", "main")
        self.git(self.here, "pull", "-q")
        self.write(self.up, "surfaces/toasts/shell.qml", "import QtQuick\nItem {}\n")
        self.commit("toasts: a new look")
        self.git(self.up, "push", "-q", "origin", "main")
        (self.root / "stubs/qs").write_text('#!/bin/sh\necho "qs $*" >>"$DRIFT_TEST_LOG"\nexit 1\n')
        (self.root / "stubs/systemctl").write_text(
            '#!/bin/sh\ncase "$*" in\n*is-active*drift-toasts*) echo active ;;\n*is-active*) echo inactive ;;\n'
            '*ActiveState*) printf "ActiveState=active\\nMainPID=7\\n" ;;\n'
            '*restart*) echo "restart $3" >>"$DRIFT_TEST_LOG" ;;\nesac\n')
        code, out = self.drift("--json")
        events = [(e["step"], e["state"]) for e in map(json.loads, out.splitlines()) if e["state"] != "running"]
        self.assertEqual(code, 0, out)
        self.assertEqual(self.head(), self.origin_main())
        self.assertNotIn(("back", "ok"), events)
        self.assertIn(("health", "ok"), events)
        self.assertEqual([c for c in self.calls() if c.startswith(("restart", "qs"))], ["restart drift-toasts"])

    def test_a_unit_whose_condition_no_longer_holds_is_not_broken(self):
        """drift-heal restarted where its condition (the NVIDIA driver) fails stays inactive on
        purpose: the update keeps the new version."""
        self.write(self.up, "surfaces/launcher/shell.qml", "import QtQuick\nItem {}\n")
        self.commit("launcher: new look")
        self.git(self.up, "push", "-q", "origin", "main")
        (self.root / "stubs/systemctl").write_text(
            '#!/bin/sh\ncase "$*" in\n*is-active*) echo active ;;\n'
            '*ActiveState*) printf "ActiveState=inactive\\nMainPID=0\\nConditionResult=no\\n" ;;\nesac\n')
        code, out = self.drift()
        self.assertEqual(code, 0, out)
        self.assertEqual(self.head(), self.origin_main())
        self.assertNotIn("Go back", out)

    def test_a_pinned_checkout_goes_back_to_its_tag(self):
        self.git(self.here, "checkout", "-q", "v0.1.0")
        self.broken_launcher()
        self.git(self.up, "tag", "v0.2.0")
        self.git(self.up, "push", "-q", "origin", "--tags")
        code, out = self.drift()
        self.assertEqual(code, 1, out)
        self.assertIn("ok    Go back to the version before: now 0.1.0 again, where drift-launcher runs", out)
        self.assertEqual(subprocess.run(["git", "describe", "--tags"], cwd=self.here, capture_output=True, text=True, env=self.env).stdout.strip(), "v0.1.0")

    def test_back_by_hand_after_a_failed_step(self):
        """A failed step keeps the update owed and names `drift update --back`, which returns to the
        commit the update came from and clears what was owed."""
        old = self.head()
        self.write(self.up, "bin/drift", '#!/bin/sh\necho "$*" >>"$DRIFT_TEST_LOG"\n[ "$1" = install ] && exit 3\nexit 0\n', exe=True)
        self.write(self.up, "parts/launcher/part.json", json.dumps({"kind": "surface", "qs": "launcher", "service": "drift-launcher", "what": "new"}))
        self.commit("launcher: part.json")
        self.git(self.up, "push", "-q", "origin", "main")
        code, out = self.drift()
        self.assertEqual(code, 1, out)
        self.assertIn("FAIL  Link new and changed parts", out)
        self.assertIn("`drift update --back` returns to 0.1.0", out)
        pending = json.loads((self.root / "home/.local/state/drift/updates/pending.json").read_text())
        self.assertEqual((pending["from"], pending["to"]), (old, self.origin_main()))
        code, out = self.drift("--back")
        self.assertEqual(self.head(), old)
        self.assertIn("ok    Go back to the version before: now 0.1.0 again", out)
        self.assertNotIn("migrate", self.calls()[-3:])
        self.assertFalse((self.root / "home/.local/state/drift/updates/pending.json").exists())
        code, out = self.drift("--back")
        self.assertEqual(code, 1)
        self.assertIn("no update here to go back from", out)

    def test_back_by_hand_after_a_finished_update(self):
        """What docs/HELP.md promises: the version of before, also when every step went well. Once; the
        next update gets the newer one again."""
        old = self.head()
        self.upstream_change()
        self.assertEqual(self.drift()[0], 0)
        new = self.head()
        self.assertNotEqual(new, old)
        code, out = self.drift("--back")
        self.assertEqual((code, self.head()), (0, old), out)
        self.assertIn("ok    Go back to the version before: now 0.1.0 again", out)
        code, out = self.drift("--back")
        self.assertEqual((code, self.head()), (1, old), out)
        self.assertEqual(self.drift()[0], 0)
        self.assertEqual(self.head(), new)

    def test_no_way_back_to_a_version_drift_update_did_not_leave(self):
        self.upstream_change()
        self.assertEqual(self.drift()[0], 0)
        self.git(self.here, "reset", "-q", "--hard", "HEAD~1")
        self.git(self.here, "-c", "user.name=t", "-c", "user.email=t@localhost", "commit", "-q", "--allow-empty", "-m", "own")
        code, out = self.drift("--back")
        self.assertEqual(code, 1, out)
        self.assertIn("no update here to go back from", out)

    def hyprland_stand_in(self, errors='[""]'):
        """A running Hyprland as hyprctl answers: eval and reload are logged with the
        content hypr/drift.lua has at that moment ("missing" while git has it removed)."""
        f = self.here / "hypr/drift.lua"
        (self.root / "stubs/hyprctl").write_text(
            '#!/bin/sh\ncase "$1" in\neval|reload) echo "hyprctl $* :: $(cat ' + str(f) + ' 2>/dev/null || echo missing)" >>"$DRIFT_TEST_LOG"; echo ok ;;\n'
            "-j) [ \"$2\" = configerrors ] && echo '" + errors + "' || echo '{}' ;;\n*) echo '{}' ;;\nesac\n")
        self.env["HYPRLAND_INSTANCE_SIGNATURE"] = "test"

    def hypr_change(self, text):
        self.write(self.up, "hypr/drift.lua", text)
        self.commit("hypr: " + text)
        self.git(self.up, "push", "-q", "origin", "main")

    def test_a_change_in_hypr_holds_autoreload_and_reloads_once_after_the_checkout(self):
        """Hyprland's autoreload, firing between git's unlink and create of hypr/drift.lua,
        ran Hyprland on its defaults. Its autoreload is off from before git touches the file, and
        one reload runs once the new file is there; Hyprland's config errors are asked after it."""
        self.hypr_change("gaps 7")
        self.assertEqual(self.drift()[0], 0)
        self.log.unlink()
        self.hyprland_stand_in()
        self.hypr_change("gaps 9")
        code, out = self.drift()
        self.assertEqual(code, 0, out)
        hypr = [c for c in self.calls() if c.startswith("hyprctl")]
        self.assertEqual(hypr, ["hyprctl eval " + update.hypr.HOLD + " :: gaps 7", "hyprctl reload :: gaps 9"])
        self.assertIn("ok    Get the new version: now ", out)
        self.assertIn("; Hyprland's config reloaded", out)

    def test_config_errors_after_the_reload_are_said(self):
        self.hyprland_stand_in(errors='["hyprland.lua:9: module drift not found:", "stack traceback:"]')
        self.hypr_change("gaps 9")
        code, out = self.drift()
        self.assertIn("Hyprland: config errors after the reload: hyprland.lua:9: module drift not found: stack traceback:", out)

    def test_no_change_in_hypr_no_reload(self):
        self.hyprland_stand_in()
        self.upstream_change()
        self.assertEqual(self.drift()[0], 0)
        self.assertFalse([c for c in self.calls() if c.startswith("hyprctl")])
        # Nor without a Hyprland to ask, whatever changed.
        self.env.pop("HYPRLAND_INSTANCE_SIGNATURE")
        self.hypr_change("gaps 9")
        self.assertEqual(self.drift()[0], 0)
        self.assertFalse([c for c in self.calls() if c.startswith("hyprctl")])

    def test_the_way_back_holds_autoreload_too(self):
        self.write(self.up, "bin/drift", '#!/bin/sh\necho "$*" >>"$DRIFT_TEST_LOG"\n[ "$1" = install ] && exit 3\nexit 0\n', exe=True)
        self.hypr_change("gaps 9")
        self.hyprland_stand_in()
        self.assertEqual(self.drift()[0], 1)
        self.log.unlink()
        code, out = self.drift("--back")
        hypr = [c for c in self.calls() if c.startswith("hyprctl")]
        self.assertEqual(hypr, ["hyprctl eval " + update.hypr.HOLD + " :: gaps 9", "hyprctl reload :: missing"])
        self.assertIn("Go back to the version before: now 0.1.0 again", out)

    def merge_pr(self, n, branch, body):
        """Merge `branch` into main as GitHub's merge button does, and push."""
        self.git(self.up, "checkout", "-q", "main")
        self.git(self.up, "merge", "-q", "--no-ff", branch, "-m", f"Merge pull request #{n} from x/{branch}", "-m", body)
        self.git(self.up, "push", "-q", "origin", "main")

    def test_pull_requests_show_their_titles(self):
        self.git(self.up, "checkout", "-q", "-b", "issue/7-search")
        self.write(self.up, "surfaces/launcher/Search.qml", "import QtQuick\nItem {}\n")
        self.commit("launcher: search, first try")
        self.git(self.up, "checkout", "-q", "main")
        self.write(self.up, "README.md", "x\n")
        self.commit("readme: a line")
        self.git(self.up, "checkout", "-q", "issue/7-search")
        self.git(self.up, "merge", "-q", "--no-edit", "main")
        self.merge_pr(8, "issue/7-search", "Search in the launcher (#7)\n\nAfter the merge: log out and in once")
        code, info = self.check()
        self.assertEqual((code, info["entries"], info["manual"]),
                         (0, ["Search in the launcher (#7)", "readme: a line"], ["log out and in once (#8)"]),
                         "the merge of main into the branch and the commit inside the pull request are not listed")
        code, out = self.drift("--check")
        self.assertIn("  - Search in the launcher (#7)\n  - readme: a line\n\nBy hand after the update:\n  - log out and in once (#8)", out)
        code, out = self.drift()
        self.assertEqual(code, 0, out)
        self.assertTrue(out.rstrip().endswith("WARN  Do by hand: log out and in once (#8)"), out)

    def test_failed_step_stops_and_the_next_update_finishes(self):
        self.upstream_change()
        self.write(self.up, "bin/drift", '#!/bin/sh\necho "$*" >>"$DRIFT_TEST_LOG"\n'
                   '[ "$1" = doctor ] && [ -e "$DRIFT_TEST_FAIL" ] && { echo "WARN  x"; echo "boom"; exit 3; }\nexit 0\n', exe=True)
        self.commit("drift: fails")
        self.git(self.up, "push", "-q", "origin", "main")
        fail = self.root / "fail"
        fail.touch()
        self.env["DRIFT_TEST_FAIL"] = str(fail)
        code, out = self.drift("--json")
        last = json.loads(out.splitlines()[-1])
        self.assertEqual((code, last["step"], last["state"]), (1, "doctor", "failed"))
        self.assertIn("boom", last["text"])
        self.assertEqual(self.calls(), ["doctor -q"])
        code, info = self.check()
        self.assertEqual((info["behind"], info["resume"], [s["id"] for s in info["steps"]]), (0, True, ["doctor"]))
        fail.unlink()
        code, out = self.drift("--json")
        self.assertEqual(code, 0, out)
        self.assertEqual(self.calls(), ["doctor -q", "doctor -q"])
        self.assertEqual(self.check()[1]["steps"], [], "nothing owed after it finished")

    def test_dirty_is_refused(self):
        self.upstream_change()
        self.write(self.here, "deps.json", "mine\n")
        code, info = self.check()
        self.assertEqual(code, 1)
        self.assertIn("Local changes in 1 file(s): deps.json.", info["refused"])
        self.assertIn("--stash", info["refused"])
        self.assertEqual(info["entries"], ["launcher: search"], "what is new is still shown")
        before = self.head()
        code, out = self.drift("--json")
        self.assertEqual((code, self.head()), (1, before))
        self.assertEqual(json.loads(out.splitlines()[-1])["state"], "failed")

    def test_every_edited_file_is_named(self):
        self.upstream_change()
        names = ["deps.json", "bin/drift", "parts/style/part.json", "parts/launcher/part.json", "surfaces/launcher/shell.qml"]
        for n in names:
            (self.here / n).write_text((self.here / n).read_text() + "\n")
        _, info = self.check()
        self.assertEqual(sorted(info["edited"]), sorted(names))
        for n in names:
            self.assertIn(n, info["refused"])

    def test_stash_keeps_an_edit_across_the_update(self):
        """--stash puts the edit aside, updates and puts it back."""
        self.upstream_change()
        self.write(self.here, "deps.json", '{"deps": [], "sources": {}, "mine": 1}')
        code, out = self.drift("--json", "--stash")
        self.assertEqual(code, 0, out)
        self.assertEqual(self.head(), self.origin_main())
        self.assertIn('"mine": 1', (self.here / "deps.json").read_text())
        self.assertTrue((self.here / "surfaces/launcher/Search.qml").exists())
        pull = [json.loads(l) for l in out.splitlines() if '"pull"' in l][-1]
        self.assertEqual(pull["state"], "ok")
        self.assertIn("local edits are back", pull["text"])
        listed = subprocess.run(GIT + ["stash", "list"], cwd=self.here, env=self.env, capture_output=True, text=True).stdout
        self.assertEqual(listed, "")

    def test_stash_with_a_clash_keeps_the_stash(self):
        self.write(self.up, "surfaces/launcher/shell.qml", "import QtQuick\nItem { id: theirs }\n")
        self.commit("launcher: theirs")
        self.git(self.up, "push", "-q", "origin", "main")
        self.write(self.here, "surfaces/launcher/shell.qml", "import QtQuick\nItem { id: mine }\n")
        code, out = self.drift("--json", "--stash")
        self.assertEqual(self.head(), self.origin_main(), out)
        pull = [json.loads(l) for l in out.splitlines() if '"pull"' in l][-1]
        self.assertEqual(pull["state"], "pending", out)
        self.assertIn("kept in stash@{0}", pull["text"])
        self.assertIn("theirs", (self.here / "surfaces/launcher/shell.qml").read_text(), "no conflict markers left")
        self.assertNotIn("<<<<<<<", (self.here / "surfaces/launcher/shell.qml").read_text())
        listed = subprocess.run(GIT + ["stash", "list"], cwd=self.here, env=self.env, capture_output=True, text=True).stdout
        self.assertIn("drift update --stash", listed)
        shown = subprocess.run(GIT + ["stash", "show", "-p"], cwd=self.here, env=self.env, capture_output=True, text=True).stdout
        self.assertIn("mine", shown)

    def test_doctor_names_tracked_edits(self):
        self.write(self.here, "deps.json", "mine\n")
        code = "from drift_lib import doctor; doctor.check_untracked()"
        said = subprocess.run([sys.executable, "-c", code], capture_output=True, text=True, check=True,
                              env={**self.env, "DRIFT_REPO": str(self.here), "PYTHONPATH": str(BIN)}).stdout
        self.assertIn("WARN", said)
        self.assertIn("1 tracked file(s) edited here: deps.json", said)

    def test_untracked_files_are_no_local_changes(self):
        self.upstream_change()
        self.write(self.here, "notes.txt", "x")
        self.assertEqual(self.check()[1]["refused"], "")

    def test_diverged_is_refused(self):
        self.upstream_change()
        self.write(self.here, "mine.txt", "x")
        self.commit("mine", self.here)
        code, info = self.check()
        self.assertEqual((code, info["ahead"], info["behind"]), (1, 1, 1))
        self.assertIn("have split", info["refused"])

    def test_pinned_tag_offers_the_newest_tag(self):
        self.git(self.here, "checkout", "-q", "v0.1.0")
        self.upstream_change(tag="v0.2.0")
        self.write(self.up, "late.txt", "x")
        self.commit("after the tag")
        self.git(self.up, "push", "-q", "origin", "main")
        code, info = self.check()
        self.assertEqual((code, info["pinned"], info["target"], info["behind"]), (0, "v0.1.0", "v0.2.0", 1))
        code, out = self.drift()
        self.assertEqual(code, 0, out)
        tag = subprocess.run(["git", "describe", "--tags", "--exact-match"], cwd=self.here, capture_output=True, text=True, env=self.env).stdout.strip()
        self.assertEqual(tag, "v0.2.0")

    def test_the_version_is_in_words_and_ignores_other_local_tags(self):
        """A local backup tag is no version; "0.1.0 (+2)", not "pre-stage4-2-gabc1234"."""
        self.upstream_change()
        self.write(self.up, "more.txt", "x")
        self.commit("more")
        self.git(self.up, "push", "-q", "origin", "main")
        self.git(self.here, "fetch", "-q")
        self.git(self.here, "tag", "pre-stage4", "origin/main")  # a local tag on the newest commit
        code, info = self.check()
        self.assertEqual((code, info["version"], info["since"], info["targetVersion"]), (0, "0.1.0", 0, "0.1.0 (+2)"), info)
        _, out = self.drift("--check")
        self.assertIn("Drift 0.1.0 (", out)
        self.assertIn("New: 0.1.0 (+2), 2 change(s) since yours", out)
        self.assertNotIn("pre-stage4", out)
        self.assertNotIn("-g", out)

    def test_without_a_release_tag_the_version_is_the_commit_and_its_date(self):
        self.git(self.here, "tag", "-d", "v0.1.0")
        self.git(self.here, "tag", "pre-stage4")
        self.assertRegex(update.describe(self.here), r"^commit [0-9a-f]{7,} of \d{4}-\d\d-\d\d \d\d:\d\d$")
        self.write(self.here, "surfaces/launcher/shell.qml", "import QtQuick\nItem {}\n")
        self.assertTrue(update.describe(self.here).endswith(", with local changes"))

    def test_detached_elsewhere_is_refused(self):
        self.upstream_change()
        self.git(self.here, "fetch", "-q")
        self.git(self.here, "checkout", "-q", "origin/main")
        code, info = self.check()
        self.assertEqual(code, 1)
        self.assertIn("Not on a branch or a release tag", info["refused"])

    # What the update runs as root (the package manager) is listed and needs a yes.

    def needs_a_program(self):
        """origin/main needs `zz-tool`, which the stand-in sudo "installs"; the machine is an Arch."""
        stubs = self.root / "stubs"
        (stubs / "sudo").write_text(f'#!/bin/sh\necho "sudo $*" >>"$DRIFT_TEST_LOG"\ncase "$*" in *pacman*)\n'
                                    f'  [ -e "{self.root}/no-net" ] && exit 1\n'
                                    f'  printf "#!/bin/sh\\n" >"{stubs}/zz-tool"; chmod +x "{stubs}/zz-tool";; esac\n')
        (stubs / "sudo").chmod(0o755)
        (self.root / "os-release").write_text("ID=arch\n")
        self.env["DRIFT_OS_RELEASE"] = str(self.root / "os-release")
        self.write(self.up, "deps.json", json.dumps({"deps": [{"id": "zz-tool", "what": "a tool", "without": "nothing", "arch": "zz-pkg",
                                                              "ubuntu": "zz-pkg", "check": {"command": "zz-tool"}}], "sources": {}}))
        self.commit("needs zz-tool")
        self.git(self.up, "push", "-q", "origin", "main")

    INSTALL = "sudo pacman -S --needed --noconfirm zz-pkg"

    def installed(self):
        return [c for c in self.calls() if "pacman" in c]

    def test_root_commands_are_listed_and_nothing_moves_without_a_yes(self):
        self.needs_a_program()
        before = self.head()
        self.assertEqual(self.check()[1]["root"], [self.INSTALL])
        self.assertIn(self.INSTALL, self.drift("--check")[1])
        for args in (["--json"], ["--json", "--allow=sudo pacman -S --needed --noconfirm other"], []):
            with self.subTest(args=args):
                code, out = self.drift(*args)
                self.assertEqual((code, self.head()), (1, before), out)
                self.assertIn(self.INSTALL, out)
                self.assertIn("Nothing changed", out)
        self.assertEqual(self.calls(), [])

    def test_the_commands_settings_showed_may_run(self):
        self.needs_a_program()
        code, out = self.drift("--json", "--allow=" + self.INSTALL)
        self.assertEqual((code, self.head()), (0, self.origin_main()), out)
        self.assertEqual(self.installed(), ["sudo -n pacman -S --needed --noconfirm zz-pkg"])

    def test_yes_is_for_scripts_and_still_lists(self):
        self.needs_a_program()
        code, out = self.drift("--yes")
        self.assertEqual((code, self.head()), (0, self.origin_main()), out)
        self.assertLess(out.index(self.INSTALL), out.index("Get the new version"))
        self.assertEqual(len(self.installed()), 1)

    def test_an_unfinished_update_lists_them_again(self):
        self.needs_a_program()
        (self.root / "no-net").touch()
        self.assertEqual(self.drift("--json", "--yes")[0], 1)
        info = self.check()[1]
        self.assertEqual((info["resume"], info["root"]), (True, [self.INSTALL]))
        (self.root / "no-net").unlink()
        self.assertEqual(self.drift("--json")[0], 1, "not without a yes")
        code, out = self.drift("--json", "--yes")
        self.assertEqual(code, 0, out)
        self.assertEqual(len(self.installed()), 2)

    def test_a_terminal_asks_once(self):
        self.needs_a_program()
        before = self.head()
        for answer, code, head in (("n\n", 1, before), ("y\n", 0, None)):
            main, tty = os.openpty()
            self.addCleanup(os.close, main)
            os.write(main, answer.encode())
            r = subprocess.run([sys.executable, str(BIN / "drift"), "update"], stdin=tty, capture_output=True, text=True,
                               env={**self.env, "DRIFT_REPO": str(self.here)}, timeout=60, start_new_session=True)
            os.close(tty)
            self.assertEqual((r.returncode, self.head()), (code, head or self.origin_main()), r.stdout + r.stderr)
            self.assertEqual(r.stdout.count("[Y/n]"), 1)
            self.assertLess(r.stdout.index(self.INSTALL), r.stdout.index("[Y/n]"))
        self.assertEqual(self.installed(), [self.INSTALL])

    # What a new public repository has: one commit, no tag, an origin anybody can read over https.

    def first_commit_only(self, url=None):
        """A repository of one commit without a tag, and `here` a fresh clone of it (of `url`)."""
        for name in ("origin.git", "here"):
            shutil.rmtree(self.root / name)
        shutil.rmtree(self.up / ".git")
        self.git(self.root, "init", "-q", "--bare", "origin.git")
        self.git(self.up, "init", "-q")
        self.git(self.up, "remote", "add", "origin", str(self.root / "origin.git"))
        self.commit("first")
        self.push()
        self.git(self.root, "clone", "-q", url or "origin.git", "here")

    def push(self):
        self.git(self.up, "push", "-q", "origin", "main", "--tags")
        self.git(self.root / "origin.git", "update-server-info")

    def tool(self, *args):
        r = subprocess.run([sys.executable, str(BIN / "drift"), *args], capture_output=True, text=True,
                           env={**self.env, "DRIFT_REPO": str(self.here)}, timeout=60)
        self.assertNotIn("Traceback", r.stderr)
        return r.returncode, r.stdout

    def show(self, *args):
        r = subprocess.run([sys.executable, str(BIN / "drift"), "show", *args], capture_output=True, text=True, timeout=60,
                           env={**self.env, "DRIFT_REPO": str(self.root / "work")})
        self.assertNotIn("Traceback", r.stderr)
        return r.returncode, r.stdout

    def test_show_puts_a_worktree_on_the_desktop_and_takes_it_back(self):
        work, one = self.root / "work", "surfaces/launcher/One.qml"
        self.git(self.here, "worktree", "add", "-q", "-b", "fix/one", str(work))
        tool = self.root / "home/.local/bin/drift"
        tool.parent.mkdir(parents=True)
        tool.symlink_to(self.here / "bin/drift")
        at = self.head()
        self.assertIn("shows no change", self.show("--back")[1])
        self.write(work, one, "import QtQuick\nItem {}\n")  # neither committed nor added
        code, out = self.show()
        self.assertEqual((code, (self.here / one).exists()), (0, True), out)
        self.write(work, one, "import QtQuick\nText {}\n")
        self.assertEqual(self.show()[0], 0)
        self.assertIn("Text", (self.here / one).read_text())
        self.assertIn("drift show --back", self.check()[1]["refused"])
        self.assertEqual(self.show("--back")[0], 0)
        self.assertEqual((self.head(), (self.here / one).exists(), self.git_says("symbolic-ref", "--short", "HEAD")), (at, False, "main"))
        # What could cost the desktop is not shown before its tests ran.
        self.write(work, "hypr/drift.lua", "x\n")
        code, out = self.show()
        self.assertEqual((code, self.head()), (1, at), out)
        (work / "hypr/drift.lua").unlink()
        # On main: the desktop's own branch moves there.
        self.show()
        self.commit("launcher: one", work)
        self.git(work, "push", "-q", "origin", "HEAD:main")
        code, out = self.show()
        self.assertEqual(code, 0, out)
        self.assertEqual((self.git_says("symbolic-ref", "--short", "HEAD"), self.head()), ("main", self.origin_main()))
        self.assertIn("shows no change", self.show("--back")[1])

    def git_says(self, *args):
        return subprocess.run(["git", *args], cwd=self.here, capture_output=True, text=True, env=self.env).stdout.strip()

    def test_before_the_first_release_a_checkout_follows_main(self):
        self.first_commit_only()
        code, info = self.check()
        self.assertEqual((code, info["behind"], info["refused"], info["noRelease"], info["releases"]), (0, 0, "", True, False))
        self.assertRegex(info["version"], r"^commit [0-9a-f]{7,} of ")
        code, out = self.drift("--check")
        self.assertEqual(code, 0)
        self.assertIn("(main, following origin/main, no release yet)", out)
        self.assertIn("up to date", out)
        self.assertEqual(self.drift()[0], 0)
        self.assertRegex(self.tool("version")[1], r"^Drift commit [0-9a-f]{7,} of ")
        code, out = self.tool("release", "--dry-run")
        self.assertEqual(code, 1)
        self.assertIn("No full test recorded here", out)

        self.write(self.up, "surfaces/launcher/One.qml", "import QtQuick\nItem {}\n")
        self.commit("launcher: one")
        self.push()
        self.assertEqual(self.drift()[0], 0)
        self.assertEqual(self.head(), self.origin_main())

        # The first release is behind this checkout: it stays, and follows the releases from then on.
        self.git(self.up, "tag", "v2026.12.28", "HEAD~1")
        self.push()
        at = self.head()
        self.assertEqual(self.drift()[0], 0)
        self.assertEqual(self.head(), at)
        info = self.check()[1]
        self.assertEqual((info["version"], info["since"], info["releases"], info["noRelease"], info["refused"]), ("2026.12.28", 1, True, False, ""))

    def test_the_first_release_can_be_the_first_commit(self):
        self.first_commit_only()
        state = self.root / "home/.local/state/drift"
        state.mkdir(parents=True, exist_ok=True)
        tree = subprocess.run(["git", "rev-parse", "HEAD^{tree}"], cwd=self.here, capture_output=True, text=True, env=self.env).stdout.strip()
        (state / "daily-test.json").write_text(json.dumps({"commit": self.head(), "tree": tree, "passed": True, "failed": [], "time": int(time.time())}))
        self.proven()
        code, out = self.tool("release", "--dry-run")
        self.assertEqual(code, 0, out)
        self.assertRegex(out, r"would tag  v\d{4}\.\d\d\.\d\d on [0-9a-f]{10}, 1 change\(s\)\n  - first")

    def serve(self, needs_login):
        """origin.git over http on this machine, read only; `needs_login` answers 401 as GitHub does
        for a repository that is not public."""
        root = self.root

        class Handler(http.server.SimpleHTTPRequestHandler):
            def __init__(self, *a, **kw):
                super().__init__(*a, directory=str(root), **kw)

            def do_GET(self):
                if needs_login:
                    self.send_response(401)
                    self.send_header("WWW-Authenticate", 'Basic realm="GitHub"')
                    self.end_headers()
                else:
                    super().do_GET()

            def log_message(self, *a):
                pass
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        return f"http://127.0.0.1:{server.server_port}/origin.git"

    def test_an_anonymous_checkout_updates_and_never_asks_for_a_login(self):
        askpass = self.root / "stubs/askpass"
        askpass.write_text('#!/bin/sh\necho "asked $*" >>"$DRIFT_TEST_LOG"\necho x\n')
        askpass.chmod(0o755)
        self.env.update(GIT_ASKPASS=str(askpass), SSH_ASKPASS=str(askpass), GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1", no_proxy="127.0.0.1")
        self.first_commit_only(self.serve(needs_login=False))
        self.upstream_change()
        self.push()
        self.assertEqual(self.check()[1]["behind"], 1)
        code, out = self.drift()
        self.assertEqual((code, self.head()), (0, self.origin_main()), out)
        self.git(self.here, "remote", "set-url", "origin", self.serve(needs_login=True))
        code, info = self.check()
        self.assertEqual(code, 1)
        self.assertIn("Could not reach origin", info["refused"])
        self.assertFalse([c for c in self.calls() if c.startswith("asked")])

    def test_unreachable_origin_is_refused(self):
        self.git(self.here, "remote", "set-url", "origin", str(self.root / "gone.git"))
        code, info = self.check()
        self.assertIn("Could not reach origin", info["refused"])
        _, out = self.drift("--check", "--json", "--no-fetch")
        self.assertEqual(json.loads(out)["refused"], "", "without fetching it compares with the last fetch")

    # Calendar releases: `drift release` tags only a tested commit, a branch follows the newest tag.

    def merged_pr(self, n, title, path):
        """A pull request merged into origin/main as GitHub merges it."""
        self.git(self.up, "checkout", "-q", "-b", f"issue/{n}")
        self.write(self.up, path, "import QtQuick\nItem {}\n")
        self.commit(f"inside #{n}")
        self.git(self.up, "checkout", "-q", "main")
        self.git(self.up, "merge", "-q", "--no-ff", f"issue/{n}", "-m", f"Merge pull request #{n} from x/issue/{n}", "-m", title)
        self.git(self.up, "push", "-q", "origin", "main")

    def release(self, *args):
        r = subprocess.run([sys.executable, str(BIN / "drift"), "release", *args], capture_output=True, text=True,
                           env={**self.env, "DRIFT_REPO": str(self.here)}, timeout=60)
        return r.returncode, r.stdout

    def proven(self, distros=("arch", "ubuntu")):
        """tests/install/run.py --full passed on the checkout's code."""
        for d in distros:
            release.note_proof(d, release.proof_files(self.here, "HEAD"), self.root / "home/.local/state/drift/install-proof.json")

    def tags_on_origin(self):
        return subprocess.run(["git", "tag", "-l"], cwd=self.root / "origin.git", capture_output=True, text=True, env=self.env).stdout.split()

    def test_release_names_and_their_order(self):
        self.assertEqual(release.name_for([], (2026, 12, 14)), "v2026.12.14")
        self.assertEqual(release.name_for(["v0.5.0", "v2026.12.14"], (2026, 12, 14)), "v2026.12.14.2")
        self.assertEqual(release.name_for(["v2026.12.14", "v2026.12.14.2"], (2026, 12, 14)), "v2026.12.14.3")
        self.assertEqual(release.name_for(["v2026.12.14.3"], (2027, 1, 5)), "v2027.01.05")
        self.assertEqual(release.name_for([], time.strptime("2026-12-14", "%Y-%m-%d")), "v2026.12.14")
        order = ["v0.5.0", "v2026.12.13", "v2026.12.14", "v2026.12.14.2", "v2026.12.14.10", "v2026.12.15"]
        self.assertEqual(sorted(reversed(order), key=update.tag_key), order)
        self.assertEqual(update.newest_tag(order), "v2026.12.15")
        self.assertEqual([t for t in ["v0.5.0", "v2026.12.14", "v2026.12.14.1", "v2026.12.14.2", "v26.1.1", "pre-x"]
                          if update.is_calendar(t)], ["v2026.12.14", "v2026.12.14.2"])
        self.assertEqual(update.version_name("v2026.12.14.3"), "2026.12.14.3")

    def test_an_untested_commit_is_not_released(self):
        self.merged_pr(7, "Launcher search", "surfaces/launcher/Search.qml")
        self.git(self.here, "pull", "-q")
        state = self.root / "home/.local/state/drift"
        state.mkdir(parents=True)
        code, out = self.release()
        self.assertEqual((code, self.tags_on_origin()), (1, ["v0.1.0"]), out)
        self.assertIn("No full test recorded here", out)
        head, tree = self.rev("HEAD"), self.rev("HEAD^{tree}")
        (state / "daily-test.json").write_text(json.dumps({"tree": tree, "passed": False, "commit": head, "time": 1, "failed": ["bar"]}))
        code, out = self.release()
        self.assertEqual((code, self.tags_on_origin()), (1, ["v0.1.0"]), out)
        self.assertIn("No release of a failed state", out)
        (state / "daily-test.json").write_text(json.dumps({"tree": "0" * 40, "passed": True, "commit": head, "time": 1}))
        code, out = self.release()
        self.assertEqual(code, 1, out)
        self.assertIn("names other code", out)
        (state / "daily-test.json").write_text(json.dumps({"tree": tree, "passed": True, "commit": head, "time": 1}))
        self.proven(["arch"])
        code, out = self.release()
        self.assertEqual((code, self.tags_on_origin()), (1, ["v0.1.0"]), out)
        self.assertIn("No full install proof of this code on ubuntu: run `tests/install/run.py --full` first", out)
        self.proven()
        code, out = self.release("--dry-run")
        self.assertEqual((code, self.tags_on_origin()), (0, ["v0.1.0"]), out)
        name = release.name_for([], time.localtime())
        code, out = self.release()
        self.assertEqual(code, 0, out)
        self.assertIn(f"tag  {name} on {head[:10]}, 1 change(s) since 0.1.0", out)
        self.assertIn("  - Launcher search (#7)", out)
        self.assertEqual(sorted(self.tags_on_origin()), sorted(["v0.1.0", name]))
        self.assertEqual(self.rev(f"{name}^{{commit}}"), head)
        code, out = self.release()
        self.assertEqual(code, 0, out)
        self.assertIn(f"already released as {name[1:]}", out)
        # What an install does not read (a surface) needs no new proof; deps.json does.
        proof = release.proof_files(self.here, "HEAD")
        # A second release that day gets .2; the tested commit must not be older than the newest release.
        self.merged_pr(8, "Bar clock", "surfaces/bar/Clock.qml")
        self.git(self.here, "pull", "-q")
        self.assertEqual(release.proof_files(self.here, "HEAD"), proof)
        (state / "daily-test.json").write_text(json.dumps({"tree": self.rev("HEAD^{tree}"), "passed": True, "commit": self.rev("HEAD"), "time": 1}))
        code, out = self.release()
        self.assertEqual(code, 0, out)
        self.assertIn(f"tag  {name}.2 on", out)
        self.assertIn("1 change(s) since", out)
        (state / "daily-test.json").write_text(json.dumps({"tree": tree, "passed": True, "commit": head, "time": 1}))
        self.git(self.here, "tag", "-d", name)
        self.git(self.root / "origin.git", "tag", "-d", name)
        code, out = self.release()
        self.assertEqual(code, 1, out)
        self.assertIn(f"older than the newest release {name}.2", out)

    def test_a_machine_on_an_older_release_sees_the_newer_one(self):
        code, info = self.check()
        self.assertEqual((info["releases"], info["version"], info["release"]), (False, "0.1.0", "v0.1.0"),
                         "no calendar release yet: it follows the branch as before")
        self.merged_pr(7, "Launcher search", "surfaces/launcher/Search.qml")
        self.git(self.up, "tag", "-a", "v2026.12.13", "-m", "x", "HEAD")
        self.merged_pr(8, "Bar clock", "surfaces/bar/Clock.qml")
        self.git(self.up, "tag", "-a", "v2026.12.14.3", "-m", "x", "HEAD")
        self.merged_pr(9, "Dock: not released yet", "surfaces/dock/Dock.qml")
        self.git(self.up, "push", "-q", "origin", "--tags")
        self.git(self.here, "fetch", "-q", "--tags")
        self.git(self.here, "merge", "-q", "--ff-only", "v2026.12.13")
        code, info = self.check()
        self.assertEqual((code, info["releases"], info["version"], info["since"], info["target"], info["targetVersion"]),
                         (0, True, "2026.12.13", 0, "v2026.12.14.3", "2026.12.14.3"), info)
        self.assertEqual((info["entries"], info["unreleased"]), (["Bar clock (#8)"], 1))
        _, out = self.drift("--check")
        self.assertIn("Drift 2026.12.13 (main, following the releases on origin/main)", out)
        self.assertIn("New: 2026.12.14.3, 1 change(s) since yours:\n  - Bar clock (#8)", out)
        code, out = self.drift()
        self.assertEqual((code, self.head()), (0, self.rev("v2026.12.14.3^{commit}")), out)
        self.assertEqual(self.check()[1]["branch"], "main", "still on the branch, only not at its tip")
        code, info = self.check()
        self.assertEqual((info["behind"], info["version"], info["unreleased"]), (0, "2026.12.14.3", 1), info)
        _, out = self.drift("--check")
        self.assertIn("ok    up to date; 1 newer change(s) on origin/main not released yet (`drift update --main` takes them)", out)
        self.assertIn("is the newest release", self.drift()[1])
        code, info = self.check_main()
        self.assertEqual((info["releases"], info["target"], info["entries"]), (False, "origin/main", ["Dock: not released yet (#9)"]), info)
        self.assertEqual(self.drift("--main")[0], 0)
        code, info = self.check()
        self.assertEqual((info["behind"], info["version"], info["since"]), (0, "2026.12.14.3", 1), info)
        self.assertIn("Drift 2026.12.14.3 (+1) (", self.drift("--check")[1])

    def check_main(self):
        code, out = self.drift("--check", "--json", "--main")
        return code, json.loads(out)

    def test_following_releases_on_a_machine_that_tests_main_goes_to_a_tested_tag(self):
        self.merged_pr(7, "Launcher search", "surfaces/launcher/Search.qml")
        self.git(self.up, "tag", "-a", "v2026.12.14", "-m", "x", "HEAD")
        self.merged_pr(8, "Bar clock", "surfaces/bar/Clock.qml")
        self.merged_pr(9, "Dock", "surfaces/dock/Dock.qml")
        self.git(self.up, "tag", "-a", "v2026.12.14.2", "-m", "x", "HEAD")
        self.git(self.up, "push", "-q", "origin", "--tags")
        self.git(self.here, "fetch", "-q", "--tags")
        state = self.machine_tests_main()
        # The change after it passed here, but is no release; v2026.12.14 passed too: that is as far as it goes.
        (state / "test-passed").write_text("".join(self.rev(f"{r}^{{tree}}") + " clean\n" for r in ("v2026.12.14", "v2026.12.14.2^")))
        code, info = self.check()
        self.assertEqual((info["untested"], info["tested"]), (True, self.rev("v2026.12.14^{commit}")), info)
        code, out = self.drift()
        self.assertEqual((code, self.head()), (0, self.rev("v2026.12.14^{commit}")), out)


class InstallHoldsHyprland(unittest.TestCase):
    """In `drift install`: only taking a file under ~/.config/hypr away (a stale link, or
    --replace moving the user's file aside) leaves a moment without it."""

    def test_swaps_hypr(self):
        from drift_lib import install
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            hypr = home / ".config/hypr"
            hypr.mkdir(parents=True)
            parts = [{"id": "style", "kind": "core"}]
            links = {".config/hypr/drift.lua": "hypr/drift.lua"}
            with mock.patch.object(install, "HOME", home), mock.patch.object(install, "HYPR", hypr), \
                    mock.patch.object(install, "home_path", lambda rel: home / rel), \
                    mock.patch.object(install, "install_map", lambda p: links), \
                    mock.patch.object(install, "linked", lambda h, r: False):
                self.assertFalse(install.swaps_hypr(parts, [], replace=True))  # a new link only
                (hypr / "drift.lua").write_text("mine")
                self.assertFalse(install.swaps_hypr(parts, [], replace=False))  # refused, nothing moves
                self.assertTrue(install.swaps_hypr(parts, [], replace=True))
                self.assertTrue(install.swaps_hypr(parts, [hypr / "drift/old.lua"], replace=False))
                self.assertFalse(install.swaps_hypr(parts, [home / ".config/quickshell/bar"], replace=False))


class Deps(unittest.TestCase):
    def test_a_timeout_ends_what_the_step_started(self):
        """On a timeout the deps step's whole process group ends (sudo/pkexec and apt went on
        before and held the dpkg lock)."""
        with tempfile.TemporaryDirectory() as tmp:
            pid = Path(tmp) / "pid"
            start = time.monotonic()
            code, text = update.run_in_group(["sh", "-c", f'sleep 300 & echo $! >{pid}; echo started; wait'], 1, capture=True)
            self.assertLess(time.monotonic() - start, 15)
            self.assertEqual(code, 99)
            self.assertIn("started", text)
            self.assertIn("stopped after 1 s, with everything it had started", text)
            child = int(pid.read_text())
            end = time.monotonic() + 5
            while time.monotonic() < end and Path(f"/proc/{child}").exists() and "Z" not in Path(f"/proc/{child}/stat").read_text().split()[2]:
                time.sleep(0.05)
            self.assertFalse(Path(f"/proc/{child}").exists() and "Z" not in Path(f"/proc/{child}/stat").read_text().split()[2],
                             "the background child of the step still runs")
        self.assertEqual(update.run_in_group(["sh", "-c", "echo hi; exit 3"], 10, capture=True), (3, "hi\n"))

    def test_the_lock_is_one_per_machine_and_reentrant(self):
        # testing.fresh() takes the lock through the drift_lib.update it imports: after a test that
        # drops drift_lib from sys.modules (test_lock, test_paths) that is a fresh copy, not this
        # file's `update`, so its LOCK is patched too; else a real `drift test --fresh` on the
        # machine answers instead of the stand-in holder below.
        from drift_lib import testing
        live = importlib.import_module("drift_lib.update")
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(update, "LOCK", Path(tmp) / "lock"), \
                mock.patch.object(live, "LOCK", Path(tmp) / "lock"):
            with update.update_lock("drift update"):
                with update.update_lock("drift test --fresh"):  # the same process: --test
                    pass
                r = subprocess.run([sys.executable, "-c", "import fcntl,sys; f=open(sys.argv[1]); fcntl.flock(f, fcntl.LOCK_EX|fcntl.LOCK_NB)",
                                    str(Path(tmp) / "lock")], capture_output=True)
                self.assertNotEqual(r.returncode, 0, "another process gets the lock")
            with update.update_lock("x"):
                pass
            # Held elsewhere: Busy, with who.
            held = subprocess.Popen([sys.executable, "-c", "import fcntl,os,sys,time; f=open(sys.argv[1],'a+'); fcntl.flock(f, fcntl.LOCK_EX); "
                                     "f.write(f'{os.getpid()} 0 drift test --daily run\\n'); f.flush(); print('held', flush=True); time.sleep(30)",
                                     str(Path(tmp) / "lock")], stdout=subprocess.PIPE, text=True)
            self.addCleanup(held.stdout.close)
            self.addCleanup(held.wait)
            self.addCleanup(held.kill)
            held.stdout.readline()
            with self.assertRaises(update.Busy) as b:
                with update.update_lock("drift update"):
                    pass
            self.assertIn(f"`drift test --daily run`, pid {held.pid}", update.busy_text(b.exception))
            # The full run tests a copy of its own: an update beside it is no matter.
            with mock.patch.object(testing, "fresh_locked") as run, mock.patch.object(testing, "DAILY", Path(tmp) / "daily-test.json"):
                testing.fresh()
            run.assert_called_once()

    def test_terminal_uses_sudo(self):
        self.assertEqual(deps.install_argv("sudo apt-get install -y x", tty=True), ["sudo", "apt-get", "install", "-y", "x"])

    def without_terminal(self, cmd, sudo_code, which="/usr/bin/x"):
        done = subprocess.CompletedProcess([], sudo_code)
        with mock.patch("shutil.which", return_value=which), mock.patch("subprocess.run", return_value=done):
            return deps.install_argv(cmd, tty=False)

    def test_without_terminal_passwordless_sudo(self):
        self.assertEqual(self.without_terminal("sudo pacman -S --needed x", 0), ["sudo", "-n", "pacman", "-S", "--needed", "x", "--noconfirm"])

    def test_without_terminal_the_password_dialog(self):
        self.assertEqual(self.without_terminal("sudo pacman -S --needed x", 1), ["pkexec", "pacman", "-S", "--needed", "x", "--noconfirm"])
        self.assertIsNone(self.without_terminal("sudo apt-get install -y x", 1, which=None))

    def test_a_package_that_was_not_listed_is_left(self):
        entries = [{"id": i, "arch": f"{i}-pkg", "check": {"command": f"no-such-{i}"}} for i in "ab"]
        gone = {"a", "b"}
        ran = []

        def run(argv, timeout, capture):
            ran.append(argv)
            gone.discard("a")
            return 0, ""
        with mock.patch.object(deps, "distro", return_value=("arch", "Arch")), mock.patch.object(deps, "wanted", return_value={"a", "b"}), \
                mock.patch.object(deps, "missing", side_effect=lambda ids: [e for e in entries if e["id"] in gone & ids]), \
                mock.patch.object(deps, "install_argv", side_effect=lambda cmd: cmd.split()), mock.patch.object(update, "run_in_group", run):
            state, text = update.run_deps(Path("/x"), True, ["a-pkg"])
        self.assertEqual(ran, [["sudo", "pacman", "-S", "--needed", "--noconfirm", "a-pkg"]])
        self.assertEqual((state, text), ("pending", "also missing: b (`drift deps --install`)"))

    def test_would_install_names_the_packages(self):
        data = {"deps": [{"id": "a", "check": {"command": "no-such-a"}, "arch": "pa", "ubuntu": "pu"},
                         {"id": "b", "check": {"command": "no-such-b"}, "arch": "b", "ubuntu": None, "source": "s"},
                         {"id": "c", "check": {"command": "no-such-c"}, "arch": "pc", "ubuntu": "pcu"},
                         {"id": "d", "check": {"command": "sh"}, "arch": "pd", "ubuntu": "pdu"}]}
        parts = {"x": {"needs": ["a", "b"]}, "y": {"needs": ["c"], "needsWhen": {"on": True}, "store": None}}
        with mock.patch("drift_lib.registry.off_ids", return_value=[]):
            self.assertEqual(deps.would_install(data, parts, {}, "ubuntu"), (["pu"], ["b"]),
                             "c waits for its setting, d is installed")
            self.assertEqual(deps.would_install(data, parts, {}, "arch"), (["pa", "b"], []), "arch: b has a package")
        with mock.patch("drift_lib.registry.off_ids", return_value=["x"]):
            self.assertEqual(deps.would_install(data, parts, {}, "ubuntu"), ([], []), "a part switched off needs nothing")

    def test_json(self):
        data = {"deps": [{"id": "a", "what": "A", "without": "-", "arch": "a", "ubuntu": "a-pkg", "check": {}},
                         {"id": "b", "what": "B", "without": "-", "arch": "b", "ubuntu": None, "source": "s", "check": {}}],
                "sources": {"s": {"title": "Build b", "steps": ["make"]}}}
        j = deps.as_json(data, "ubuntu", "Ubuntu", data["deps"][1:])
        self.assertEqual([(d["id"], d["installed"], d["byHand"]) for d in j["deps"]], [("a", True, False), ("b", False, True)])
        self.assertIsNone(j["command"])
        self.assertIn("    $ make", j["recipes"])


class Doctor(unittest.TestCase):
    def test_result_is_kept(self):
        with tempfile.TemporaryDirectory() as d, mock.patch.object(common, "items", []), \
                mock.patch.object(common, "fails", 0), mock.patch.object(common, "warns", 0), \
                mock.patch.object(common, "json_out", True):
            common.report("ok", "fine")
            common.report("WARN", "look")
            with redirect_stdout(io.StringIO()) as out:
                common.report("FAIL", "broken")
            self.assertEqual(out.getvalue(), "", "--json prints nothing per line")
            r = doctor.save_result(Path(d) / "doctor.json")
            saved = json.loads((Path(d) / "doctor.json").read_text())
        self.assertEqual((r["fails"], r["warns"]), (1, 1))
        self.assertEqual(saved["problems"], [{"level": "WARN", "text": "look"}, {"level": "FAIL", "text": "broken"}])


if __name__ == "__main__":
    unittest.main()
