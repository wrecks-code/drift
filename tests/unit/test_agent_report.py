"""`drift report --for-agent` and last-crash.md: what the report holds, the same cuts as
`drift report` plus the home as ~, and the file only with driftUpdates.crashReport on.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).parents[2]


class AgentReport(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-agent-report-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        (self.home / ".config/drift").mkdir(parents=True)
        old = os.environ.get("DRIFT_HOME")
        self.addCleanup(lambda: os.environ.pop("DRIFT_HOME", None) if old is None else os.environ.__setitem__("DRIFT_HOME", old))
        os.environ["DRIFT_HOME"] = str(self.home)
        sys.path.insert(0, str(REPO / "bin"))
        self.addCleanup(sys.path.remove, str(REPO / "bin"))
        self.forget()
        self.addCleanup(self.forget)
        from drift_lib import heal, report
        self.report, self.heal = report, heal

    def forget(self):
        for name in [m for m in sys.modules if m.startswith("drift_lib")]:
            del sys.modules[name]

    def settings(self, store):
        (self.home / ".config/drift/settings.json").write_text(json.dumps({"$version": 1, **store}))

    def text(self, **kw):
        args = dict(state={"Description": "Drift · Bar (Quickshell)", "Result": "start-limit-hit", "NRestarts": "5"},
                    versions=["Drift: 2026.12.19 (+3)", "Hyprland: 0.56.2"],
                    journal=f"qs[12]: cannot open {self.home}/.cache/drift/x.json\nqs[12]: feed https://cal.example.invalid/secret.ics failed",
                    doctor='{"fails": 1, "problems": [{"level": "FAIL", "text": "drift-bar.service failed"}]}')
        args.update(kw)
        return self.report.agent_text("drift-bar.service", **args)

    def test_what_it_holds(self):
        self.settings({})
        text = self.text()
        self.assertTrue(text.startswith("# Drift crash report"))
        self.assertIn("AGENTS.md", text)
        self.assertIn("- unit: drift-bar.service", text)
        self.assertIn("- Result: start-limit-hit", text)
        self.assertIn("- Hyprland: 0.56.2", text)
        self.assertIn("```json\n{\"fails\": 1", text)

    def test_the_same_cuts_and_the_home_as_tilde(self):
        self.settings({"driftCalendar": {"feeds": "https://cal.example.invalid/secret.ics", "style": "pop"}})
        text = self.text()
        self.assertNotIn("secret.ics", text)
        self.assertIn(self.report.HIDDEN, text)
        self.assertNotIn(str(self.home), text)
        self.assertIn("cannot open ~/.cache/drift/x.json", text)
        self.assertEqual(self.report.scrub("/home/anna/x /home/annabel/y", [], home="/home/anna"), "~/x /home/annabel/y")

    def test_no_failed_unit(self):
        self.settings({})
        text = self.report.agent_text("", versions=[], doctor="{}")
        self.assertIn("None is in the failed state now.", text)
        self.assertNotIn("journal lines", text)

    def test_last_crash_only_when_on(self):
        target = self.home / ".local/state/drift/last-crash.md"
        with mock.patch.object(self.report, "agent_text", return_value="# Drift crash report\n"):
            conf = self.home / ".config/drift/crash-report.conf"
            self.heal.keep_report("drift-bar.service")
            self.assertFalse(target.exists(), "no conf (off by default): nothing written")
            sys.path.insert(0, str(REPO / "parts/updates"))
            try:
                import apply as updates_apply
            finally:
                sys.path.remove(str(REPO / "parts/updates"))
            conf.write_text(updates_apply.generate({"crashReport": False}, None)["crash-report.conf"])
            self.heal.keep_report("drift-bar.service")
            self.assertFalse(target.exists(), "off: nothing written")
            conf.write_text(updates_apply.generate({"crashReport": True}, None)["crash-report.conf"])
            self.heal.keep_report("drift-bar.service")
            self.assertEqual(target.read_text(), "# Drift crash report\n")

    def test_the_notice_offers_it(self):
        calls = []
        with mock.patch.object(self.heal, "unit_info", return_value={"ActiveState": "failed", "Result": "signal", "Description": "Drift · Dock"}), \
             mock.patch.object(self.heal, "notification_server", return_value=True), \
             mock.patch.object(self.heal, "keep_report"), \
             mock.patch.object(self.heal.subprocess, "run", side_effect=lambda argv, **kw: calls.append(argv) or mock.Mock(returncode=0, stdout="report\n", stderr="")), \
             mock.patch.object(self.report, "agent_cmd") as copy:
            self.heal.failed("drift-dock.service")
        self.assertIn("report=Copy report", calls[0])
        copy.assert_called_once_with("drift-dock.service")


if __name__ == "__main__":
    unittest.main()
