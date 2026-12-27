"""drift-record: start, stop and the notification, against stand-ins for wf-recorder, slurp,
hyprctl, notify-send and xdg-open in a temp folder. Nothing is recorded."""
import os
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

TOOL = Path(__file__).parents[2] / "bin/drift-record"

# Writes its arguments, makes the file once it has a frame, ends on SIGINT like the real one.
# The trap comes before wf.args: the tests stop as soon as wf.args is there.
WF_RECORDER = """#!/bin/bash
for ((i = 1; i <= $#; i++)); do [[ ${!i} == -f ]] && { j=$((i + 1)); out=${!j}; }; done
trap 'echo frames >"$out"; exit 0' INT
printf '%s\\n' "$*" >"$STUBS/wf.args"
[[ -n ${WF_FAIL:-} ]] && { echo "failed to connect" >&2; exit 1; }
while :; do sleep 0.05; done
"""
SLURP = """#!/bin/sh
[ -n "${SLURP_CANCEL:-}" ] && exit 1
# A selection nobody finishes: it ends only when killed.
[ -n "${SLURP_WAIT:-}" ] && exec sleep 60
echo "10,20 300x200"
"""
HYPRCTL = """#!/bin/sh
case "$*" in
*monitors*) echo '[{"name":"DP-4","focused":false},{"name":"eDP-1","focused":true}]' ;;
*activewindow*) echo '{"at":[100,50],"size":[800,600]}' ;;
esac
"""
NOTIFY = """#!/bin/sh
printf '%s\\n' "$*" >>"$STUBS/notify.log"
for a; do case "$a" in -A) echo "${NOTIFY_PICK:-}" ;; esac; done
"""
PACTL = """#!/bin/sh
[ "$1" = get-default-sink ] && echo alsa_output.test.stereo
"""
XDG_OPEN = """#!/bin/sh
printf '%s\\n' "$*" >"$STUBS/open.log"
"""


# The longest any step may take (a pass is much quicker).
WAIT = 30

