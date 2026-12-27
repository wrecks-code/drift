"""drift logs and drift report: the journal call, and a report with no value of settings.json."""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]


def in_home(code, home):
    env = {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}
    env.update(DRIFT_HOME=str(home), PYTHONPATH=str(ROOT / "bin"))
    return subprocess.run([sys.executable, "-c", code], capture_output=True, text=True, env=env, check=True).stdout


class Report(unittest.TestCase):
    SECRETS = {"driftCalendar": {"feeds": [{"url": "https://calendar.example.org/private/abc123.ics", "name": "Home calendar"}]},
               "driftWeatherMoon": {"place": "Somewhere Town", "units": "metric"},
               "driftWifi": {"lastNetwork": "ournetwork"}, "driftDock": {"animation": "pop"},
               "driftWallpaper": {"folder": "/home/someone/Pictures/Walls"}}

    def test_no_value_of_the_settings_is_in_it(self):
        with tempfile.TemporaryDirectory() as d:
            store = Path(d) / ".config/drift/settings.json"
            store.parent.mkdir(parents=True)
            store.write_text(json.dumps({"$version": 1, **self.SECRETS}))
            # doctor's text as it might quote a value
            text = in_home("from drift_lib import report; print(report.report_text(doctor_text="
                           "'WARN  calendar feed: https://calendar.example.org/private/abc123.ics failed; ournetwork is gone; animation pop', live=False))", d)
        for v in ("calendar.example.org", "abc123", "Home calendar", "Somewhere Town", "/home/someone", "ournetwork"):
            self.assertNotIn(v, text)
        self.assertIn("animation pop", text, "a choice of Drift's own is no personal data")
        self.assertIn("driftCalendar: feeds", text)
        self.assertIn("driftWeatherMoon: place, units", text)
        self.assertIn("== Versions", text)

    def test_logs_names_the_units(self):
        sys.path.insert(0, str(ROOT / "bin"))
        from drift_lib import report
        from drift_lib.registry import registry
        reg = registry()
        self.assertEqual(report.unit_of("bar", reg), "drift-bar.service")
        self.assertEqual(report.unit_of("drift-bar", reg), "drift-bar.service")
        self.assertEqual(report.unit_of("drift-sysupdates.timer", reg), "drift-sysupdates.timer")
        every = report.drift_units(reg)
        self.assertIn("drift-bar.service", every)
        self.assertIn("cliphist.service", every)
        argv = report.journal_argv(["drift-bar.service"], since="-1h", follow=True)
        self.assertEqual(argv, ["journalctl", "--user", "--no-hostname", "--since", "-1h", "-u", "drift-bar.service", "-f"])
        self.assertIn("-b", report.journal_argv(every))


if __name__ == "__main__":
    unittest.main()


class About(unittest.TestCase):
    """What the machine runs, for Settings → Updates → About and `drift version --json`."""

    def setUp(self):
        sys.path.insert(0, str(ROOT / "bin"))
        self.addCleanup(sys.path.remove, str(ROOT / "bin"))
        from drift_lib import report
        self.report = report

    def dmi(self, **fields):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        for name, text in fields.items():
            (Path(tmp.name) / name).write_text(text + "\n")
        return Path(tmp.name)

    def test_the_model_name_where_the_firmware_puts_it(self):
        self.assertEqual(self.report.computer_name(self.dmi(sys_vendor="LENOVO", product_name="00AB", product_version="Example 14 X1")),
                         "Lenovo Example 14 X1")

    def test_placeholders_are_left_out(self):
        self.assertEqual(self.report.computer_name(self.dmi(sys_vendor="ASUS", product_name="BOARD X100", product_version="System Version")), "ASUS BOARD X100")
        self.assertEqual(self.report.computer_name(self.dmi(sys_vendor="Acme Inc.", product_name="Slim 13 100", product_version="")), "Acme Inc. Slim 13 100")
        self.assertEqual(self.report.computer_name(self.dmi()), "unknown")

    def test_versions_from_the_programs(self):
        answers = {"qs": (0, "Quickshell 0.3.2 (revision 4f50, distributed by Drift)\n"),
                   "Hyprland": (0, "Hyprland 0.56.2 built from branch  at commit efb5\n"),
                   "sh": (0, "\tlibQt6Core.so.6 => /nonexistent/libQt6Core.so.6 (0x0)\n"),
                   "qtpaths6": (0, "6.10.2\n"), "git": (0, "0a892c96\n")}
        with mock.patch.object(self.report, "run", side_effect=lambda argv, timeout=0: answers.get(argv[0], (1, ""))), \
             mock.patch.dict(os.environ, {"HYPRLAND_INSTANCE_SIGNATURE": ""}):
            info = self.report.about()
        self.assertEqual((info["quickshell"], info["hyprland"], info["qt"], info["commit"]), ("0.3.2", "0.56.2", "6.10.2", "0a892c96"))
        self.assertEqual(list(info), [key for key, _ in self.report.ABOUT])
        self.assertEqual(self.report.about_lines(info)[3], "Hyprland: 0.56.2")

    def test_a_missing_program_says_so(self):
        with mock.patch.object(self.report, "run", return_value=(127, "")):
            self.assertEqual(self.report.program_version(["qs", "--version"]), "not found")
