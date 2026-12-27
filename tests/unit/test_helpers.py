"""What `drift` and the bin/drift-* helpers share (bin/drift_lib/helpers.py): every helper
answers -h/--help with its usage and 0 and an unknown word with 2, and nothing runs either way; one
atomic write (a name of its own, never half a file, two writers at once both whole); `drift apply`
one at a time.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
sys.dont_write_bytecode = True
from drift_lib import helpers  # noqa: E402
from drift_lib.apply import apply_lock  # noqa: E402

# The shared ones of bin/ and those that moved from there into their part: {name: path}.
# Other programs of the parts answer as their callers need (drift-clip-store is a filter on stdin).
MOVED = ["autostart/drift-autostart", "defaultApps/drift-default-apps", "nightLight/drift-night-light",
         "updates/drift-sysupdates", "bluetooth/drift-bt-agent", "wifi/drift-nm-agent"]
WHERE = {p.name: p for p in [*(REPO / "bin").glob("drift-*"), *(REPO / "parts" / m for m in MOVED)] if p.is_file()}
HELPERS = sorted(WHERE)
# Every program a helper could start: each one only notes that it ran.
STUBS = ("awww", "awww-daemon", "hyprctl", "systemctl", "systemd-cat", "notify-send", "wlsunset", "inotifywait",
         "nwg-displays", "hyprlock", "wf-recorder", "grim", "slurp", "hyprpicker", "satty", "wl-copy", "jq", "flock")


class Usage(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        home = Path(self.tmp.name)
        stubs = home / "stubs"
        stubs.mkdir()
        self.log = home / "ran.log"
        for name in STUBS:
            (stubs / name).write_text(f'#!/bin/sh\necho "{name} $*" >> "{self.log}"\n')
            (stubs / name).chmod(0o755)
        self.env = {"HOME": str(home), "PATH": f"{stubs}:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(home / "run"),
                    "LANG": "C.UTF-8", "DRIFT_DISPLAYS_STATE": str(home / "displays")}

    def run_helper(self, name, *args):
        return subprocess.run([str(WHERE[name]), *args], env=self.env, capture_output=True, text=True, timeout=30)

    def test_the_helpers_are_all_here(self):
        self.assertIn("drift-wallpaper", HELPERS)
        self.assertGreaterEqual(len(HELPERS), 12)

    def test_help_prints_the_usage_and_runs_nothing(self):
        for name in HELPERS:
            for flag in ("-h", "--help"):
                r = self.run_helper(name, flag)
                self.assertEqual(r.returncode, 0, (name, flag, r.stderr))
                self.assertIn(name, r.stdout, (name, flag))
                self.assertEqual(r.stderr, "", (name, flag))
        self.assertFalse(self.log.exists() and self.log.read_text(), self.log.read_text() if self.log.exists() else "")

    def test_an_unknown_word_is_a_usage_error_and_runs_nothing(self):
        for name in HELPERS:
            r = self.run_helper(name, "--frobnicate")
            self.assertEqual(r.returncode, 2, (name, r.stdout, r.stderr))
            self.assertIn(name, r.stderr, name)
        for name, argv in (("drift-wallpaper", ["next", "x"]), ("drift-session", ["start"]), ("drift-session", ["stop", "x"]),
                           ("drift-night-light", ["--print", "x"]), ("drift-sysupdates", ["--show", "x"])):
            self.assertEqual(self.run_helper(name, *argv).returncode, 2, (name, argv))
        self.assertFalse(self.log.exists() and self.log.read_text(), self.log.read_text() if self.log.exists() else "")

    def test_wallpaper_help_writes_nothing(self):
        self.run_helper("drift-wallpaper", "--help")
        self.assertFalse((Path(self.tmp.name) / ".local").exists())


class Usages(unittest.TestCase):
    def test_answers(self):
        import io
        from contextlib import redirect_stderr, redirect_stdout
        for argv, code in ((["-h"], 0), (["--help"], 0), (["--x"], 2), (["x"], 2), ([], 2)):
            out, err = io.StringIO(), io.StringIO()
            with redirect_stdout(out), redirect_stderr(err):
                self.assertEqual(helpers.usage("usage: t", argv), code, argv)
            self.assertIn("usage: t", (out if code == 0 else err).getvalue())
        with self.assertRaises(SystemExit) as e, redirect_stderr(io.StringIO()):
            helpers.check_args(["y"], "usage: t", ([], ["x"]))
        self.assertEqual(e.exception.code, 2)
        self.assertEqual(helpers.check_args(["x"], "usage: t", ([], ["x"])), ["x"])


class AtomicWrite(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.dir = Path(self.tmp.name)

    def test_keeps_the_mode_and_leaves_no_temp_file(self):
        f = self.dir / "a/b.txt"
        helpers.write_atomic(f, "one")
        f.chmod(0o600)
        helpers.write_atomic(f, "two")
        self.assertEqual(f.read_text(), "two")
        self.assertEqual(f.stat().st_mode & 0o777, 0o600)
        self.assertEqual(sorted(p.name for p in f.parent.iterdir()), ["b.txt"])

    def test_replaces_a_link_and_writes_through_its_target_when_asked(self):
        target, link = self.dir / "t", self.dir / "l"
        target.write_text("old")
        link.symlink_to(target)
        helpers.write_atomic(link.resolve(), "through")
        self.assertTrue(link.is_symlink())
        self.assertEqual(target.read_text(), "through")
        helpers.write_atomic(link, "own")
        self.assertFalse(link.is_symlink())
        self.assertEqual(target.read_text(), "through")

    def test_two_writers_at_once_leave_a_whole_file(self):
        f = self.dir / "s.json"
        texts = ["a" * 300000 + "\n", "b" * 300000 + "\n"]
        code = ("import sys; sys.path.insert(0, sys.argv[1]); from drift_lib.helpers import write_atomic\n"
                "for _ in range(40): write_atomic(sys.argv[2], sys.argv[3] * 300000 + '\\n')")
        procs = [subprocess.Popen([sys.executable, "-c", code, str(REPO / "bin"), str(f), c]) for c in "ab"]
        seen = set()
        while any(p.poll() is None for p in procs):
            try:
                seen.add(f.read_text())
            except FileNotFoundError:
                pass
        self.assertEqual([p.returncode for p in procs], [0, 0])
        self.assertTrue(seen <= set(texts), "a reader saw half a file")
        self.assertIn(f.read_text(), texts)
        self.assertEqual([p.name for p in self.dir.iterdir()], ["s.json"])


class Apply(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)

    def test_one_apply_at_a_time(self):
        lock = self.home / "apply.lock"
        code = ("import sys, time; sys.path.insert(0, sys.argv[1]); from drift_lib.apply import apply_lock\n"
                "with apply_lock(sys.argv[2]):\n    print('held', flush=True); time.sleep(1.5)")
        p = subprocess.Popen([sys.executable, "-c", code, str(REPO / "bin"), str(lock)], stdout=subprocess.PIPE, text=True)
        self.addCleanup(p.stdout.close)
        self.addCleanup(p.wait)
        self.assertEqual(p.stdout.readline().strip(), "held")
        start = time.monotonic()
        with apply_lock(lock):
            waited = time.monotonic() - start
            with apply_lock(lock):
                pass   # the same process again: no wait
        self.assertGreater(waited, 0.5)

    def test_two_applies_at_once_both_end_with_whole_files(self):
        env = {"HOME": str(self.home), "DRIFT_HOME": str(self.home), "PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"}
        drift = [sys.executable, str(REPO / "bin/drift"), "apply", "-q"]
        for _ in range(3):
            procs = [subprocess.Popen(drift, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) for _ in range(2)]
            outs = [p.communicate(timeout=120)[0] for p in procs]
            self.assertEqual([p.returncode for p in procs], [0, 0], outs)
        config = self.home / ".config/drift"
        written = {p.name: p.read_text() for p in config.iterdir() if p.is_file()}
        self.assertIn("hypr-settings.lua", written)
        self.assertFalse([n for n in written if n.endswith(".tmp")], written.keys())
        r = subprocess.run([*drift[:-1]], env=env, capture_output=True, text=True, timeout=120)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertNotIn("wrote ", r.stdout, "the files the two wrote are already the whole ones")
        self.assertEqual({p.name: p.read_text() for p in config.iterdir() if p.is_file()}, written)


class Shared(unittest.TestCase):
    def test_include_detection(self):
        with tempfile.TemporaryDirectory() as d:
            hypr = Path(d)
            (hypr / "hyprland.lua").write_text('require("custom")\n-- require("drift")\n')
            self.assertFalse(helpers.loads_drift(hypr))
            (hypr / "custom.lua").write_text('pcall(require, "drift")\n')
            self.assertTrue(helpers.loads_drift(hypr))
            self.assertEqual(helpers.required(hypr), {"custom", "drift"})

    def test_sockets_and_programs(self):
        req, ev = helpers.hypr_sockets({"XDG_RUNTIME_DIR": "/r", "HYPRLAND_INSTANCE_SIGNATURE": "sig"})
        self.assertEqual((str(req), str(ev)), ("/r/hypr/sig/.socket.sock", "/r/hypr/sig/.socket2.sock"))
        cmds = [["/usr/bin/python3", "/usr/bin/blueman-applet"], ["bt-agent", "-c", "x"], ["qs", "-c", "bar"], []]
        self.assertEqual(helpers.running(cmds, helpers.PAIRING_AGENTS), ["blueman-applet", "bt-agent"])
        self.assertTrue(any(c and Path(c[0]).name.startswith("python") for c in helpers.own_commands()), "this test runs")


if __name__ == "__main__":
    unittest.main()