class Record(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-record-")
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.stubs = root / "stubs"
        self.stubs.mkdir()
        for name, body in (("wf-recorder", WF_RECORDER), ("slurp", SLURP), ("hyprctl", HYPRCTL), ("notify-send", NOTIFY), ("xdg-open", XDG_OPEN), ("pactl", PACTL)):
            (self.stubs / name).write_text(body)
            (self.stubs / name).chmod(0o755)
        (root / "run").mkdir()
        self.videos = root / "Videos"
        self.env = {**os.environ, "PATH": f"{self.stubs}:{os.environ['PATH']}", "STUBS": str(self.stubs),
                    "XDG_RUNTIME_DIR": str(root / "run"), "XDG_VIDEOS_DIR": str(self.videos), "HOME": str(root), "DRIFT_RECORD_SETTINGS": str(root / "settings.json")}
        self.settings = root / "settings.json"
        self.pidfile = root / "run/drift/record/pid"

    def start(self, mode, **env):
        p = subprocess.Popen([str(TOOL), mode], env={**self.env, **env}, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(lambda: p.poll() is None and p.kill())
        return p

    def run_tool(self, mode, **env):
        return subprocess.run([str(TOOL), mode], env={**self.env, **env}, capture_output=True, timeout=WAIT).returncode

    # 30 s by the clock: on a busy machine (several test runs at once) starting the stand-ins takes
    # seconds, and a count of rounds runs far longer than it says. A pass returns at once.
    def wait_for(self, cond, what):
        end = time.monotonic() + WAIT
        while time.monotonic() < end:
            if cond():
                return
            time.sleep(0.05)
        if not cond():
            self.fail(what)

    def record(self, mode, **env):
        p = self.start(mode, **env)
        self.wait_for(lambda: self.pidfile.exists() and (self.stubs / "wf.args").exists(), "wf-recorder never started")
        return p

    def test_region_start_and_stop_with_the_same_key(self):
        p = self.record("area", NOTIFY_PICK="open")
        self.assertIn("-g 10,20 300x200", (self.stubs / "wf.args").read_text())
        self.assertEqual(self.run_tool("area"), 0)
        self.assertEqual(p.wait(timeout=WAIT), 0)
        files = list((self.videos / "Recordings").glob("Recording_*.mp4"))
        self.assertEqual(len(files), 1)
        self.assertFalse(self.pidfile.exists())
        note = (self.stubs / "notify.log").read_text()
        self.assertIn("Recording saved", note)
        self.assertIn(files[0].name, note)
        self.assertIn("open=Open folder", note)
        self.assertEqual((self.stubs / "open.log").read_text().strip(), str(self.videos / "Recordings"))

    def test_the_folder_comes_from_user_dirs(self):
        # XDG_VIDEOS_DIR is normally not in the environment; user-dirs.dirs names the folder.
        home = Path(self.env["HOME"])
        (home / "cfg").mkdir()
        (home / "cfg/user-dirs.dirs").write_text('XDG_VIDEOS_DIR="$HOME/Filme"\n')
        env = {k: v for k, v in self.env.items() if k != "XDG_VIDEOS_DIR"}
        self.env = {**env, "XDG_CONFIG_HOME": str(home / "cfg")}
        p = self.record("area")
        self.assertEqual(self.run_tool("area"), 0)
        self.assertEqual(p.wait(timeout=WAIT), 0)
        self.assertEqual(len(list((home / "Filme/Recordings").glob("Recording_*.mp4"))), 1)
        self.assertFalse((home / "Videos").exists())

    def test_stop_from_the_bar_is_a_sigint(self):
        p = self.record("output")
        self.assertIn("-o eDP-1", (self.stubs / "wf.args").read_text())
        os.kill(int(self.pidfile.read_text()), 2)
        self.assertEqual(p.wait(timeout=WAIT), 0)
        self.assertIn("Recording saved", (self.stubs / "notify.log").read_text())
        self.assertFalse((self.stubs / "open.log").exists())

    def test_window_and_stop_mode(self):
        p = self.record("window")
        self.assertIn("-g 100,50 800x600", (self.stubs / "wf.args").read_text())
        self.assertEqual(self.run_tool("stop"), 0)
        self.assertEqual(p.wait(timeout=WAIT), 0)

    def test_stop_without_a_recording_does_nothing(self):
        self.assertEqual(self.run_tool("stop"), 0)
        self.assertFalse((self.stubs / "wf.args").exists())
        self.assertFalse((self.stubs / "notify.log").exists())

    def test_escape_in_the_selection_records_nothing(self):
        self.assertEqual(self.run_tool("area", SLURP_CANCEL="1"), 0)
        self.assertFalse((self.stubs / "wf.args").exists())
        self.assertFalse((self.stubs / "notify.log").exists())

    def test_the_key_again_ends_the_selection(self):
        # A second press while the region is being chosen ends the selection, records nothing.
        p = self.start("area", SLURP_WAIT="1")
        selecting = self.pidfile.parent / "selecting"
        self.wait_for(selecting.exists, "the selection never started")
        self.assertEqual(self.run_tool("area"), 0)
        self.assertEqual(p.wait(timeout=WAIT), 0)
        self.assertFalse((self.stubs / "wf.args").exists())
        self.assertFalse(selecting.exists())

    def test_stop_ends_the_selection_too(self):
        p = self.start("area", SLURP_WAIT="1")
        self.wait_for((self.pidfile.parent / "selecting").exists, "the selection never started")
        self.assertEqual(self.run_tool("stop"), 0)
        self.assertEqual(p.wait(timeout=WAIT), 0)
        self.assertFalse((self.stubs / "wf.args").exists())

    def test_a_selection_without_a_choice_ends_by_itself(self):
        p = self.start("area", SLURP_WAIT="1", DRIFT_RECORD_LIMIT="0.3")
        self.assertEqual(p.wait(timeout=WAIT), 0)
        self.assertFalse((self.stubs / "wf.args").exists())

    def test_a_failed_recording_says_so_and_leaves_no_file(self):
        self.assertEqual(self.run_tool("area", WF_FAIL="1"), 1)
        self.assertIn("Recording failed", (self.stubs / "notify.log").read_text())
        self.assertEqual(list((self.videos / "Recordings").glob("*")), [])

    def test_stale_pidfile_starts_a_new_recording(self):
        self.pidfile.parent.mkdir(parents=True)
        self.pidfile.write_text("999999\n")
        p = self.record("area")
        self.assertNotEqual(self.pidfile.read_text().strip(), "999999")
        self.run_tool("stop")
        p.wait(timeout=WAIT)

    def test_no_sound_by_default(self):
        p = self.record("area")
        self.assertNotIn("--audio", (self.stubs / "wf.args").read_text())
        self.run_tool("stop")
        p.wait(timeout=WAIT)

    def test_record_sound_adds_the_default_outputs_monitor(self):
        self.settings.write_text('{"driftScreenshots": {"recordSound": true}}')
        p = self.record("area")
        self.assertIn("--audio=alsa_output.test.stereo.monitor", (self.stubs / "wf.args").read_text())
        self.run_tool("stop")
        p.wait(timeout=WAIT)

    def test_record_sound_off_records_without(self):
        self.settings.write_text('{"driftScreenshots": {"recordSound": false}}')
        p = self.record("area")
        self.assertNotIn("--audio", (self.stubs / "wf.args").read_text())
        self.run_tool("stop")
        p.wait(timeout=WAIT)

    def test_unknown_mode(self):
        self.assertEqual(self.run_tool("bogus"), 2)


if __name__ == "__main__":
    unittest.main()
