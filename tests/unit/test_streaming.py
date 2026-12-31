"""drift-streaming (parts/streaming) against a stand-in Sunshine: a stub `systemctl` whose
"unit" is a sleeping process that writes a fake Sunshine log, clients that connect, leave and time
out by lines in that log, a stub `drift-displays` and `busctl`, and a fake backlight in a temp
folder. Nothing real is started, stopped or dimmed."""
import json
import os
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

TOOL = Path(__file__).parents[2] / "parts/streaming/drift-streaming"
UNIT = "app-dev.lizardbyte.app.Sunshine.service"

# The unit: $STUBS/unit holds "<ActiveState> <MainPID>"; a start rotates the log as Sunshine does.
# Every stub writes a file whole (a temp file, then mv), as sysfs does: a reader that comes between
# the shell's truncate and its write read "" under load.
SYSTEMCTL = """#!/bin/sh
echo "$*" >>"$STUBS/systemctl.log"
unit=""; verb=""; for a; do unit="$a"; case "$a" in show|start|stop) verb="$a" ;; esac; done
[ -e "$STUBS/installed" ] && [ "$unit" = "%s" ] || { [ "$verb" = show ] && echo LoadState=not-found; exit 0; }
case "$verb" in
show)
    read state pid <"$STUBS/unit" 2>/dev/null || { state=inactive; pid=0; }
    printf 'LoadState=loaded\\nActiveState=%%s\\nMainPID=%%s\\n' "$state" "$pid" ;;
start)
    [ -f "$SUNSHINE_LOG" ] && mv "$SUNSHINE_LOG" "$SUNSHINE_LOG.1"
    echo "[2026-12-14 10:00:00.000]: Info: Sunshine version: test" >"$SUNSHINE_LOG"
    sleep 1000 >/dev/null 2>&1 &
    echo "active $!" >"$STUBS/unit.new" && mv "$STUBS/unit.new" "$STUBS/unit" ;;
stop)
    read state pid <"$STUBS/unit" 2>/dev/null && [ "$pid" -gt 0 ] && kill "$pid"
    echo "inactive 0" >"$STUBS/unit.new" && mv "$STUBS/unit.new" "$STUBS/unit" ;;
esac
""" % UNIT

BUSCTL = """#!/bin/sh
echo "$*" >>"$STUBS/busctl.log"
case "$*" in
*get-property*) echo '{"type":"(so)","data":["2","/org/freedesktop/login1/session/_32"]}' ;;
*SetBrightness*) echo "$9" >"$SYSFS/$8/brightness.new" && mv "$SYSFS/$8/brightness.new" "$SYSFS/$8/brightness" ;;
esac
"""

DISPLAYS = """#!/bin/sh
echo "$*" >>"$STUBS/displays.log"
"""


INHIBIT = """#!/bin/sh
echo "on $*" >>"$STUBS/inhibit.log"
cat
echo off >>"$STUBS/inhibit.log"
"""


# How long a wait may take before it fails: each step starts the stubs (systemctl, busctl,
# drift-displays) as processes, which takes seconds on a loaded machine (several test runs at once,
# 10 s were not enough at load 13). A pass returns as soon as its condition holds.
PATIENCE = 30


