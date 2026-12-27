"""`drift apply` follows settings.json: `--if-changed` does nothing while what it reads is
as the last apply read it, runs in full when it changed, and leaves what it said per settings group
in state/apply/problems.json (the pages show it). Restore and prune run it themselves.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import settings  # noqa: E402


class FollowsFile(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)
        self.conf = self.home / ".config/drift"
        self.conf.mkdir(parents=True)
        self.state = self.home / ".local/state/drift/apply"

    def apply(self, store, *flags):
        (self.conf / "settings.json").write_text(json.dumps({"$version": 1, **store}))
        env = {k: v for k, v in os.environ.items() if not k.startswith(("XDG_", "HYPRLAND", "DRIFT_"))}
        env["DRIFT_HOME"] = str(self.home)
        r = subprocess.run([str(BIN / "drift"), "apply", "-q", *flags], env=env, capture_output=True, text=True, timeout=60)
        return r.stdout + r.stderr

    def gaps(self):
        text = (self.conf / "hypr-settings.lua").read_text()
        return int(text.split("gaps_out = ", 1)[1].split(",", 1)[0])

    def problems(self):
        return json.loads((self.state / "problems.json").read_text())["problems"]

    def test_if_changed(self):
        self.apply({"driftHypr": {"gapsOut": 13}})
        self.assertEqual(self.gaps(), 13)
        self.assertEqual(self.problems(), {})
        # Nothing an apply reads changed: nothing is written, a removed file stays removed.
        (self.conf / "hypr-settings.lua").unlink()
        self.apply({"driftHypr": {"gapsOut": 13}, "driftTime": {"showSeconds": True}}, "--if-changed")
        self.assertFalse((self.conf / "hypr-settings.lua").exists())
        # A setting an apply reads changed: in full.
        self.apply({"driftHypr": {"gapsOut": 17}}, "--if-changed")
        self.assertEqual(self.gaps(), 17)
        # drift · Appearance is read by Windows (READS): a change there runs it too.
        (self.conf / "hypr-settings.lua").unlink()
        self.apply({"driftHypr": {"gapsOut": 17}, "driftStyle": {"reduceMotion": True}}, "--if-changed")
        self.assertTrue((self.conf / "hypr-settings.lua").exists())

    def test_problems_per_group(self):
        self.apply({"driftHypr": {"gapsOut": 999}})
        p = self.problems()
        self.assertEqual(list(p), ["driftHypr"])
        self.assertIn("driftHypr.gapsOut", p["driftHypr"])
        self.apply({"driftHypr": {"gapsOut": 12}}, "--if-changed")
        self.assertEqual(self.problems(), {})
        # A file that does not parse: the whole file's problem, and the next apply runs in full.
        (self.conf / "settings.json").write_text("{")
        env = {k: v for k, v in os.environ.items() if not k.startswith(("XDG_", "HYPRLAND", "DRIFT_"))}
        subprocess.run([str(BIN / "drift"), "apply", "-q", "--if-changed"], env=dict(env, DRIFT_HOME=str(self.home)), capture_output=True, timeout=60)
        self.assertIn("unreadable", self.problems()["*"])

    def test_restore_and_prune_apply(self):
        with mock.patch("drift_lib.apply.apply") as apply, mock.patch.object(settings, "restore", return_value=0), \
                mock.patch.object(settings, "prune", return_value=0):
            settings.open_settings({}, ["restore", "2"])
            apply.assert_called_once_with(reload=True, if_changed=True)
            apply.reset_mock()
            settings.open_settings({}, ["restore", "--json"])
            settings.open_settings({}, ["restore"])
            settings.open_settings({}, ["prune", "--dry-run"])
            apply.assert_not_called()
            settings.open_settings({}, ["prune"])
            apply.assert_called_once_with(reload=True, if_changed=True)


if __name__ == "__main__":
    unittest.main()
