"""Screen & Sleep: other times on battery and the dim step in the generated hypridle.conf, and the
tests each command makes, run against a faked power supply (a battery Discharging or not)."""
import importlib.util
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
spec = importlib.util.spec_from_file_location("idle_apply", REPO / "parts/idle/apply.py")
A = importlib.util.module_from_spec(spec)
spec.loader.exec_module(A)
from drift_lib.registry import read_defaults  # noqa: E402

DEFAULTS = read_defaults(REPO / "parts/idle/defaults.js")[0]


def listeners(conf):
    """[(timeout, on-timeout, on-resume)] of a hypridle.conf."""
    out = []
    for block in re.findall(r"listener \{(.*?)\n\}", conf, re.S):
        t = int(re.search(r"timeout = (\d+)", block).group(1))
        on = re.search(r"on-timeout = (.*)", block).group(1)
        res = re.search(r"on-resume = (.*)", block)
        out.append((t, on, res.group(1) if res else ""))
    return out


def fires(cmd, status):
    """Whether the test in front of `cmd` lets it run with the battery's status `status` (None: no battery)."""
    with tempfile.TemporaryDirectory() as tmp:
        if status is not None:
            (Path(tmp) / "BAT0").mkdir()
            (Path(tmp) / "BAT0/status").write_text(status + "\n")
        (Path(tmp) / "AC").mkdir()
        (Path(tmp) / "AC/online").write_text("1\n")
        test = cmd.split(" && {")[0].replace(A.SUPPLY, tmp)
        return subprocess.run(["sh", "-c", test], timeout=10).returncode == 0


class Battery(unittest.TestCase):
    def test_defaults_write_what_they_wrote_before(self):
        conf = A.hypridle(dict(DEFAULTS))
        self.assertEqual([(t, on) for t, on, _ in listeners(conf)],
                         [(900, A.DPMS_OFF), (900, A.LOCK), (3600, "systemctl suspend")])
        self.assertNotIn("Discharging", conf)
        self.assertNotIn("brightnessctl", conf)

    def test_both_power_sources(self):
        c = dict(DEFAULTS, batteryTimes=True, batteryScreenOffMinutes=5, batteryLockMinutes=10, batterySuspendMinutes=30)
        got = listeners(A.hypridle(c))
        self.assertEqual([t for t, _, _ in got], [300, 600, 900, 900, 1800, 3600])
        for status, on_battery in (("Discharging", True), ("Charging", False), ("Full", False), ("Not charging", False), (None, False)):
            running = [t for t, on, _ in got if fires(on, status)]
            self.assertEqual(running, [300, 600, 1800] if on_battery else [900, 900, 3600], status)

    def test_battery_times_off_on_a_battery_never_count(self):
        got = listeners(A.hypridle(dict(DEFAULTS, batteryScreenOffMinutes=1)))
        self.assertNotIn(60, [t for t, _, _ in got])

    def test_the_dim_step(self):
        got = listeners(A.hypridle(dict(DEFAULTS, dimSeconds=30)))
        self.assertEqual(got[0], (870, A.DIM, A.UNDIM))
        self.assertNotIn("brightnessctl", A.hypridle(dict(DEFAULTS, dimSeconds=30, screenOffMinutes=0)))
        self.assertNotIn("brightnessctl", A.hypridle(dict(DEFAULTS, dimSeconds=300, screenOffMinutes=5)), "not before the start")
        both = listeners(A.hypridle(dict(DEFAULTS, dimSeconds=15, batteryTimes=True)))
        self.assertEqual([t for t, on, _ in both if "brightnessctl" in on], [285, 885])

    def test_dim_restores_only_what_it_saved(self):
        with tempfile.TemporaryDirectory() as tmp:
            bin_ = Path(tmp) / "bin"
            bin_.mkdir()
            (bin_ / "brightnessctl").write_text(f"#!/bin/sh\necho \"$*\" >> {tmp}/calls\n")
            (bin_ / "brightnessctl").chmod(0o755)
            env = {"PATH": f"{bin_}:/usr/bin:/bin", "XDG_RUNTIME_DIR": tmp}

            def sh(cmd):
                subprocess.run(["sh", "-c", cmd], env=env, timeout=10)
            sh(A.UNDIM)
            sh(A.DIM)
            sh(A.DIM)
            sh(A.UNDIM)
            sh(A.UNDIM)
            self.assertEqual((Path(tmp) / "calls").read_text().splitlines(), ["-q -s set 30%", "-q -r"])


if __name__ == "__main__":
    unittest.main()
