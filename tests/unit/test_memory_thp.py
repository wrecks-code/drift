"""MemoryTHP= (systemd 260+) is a drop-in that `drift install` links only where systemd knows it.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import install, lint  # noqa: E402

UNIT = "drift-notifications"
DROPIN = ROOT / install.thp_dropin(UNIT)[0]


def keys(path):
    return [l.split("=", 1)[0] for l in path.read_text().splitlines() if "=" in l and not l.lstrip().startswith("#")]


class Files(unittest.TestCase):
    def test_the_key_lives_only_in_the_drop_in(self):
        for unit in install.thp_units():
            dropin = ROOT / install.thp_dropin(unit)[0]
            self.assertNotIn("MemoryTHP", keys(ROOT / f"systemd/{unit}.service"))
            self.assertEqual(keys(dropin), ["MemoryTHP"])
            self.assertIn("[Service]", dropin.read_text())
        self.assertEqual(sorted(p.parent.name for p in ROOT.glob("systemd/*.service.d/memory-thp.conf")),
                         sorted(f"{u}.service.d" for u in install.thp_units()))


class Shape(unittest.TestCase):
    """every Quickshell unit has the drop-in, every unit the shared shape (lint says it, this pins the list)."""

    def test_every_quickshell_unit_is_in_thp_units(self):
        qs = sorted(u.stem for u in ROOT.glob("systemd/*.service")
                    if any(l.startswith("ExecStart=qs ") for l in u.read_text().splitlines()))
        self.assertEqual(qs, sorted(install.thp_units()))

    def test_every_unit_runs_in_session_slice(self):
        for u in ROOT.glob("systemd/*.service"):
            text = u.read_text()
            self.assertTrue("\nSlice=session.slice\n" in text or "# differs: Slice:" in text, u.name)

    def test_lint_names_a_unit_without_the_drop_in(self):
        from drift_lib import lint
        with tempfile.TemporaryDirectory() as tmp:
            unit = Path(tmp) / "drift-new.service"
            unit.write_text("[Unit]\nConditionEnvironment=HYPRLAND_INSTANCE_SIGNATURE\nOnFailure=drift-failed@%n.service\n[Service]\nSlice=session.slice\n"
                            "Environment=bo_reuse=0\nEnvironment=QS_ICON_THEME=Papirus-Dark\n"
                            "ExecStart=qs -c new\nRestart=on-failure\n[Install]\nWantedBy=drift-session.target\n")
            with mock.patch.object(lint, "SYSTEMD", Path(tmp)), mock.patch.object(lint, "report") as rep:
                lint.shared_shape_problem(unit)
                self.assertEqual([c.args[0] for c in rep.call_args_list], ["FAIL"])
                self.assertIn("memory-thp.conf", rep.call_args.args[1])
                rep.reset_mock()
                unit.write_text(unit.read_text().replace("Slice=session.slice", "").replace("ConditionEnv", "#"))
                lint.shared_shape_problem(unit)
                self.assertEqual(len(rep.call_args_list), 3)


class Link(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        for p in (mock.patch.object(install, "HOME", self.home),
                  mock.patch.object(install, "home_path", lambda rel: self.home / rel)):
            p.start()
            self.addCleanup(p.stop)
        self.link = self.home / install.thp_dropin(UNIT)[1]

    def run_with(self, version):
        with redirect_stdout(io.StringIO()) as out:
            install.link_thp(version, UNIT)
        return out.getvalue()

    def test_systemd_260_gets_it(self):
        out = self.run_with(260)
        self.assertTrue(self.link.is_symlink())
        self.assertEqual(Path(os.readlink(self.link)), DROPIN)
        self.assertIn("systemd 260 knows MemoryTHP=", out)
        self.assertEqual(self.run_with(261), "", "a second install changes nothing")

    def test_systemd_259_does_not_and_an_old_link_goes(self):
        self.assertEqual(self.run_with(259), "")
        self.assertFalse(self.link.parent.exists())
        self.run_with(260)
        out = self.run_with(259)
        self.assertFalse(self.link.parent.exists())
        self.assertIn("systemd 259 does not know MemoryTHP=", out)

    def test_a_file_of_the_users_stays(self):
        self.link.parent.mkdir(parents=True)
        self.link.write_text("[Service]\n")
        self.assertIn("in the way", self.run_with(260))
        self.run_with(259)
        self.assertEqual(self.link.read_text(), "[Service]\n")

    def test_version(self):
        with mock.patch.object(install, "run", return_value=(0, "systemd 259 (259.9-0ubuntu0.1)\n+PAM +AUDIT\n")):
            self.assertEqual(install.systemd_version(), 259)
        with mock.patch.object(install, "run", return_value=(1, "")):
            self.assertEqual(install.systemd_version(), 0)


class Differs(unittest.TestCase):
    """OnFailure, Restart and a Quickshell unit's Environment= set differ only with a reason."""
    BASE = ("[Unit]\nOnFailure=drift-failed@%n.service\n[Service]\nSlice=session.slice\n"
            "Environment=bo_reuse=0\nEnvironment=QS_ICON_THEME=Papirus-Dark\nExecStart=qs -c new\nRestart=on-failure\n")

    def fails(self, text):
        with tempfile.TemporaryDirectory() as tmp:
            unit = Path(tmp) / "drift-new.service"
            unit.write_text(text)
            (Path(tmp) / "drift-new.service.d").mkdir()
            (Path(tmp) / "drift-new.service.d/memory-thp.conf").write_text("")
            with mock.patch.object(lint, "SYSTEMD", Path(tmp)), mock.patch.object(lint, "report") as rep:
                lint.shared_shape_problem(unit)
                return [c.args[1] for c in rep.call_args_list if c.args[0] == "FAIL"]

    def test_the_common_shape_passes(self):
        self.assertEqual(self.fails(self.BASE), [])

    def test_each_difference_needs_its_reason(self):
        self.assertIn("OnFailure", " ".join(self.fails(self.BASE.replace("OnFailure=drift-failed@%n.service\n", ""))))
        self.assertIn("Restart=on-failure", " ".join(self.fails(self.BASE.replace("Restart=on-failure", "Restart=always"))))
        extra = self.BASE + "Environment=QSG_ATLAS_WIDTH=512 QSG_ATLAS_HEIGHT=512\n"
        self.assertEqual(len(self.fails(extra)), 2)
        self.assertEqual(len(self.fails(extra + "# differs: Environment: QSG_ATLAS_WIDTH: why\n")), 1)
        self.assertEqual(self.fails(extra + "# differs: Environment: QSG_ATLAS_WIDTH, QSG_ATLAS_HEIGHT: why\n"), [])
        self.assertIn("bo_reuse is missing", " ".join(self.fails(self.BASE.replace("Environment=bo_reuse=0\n", ""))))
        self.assertEqual(self.fails(self.BASE.replace("Restart=on-failure", "Restart=no") + "# differs: Restart: on demand\n"), [])

    def test_a_oneshot_needs_no_restart(self):
        self.assertEqual(self.fails("[Unit]\nOnFailure=drift-failed@%n.service\n[Service]\nSlice=session.slice\nType=oneshot\nExecStart=true\n"), [])


if __name__ == "__main__":
    unittest.main()