class Streaming(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-streaming-")
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        self.stubs, self.sysfs = root / "stubs", root / "backlight"
        self.config, self.run_dir, self.state = root / "config", root / "run", root / "state"
        for d in (self.stubs, self.config / "sunshine", self.config / "drift", self.run_dir):
            d.mkdir(parents=True)
        for name, text in (("systemctl", SYSTEMCTL), ("busctl", BUSCTL), ("drift-displays", DISPLAYS), ("systemd-inhibit", INHIBIT)):
            (self.stubs / name).write_text(text)
            (self.stubs / name).chmod(0o755)
        (self.stubs / "installed").touch()
        for dev, kind, value in (("acpi_video0", "firmware", 7), ("intel_backlight", "raw", 48000)):
            (self.sysfs / dev).mkdir(parents=True)
            (self.sysfs / dev / "type").write_text(kind + "\n")
            (self.sysfs / dev / "brightness").write_text(f"{value}\n")
        self.log = self.config / "sunshine/sunshine.log"
        self.settings({"enabled": True, "profile": "Stream"})
        self.env = {**os.environ, "STUBS": str(self.stubs), "SYSFS": str(self.sysfs), "SUNSHINE_LOG": str(self.log),
                    "XDG_CONFIG_HOME": str(self.config), "XDG_RUNTIME_DIR": str(self.run_dir), "XDG_STATE_HOME": str(self.state),
                    "DRIFT_DISPLAYS": str(self.stubs / "drift-displays"), "DRIFT_STREAMING_SYSFS": str(self.sysfs),
                    "DRIFT_STREAMING_TICK": "0.05", "PATH": f"{self.stubs}:{os.environ['PATH']}"}
        self.addCleanup(self.ctl, "stop")
        self.service = None

    def settings(self, own):
        (self.config / "drift/settings.json.new").write_text(json.dumps({"driftStreaming": own}))
        (self.config / "drift/settings.json.new").replace(self.config / "drift/settings.json")

    def ctl(self, what):
        subprocess.run([str(self.stubs / "systemctl"), "--user", what, UNIT], env=self.env, check=False)

    def tool(self, *args):
        return subprocess.run([str(TOOL), *args], env=self.env, capture_output=True, text=True, timeout=PATIENCE)

    def start(self):
        self.service = subprocess.Popen([str(TOOL)], env=self.env, stderr=subprocess.PIPE, text=True)
        self.addCleanup(lambda p=self.service: (p.kill(), p.wait(), p.stderr.close()))
        self.wait_for(lambda: self.status() is not None, "the status file")

    def stop(self, sig=signal.SIGTERM):
        self.service.send_signal(sig)
        self.service.wait(PATIENCE)

    def say(self, *lines):
        with open(self.log, "a") as f:
            for line in lines:
                f.write(f"[2026-12-14 10:00:01.000]: Info: {line}\n")

    def status(self):
        try:
            return json.loads((self.run_dir / "drift/streaming/status.json").read_text())
        except (OSError, ValueError):
            return None

    def wait_for(self, check, what):
        end = time.monotonic() + PATIENCE
        while time.monotonic() < end:
            if check():
                return
            time.sleep(0.02)
        self.fail(f"no {what} within {PATIENCE} s; service said: {self.service.stderr.read() if self.service and self.service.poll() is not None else ''}")

    def clients(self, n):
        self.wait_for(lambda: (self.status() or {}).get("clients") == n, f"status with {n} clients")

    def brightness(self, dev="acpi_video0"):
        return int((self.sysfs / dev / "brightness").read_text())

    def displays(self):
        f = self.stubs / "displays.log"
        return f.read_text().splitlines() if f.exists() else []

    def test_a_client_comes_and_goes(self):
        self.ctl("start")
        self.start()
        self.assertEqual(self.status(), {"sunshine": "running", "clients": 0})
        self.say("New streaming session started [active sessions: 1]", "CLIENT CONNECTED")
        self.clients(1)
        self.wait_for(lambda: self.brightness() == 0, "dark screen")
        self.assertEqual(self.displays(), ["use Stream"])
        self.assertEqual(self.brightness("intel_backlight"), 48000, "the firmware device is the laptop's")
        self.assertEqual(json.loads((self.state / "drift/streaming/restore.json").read_text())["backlight"],
                         {"device": "acpi_video0", "value": 7})
        # A second client changes nothing; the screen comes back when the last one leaves.
        self.say("CLIENT CONNECTED")
        self.clients(2)
        self.say("CLIENT DISCONNECTED")
        self.clients(1)
        self.assertEqual((self.brightness(), self.displays()), (0, ["use Stream"]))
        self.say("Setting default sink to: [speaker]", "CLIENT DISCONNECTED")
        self.clients(0)
        self.wait_for(lambda: self.brightness() == 7, "the backlight back")
        self.assertEqual(self.displays(), ["use Stream", "unuse"])
        self.assertFalse((self.state / "drift/streaming/restore.json").exists())

    def test_a_timeout_and_a_stop_while_connected(self):
        # A client that timed out: Sunshine logs the disconnect but runs no undo; Drift still restores.
        self.ctl("start")
        self.start()
        self.say("CLIENT CONNECTED")
        self.wait_for(lambda: self.brightness() == 0, "dark screen")
        self.say("CLIENT DISCONNECTED")
        self.wait_for(lambda: self.brightness() == 7, "the backlight back after a timeout")
        # Since 2026.1214 only "Ping Timeout" is logged; older versions add the disconnect, counted once.
        self.say("CLIENT CONNECTED")
        self.wait_for(lambda: self.brightness() == 0, "dark screen")
        self.say("192.168.0.4: Ping Timeout")
        self.wait_for(lambda: self.brightness() == 7, "the backlight back after a ping timeout")
        self.say("CLIENT CONNECTED", "CLIENT CONNECTED", "192.168.0.4: Ping Timeout", "CLIENT DISCONNECTED")
        self.clients(1)
        self.say("CLIENT DISCONNECTED")
        self.clients(0)
        # Sunshine stopped with a client on it: no disconnect line at all.
        self.say("CLIENT CONNECTED")
        self.wait_for(lambda: self.brightness() == 0, "dark screen")
        self.ctl("stop")
        self.wait_for(lambda: self.status() == {"sunshine": "stopped", "clients": 0}, "stopped")
        self.assertEqual(self.brightness(), 7)
        self.assertEqual(self.displays(), ["use Stream", "unuse"] * 4)
        # Started again: a new log, counted from its start.
        self.ctl("start")
        self.wait_for(lambda: (self.status() or {}).get("sunshine") == "running", "running again")
        self.say("CLIENT CONNECTED")
        self.clients(1)

    def test_idle_is_held_off_while_sunshine_runs(self):
        said = self.stubs / "inhibit.log"
        lines = lambda: [line.split()[0] for line in said.read_text().splitlines()] if said.exists() else []
        self.start()
        self.assertEqual(lines(), [], "nothing held while Sunshine is off")
        self.ctl("start")
        self.tool("start")
        self.wait_for(lambda: lines() == ["on"], "idle held off")
        self.assertIn("--what=idle", said.read_text())
        self.ctl("stop")
        self.wait_for(lambda: lines() == ["on", "off"], "idle back")
        self.ctl("start")
        self.tool("start")
        self.wait_for(lambda: lines() == ["on", "off", "on"], "held off again")
        self.stop(signal.SIGKILL)
        self.wait_for(lambda: lines()[-1] == "off", "idle back after a crash")

    def test_the_service_stopping_or_crashing_gives_the_screen_back(self):
        self.ctl("start")
        self.start()
        self.say("CLIENT CONNECTED")
        self.wait_for(lambda: self.brightness() == 0, "dark screen")
        self.stop()
        self.assertEqual(self.brightness(), 7)
        self.assertIsNone(self.status(), "no status while it does not run")
        # Started while the client is still there: dark again, once.
        self.start()
        self.clients(1)
        self.wait_for(lambda: self.brightness() == 0, "dark screen")
        self.assertEqual(self.displays(), ["use Stream", "unuse", "use Stream"])
        # A crash keeps what to undo; the next start, with the client gone, undoes it.
        self.stop(signal.SIGKILL)
        self.assertEqual(self.brightness(), 0)
        self.say("CLIENT DISCONNECTED")
        self.start()
        self.wait_for(lambda: self.brightness() == 7, "the backlight back after a crash")
        self.assertEqual(self.displays()[-1], "unuse")

    def test_settings_and_a_backlight_the_user_changed(self):
        self.settings({"enabled": True, "profile": "", "darkScreen": False})
        self.ctl("start")
        self.start()
        self.say("CLIENT CONNECTED")
        self.clients(1)
        self.say("CLIENT DISCONNECTED")
        self.clients(0)
        self.assertEqual((self.brightness(), self.displays()), (7, []), "nothing picked, nothing changed")
        self.assertFalse((self.stubs / "busctl.log").exists())
        # Defaults: a dark screen; turned up by hand meanwhile, the user's value stays.
        self.settings({"enabled": True})
        self.say("CLIENT CONNECTED")
        self.wait_for(lambda: self.brightness() == 0, "dark screen")
        (self.sysfs / "acpi_video0/brightness.new").write_text("3\n")
        (self.sysfs / "acpi_video0/brightness.new").replace(self.sysfs / "acpi_video0/brightness")
        self.say("CLIENT DISCONNECTED")
        self.clients(0)
        self.assertEqual((self.brightness(), self.displays()), (3, []))

    def test_tile_toggle_and_status(self):
        self.start()
        self.assertEqual(self.status(), {"sunshine": "stopped", "clients": 0})
        self.assertEqual(json.loads(self.tool("status").stdout), {"sunshine": "stopped", "clients": 0})
        r = self.tool("toggle")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.wait_for(lambda: (self.status() or {}).get("sunshine") == "running", "running after the tile")
        self.assertIn(f"--user --no-block start {UNIT}", (self.stubs / "systemctl.log").read_text())
        self.tool("toggle")
        self.wait_for(lambda: (self.status() or {}).get("sunshine") == "stopped", "stopped after the tile")
        # Without Sunshine: the tile hides ("missing"), and the toggle says why.
        self.stop()
        (self.stubs / "installed").unlink()
        self.assertEqual(json.loads(self.tool("status").stdout), {"sunshine": "missing", "clients": 0})
        r = self.tool("toggle")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("not installed", r.stderr)

    def test_log_path_from_sunshine_conf(self):
        (self.config / "sunshine/sunshine.conf").write_text("# mine\nlog_path = logs/own.log\nupnp = disabled\n")
        self.log = self.config / "sunshine/logs/own.log"
        self.log.parent.mkdir()
        self.env["SUNSHINE_LOG"] = str(self.log)
        self.ctl("start")
        self.start()
        self.say("CLIENT CONNECTED")
        self.clients(1)


if __name__ == "__main__":
    unittest.main()
