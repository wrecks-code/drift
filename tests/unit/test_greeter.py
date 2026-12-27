"""`drift greeter`: greetd's config edited line by line, the copy for the greeter user,
what root would run, the doctor check and setup's step. In a sandbox (DRIFT_HOME, DRIFT_SYSROOT):
nothing runs as root. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

REPO = Path(__file__).parents[2]

CONFIG = """[terminal]
vt = 1

[default_session]
command = "tuigreet --time --cmd start-hyprland-drift"
user = "greeter"

[initial_session]
command = "start-hyprland-drift"
user = "anna"
"""


class Greeter(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-greeter-test-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.home, self.sys = self.root / "home", self.root / "sys"
        (self.home / ".config/drift").mkdir(parents=True)
        (self.home / ".local/state/drift").mkdir(parents=True)
        (self.sys / "etc/greetd").mkdir(parents=True)
        old = {k: os.environ.get(k) for k in ("DRIFT_HOME", "DRIFT_SYSROOT")}
        self.addCleanup(lambda: [os.environ.pop(k, None) if v is None else os.environ.__setitem__(k, v) for k, v in old.items()])
        os.environ.update(DRIFT_HOME=str(self.home), DRIFT_SYSROOT=str(self.sys))
        sys.path.insert(0, str(REPO / "bin"))
        self.addCleanup(sys.path.remove, str(REPO / "bin"))
        self.forget()
        self.addCleanup(self.forget)
        from drift_lib import common, greeter
        self.common, self.g = common, greeter
        common.items.clear()

    def forget(self):
        for name in [m for m in sys.modules if m.startswith("drift_lib")]:
            del sys.modules[name]

    def config(self, text=CONFIG):
        (self.sys / "etc/greetd/config.toml").write_text(text)

    def reports(self, level=None):
        return [i["text"] for i in self.common.items if level is None or i["level"] == level]

    def test_the_command_is_replaced_and_nothing_else(self):
        new = self.g.with_command(CONFIG, "drift-greeter")
        self.assertEqual(self.g.default_session(new), ("drift-greeter", "greeter"))
        self.assertIn('[initial_session]\ncommand = "start-hyprland-drift"', new)
        self.assertEqual(new.replace('command = "drift-greeter"', 'command = "tuigreet --time --cmd start-hyprland-drift"'), CONFIG)
        self.assertTrue(self.g.uses_drift("/usr/local/bin/drift-greeter"))
        self.assertFalse(self.g.uses_drift("tuigreet --cmd drift-greeter"))

    def test_a_config_without_a_default_session_gets_one(self):
        new = self.g.with_command("[terminal]\nvt = 1\n", "drift-greeter")
        self.assertEqual(self.g.default_session(new), ("drift-greeter", "greeter"))
        self.assertEqual(self.g.default_session("not = [toml"), (None, None))

    def test_the_copy_holds_the_greeter_the_kit_and_only_the_look(self):
        (self.home / ".config/drift/settings.json").write_text(json.dumps({
            "$version": 1, "driftStyle": {"font": "Manrope", "cornerRounding": 80},
            "driftRegion": {"timeFormat": "HH:mm", "latitude": "52.5"}, "driftCalendar": {"feeds": "https://example.invalid/x.ics"}}))
        (self.home / ".config/drift/colors.json").write_text('{"primary": "#ffffff"}')
        pic = self.home / "Pictures/water.JPG"
        pic.parent.mkdir()
        pic.write_bytes(b"jpeg")
        (self.home / ".local/state/drift/session.json").write_text(json.dumps({"wallpaperPath": str(pic)}))
        with mock.patch.object(self.g, "home_fonts", return_value=[]):
            out = self.g.stage(self.root / "stage", "tuigreet --cmd x")
        self.assertTrue((out / "shell.qml").is_file() and (out / "Greeter.qml").is_file() and (out / "greeter.js").is_file())
        self.assertTrue((out / "kit/qs/Ui.qml").is_file() and not (out / "kit").is_symlink())
        self.assertFalse(any(p.is_symlink() for p in out.rglob("*")), "links followed: the greeter user can't read the checkout")
        look = json.loads((out / "look/drift/settings.json").read_text())
        self.assertEqual(look["driftRegion"], {"timeFormat": "HH:mm"}, "only the clock's format of the region")
        self.assertNotIn("driftCalendar", look)
        self.assertEqual(json.loads((out / "look/drift/greeter.json").read_text()), {"wallpaper": "wallpaper.jpg"})
        self.assertEqual((out / "look/drift/wallpaper.jpg").read_bytes(), b"jpeg")
        self.assertEqual((out / "fallback").read_text().strip(), "tuigreet --cmd x")
        self.assertEqual((out / "VERSION").read_text().strip(), self.g.stamp())

    def test_install_prints_what_root_would_run(self):
        self.config()
        out = io.StringIO()
        with redirect_stdout(out):
            code = self.g.install_cmd()
        text = out.getvalue()
        self.assertEqual(code, 0, self.reports())
        self.assertIn("as root:", text)
        self.assertIn("/usr/local/share/drift-greeter.new", text)
        self.assertIn("install -Dm 755", text)
        self.assertIn("[ -e /etc/greetd/config.toml.drift-backup ] || cp -p /etc/greetd/config.toml /etc/greetd/config.toml.drift-backup", text)
        self.assertIn("-o greeter", text)
        self.assertEqual((self.sys / "etc/greetd/config.toml").read_text(), CONFIG, "a sandbox changes nothing")

    def test_no_greetd_no_greeter(self):
        self.assertEqual(self.g.install_cmd(), 1)
        self.assertIn("doesn't log in through greetd", self.reports("FAIL")[0])
        self.assertEqual(self.g.todo(), "")
        self.common.items.clear()
        self.g.check()
        self.assertEqual(self.reports(), [], "a machine without greetd: doctor says nothing")

    def test_doctor_and_setup(self):
        self.config()
        self.assertIn("install Drift's greeter", self.g.todo())
        self.g.check()
        self.assertIn("greetd runs tuigreet", self.reports("ok")[0])
        self.common.items.clear()
        self.config(self.g.with_command(CONFIG, "drift-greeter"))
        self.g.check()
        self.assertIn("is missing", self.reports("FAIL")[0])
        self.common.items.clear()
        share = self.sys / "usr/local/share/drift-greeter"
        share.mkdir(parents=True)
        (share / "shell.qml").write_text("")
        (self.sys / "usr/local/bin").mkdir(parents=True)
        (self.sys / "usr/local/bin/drift-greeter").write_text("")
        (share / "VERSION").write_text("old\n")
        self.g.check()
        self.assertIn("older than the checkout", self.reports("WARN")[0])
        self.assertIn("copy the greeter again", self.g.todo())
        self.common.items.clear()
        (share / "VERSION").write_text(self.g.stamp() + "\n")
        self.g.check()
        self.assertIn("up to date", self.reports("ok")[0])
        self.assertEqual(self.g.todo(), "")

    def test_off_puts_the_backup_back(self):
        self.config(self.g.with_command(CONFIG, "drift-greeter"))
        (self.sys / "etc/greetd/config.toml.drift-backup").write_text(CONFIG)
        out = io.StringIO()
        with redirect_stdout(out):
            self.assertEqual(self.g.off_cmd(), 0)
        self.assertIn("cp -p /etc/greetd/config.toml.drift-backup /etc/greetd/config.toml", out.getvalue())


if __name__ == "__main__":
    unittest.main()
