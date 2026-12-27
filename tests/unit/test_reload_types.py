"""A running surface keeps the QML types its engine registered: a type a qmldir lists anew stays
"not a type" through every IPC reload (DriftEmpty after). `drift reload` restarts the
unit when a qmldir it loads changed after the process started, and `drift doctor` warns.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import common, paths, reload  # noqa: E402


class NewTypes(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-reload-types-")
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name)
        for d in ("kit/qs", "parts/keys", "surfaces/settings", "surfaces/bar"):
            (self.repo / d).mkdir(parents=True)
            (self.repo / d / "qmldir").write_text("module x\n")
            os.utime(self.repo / d / "qmldir", (1000, 1000))
        for name, value in (("REPO", self.repo), ("KIT", self.repo / "kit"), ("PARTS", self.repo / "parts"),
                            ("SURFACES", self.repo / "surfaces")):
            p = mock.patch.object(paths, name, value)
            p.start()
            self.addCleanup(p.stop)
        p = mock.patch.object(common, "quiet", False)
        p.start()
        self.addCleanup(p.stop)
        self.part = {"id": "settings", "qs": "settings", "service": "drift-settings"}

    def touch(self, rel, when):
        os.utime(self.repo / rel / "qmldir", (when, when))

    def test_only_qmldirs_changed_after_the_start(self):
        self.assertEqual(reload.new_qmldirs("settings", 2000), [])
        self.touch("kit/qs", 3000)
        self.touch("surfaces/bar", 3000)  # another surface's folder: not loaded by settings
        self.assertEqual(reload.new_qmldirs("settings", 2000), [self.repo / "kit/qs/qmldir"])
        self.assertEqual(reload.new_qmldirs("settings", 0), [], "no start time: nothing to compare")

    def test_started_at_reads_systemd(self):
        with mock.patch.object(reload, "run", return_value=(0, "@1797273106\n")):
            self.assertEqual(reload.started_at("drift-bar"), 1797273106.0)
        with mock.patch.object(reload, "run", return_value=(0, "\n")):
            self.assertEqual(reload.started_at("drift-bar"), 0.0)

    def reload(self, start):
        calls = []

        def run(cmd, timeout=30):
            calls.append(cmd)
            if cmd[:3] == ["systemctl", "--user", "is-active"]:
                return 0, "active\n"
            if "ExecMainStartTimestamp" in cmd:
                return 0, f"@{start}\n"
            return 0, ""
        out = io.StringIO()
        with mock.patch.object(reload, "run", run), mock.patch.object(reload, "active_parts", lambda reg: [self.part]), \
                mock.patch.object(reload, "runs_qs", lambda text: True), mock.patch.object(reload, "unit_text", lambda s: ""), \
                redirect_stdout(out):
            reload.reload_parts({}, ["settings"])
        return calls, out.getvalue()

    def test_reload_restarts_when_a_qmldir_is_newer(self):
        self.touch("kit/qs", 3000)
        calls, out = self.reload(2000)
        self.assertIn(["systemctl", "--user", "restart", "drift-settings"], calls)
        self.assertFalse([c for c in calls if "ipc" in c], "no IPC reload once it restarts")
        self.assertIn("restarted (kit/qs/qmldir changed", out)

    def test_reload_uses_ipc_otherwise(self):
        calls, out = self.reload(2000)
        self.assertNotIn(["systemctl", "--user", "restart", "drift-settings"], calls)
        self.assertTrue([c for c in calls if "ipc" in c])

    def test_not_a_type_is_a_runtime_error(self):
        import re
        self.assertRegex("WARN scene: @parts/keys/Settings.qml[293:9]: DriftEmpty is not a type", paths.RUNTIME_ERRORS)
        self.assertTrue(re.search(paths.RUNTIME_ERRORS, "DriftEmpty is not a type"))


if __name__ == "__main__":
    unittest.main()
