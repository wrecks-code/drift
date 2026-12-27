"""`drift uninstall` on a live install: `systemctl disable` takes a linked unit's file away itself,
so its link is gone before uninstall gets to it; and no empty folder of Drift's stays behind.
Run: python3 -m unittest tests.unit.test_uninstall"""
import io
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import originals, setup, uninstall  # noqa: E402
from drift_lib.apply import generators  # noqa: E402
from drift_lib.helpers import write_atomic  # noqa: E402


class Live(unittest.TestCase):
    def test_a_unit_file_disable_removed_is_no_crash(self):
        with tempfile.TemporaryDirectory() as d:
            home = Path(d)
            units, qs, mine = home / ".config/systemd/user", home / ".config/quickshell", home / ".config/mine"
            for folder in (units, qs, mine):
                folder.mkdir(parents=True)
            links = [units / "drift-bar.service", units / "drift-failed@.service", qs / "bar"]
            for l in links:
                l.symlink_to("/nowhere")
            calls = []

            def run(argv, timeout=30):
                calls.append(argv[2:])
                if argv[2] == "disable":
                    for l in links[:2]:
                        l.unlink()
                return 0, ""
            names = dict(HOME=home, CONFIG_HOME=home / ".config", DATA_HOME=home / ".local/share", UNITS=units, HYPR=home / ".config/hypr",
                         LIVE=True, run=run, own_links=lambda reg: [(l, "x") for l in links], generated=lambda: [], system_unit=lambda u: False)
            out = io.StringIO()
            with mock.patch.multiple(uninstall, **names), mock.patch.object(uninstall.originals, "put_back", lambda dry_run: ([], [])), redirect_stdout(out):
                uninstall.uninstall()
            self.assertEqual([c[0] for c in calls], ["stop", "disable", "daemon-reload"], "stopped while systemd still knows them")
            self.assertEqual(calls[0][1:], ["drift-bar.service"], "a template is no unit to stop")
            self.assertFalse(qs.exists() or units.exists())
            self.assertTrue(mine.is_dir(), "only folders its own links were in")


class Originals(unittest.TestCase):
    """What was there before Drift comes back, byte for byte; what the user changed since stays."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.config = self.home / ".config"
        self.config.mkdir()
        folder = self.home / ".local/share/drift-backups/before-drift"
        for patch in (mock.patch.multiple(originals, HOME=self.home, DRIFT_CONFIG=self.config / "drift", FOLDER=folder,
                                          INDEX=folder / "index.json", LIVE=True, run=self.run_gsettings),
                      mock.patch.object(originals.shutil, "which", lambda p: p)):
            patch.start()
            self.addCleanup(patch.stop)
        self.keys = {"font-name": "'Mine 12'"}

    def run_gsettings(self, argv, timeout=30):
        if argv[1] == "set":
            self.keys[argv[3]] = argv[4]
        return 0, self.keys.get(argv[3], "''") + "\n"

    def write(self, path, text):
        with redirect_stdout(io.StringIO()):
            originals.remember(path, text)
        write_atomic(path, text)

    def back(self, dry_run=False):
        with redirect_stdout(io.StringIO()):
            return originals.put_back(dry_run)[0]

    def test_file_link_and_nothing_come_back_however_often_drift_wrote(self):
        dots = self.home / "dots.css"
        dots.write_text("dotfiles")
        mine, link, new = (self.config / n for n in ("gtk.css", "gtk4.css", "fresh/theme"))
        mine.write_text("/* mine */")
        link.symlink_to(dots)
        for n in range(12):
            for f in (mine, link, new):
                self.write(f, f"drift {n}")
        self.assertEqual(self.back(dry_run=True), [])
        self.assertEqual(mine.read_text(), "drift 11", "a dry run changes nothing")
        self.assertEqual(self.back(), [])
        self.assertEqual(mine.read_text(), "/* mine */")
        self.assertEqual((link.is_symlink(), link.read_text(), dots.read_text()), (True, "dotfiles", "dotfiles"))
        self.assertFalse(new.exists())

    def test_a_file_changed_since_stays_and_is_named(self):
        f = self.config / "qt6ct.conf"
        f.write_text("mine")
        self.write(f, "drift")
        f.write_text("drift, then the user's")
        left = self.back()
        self.assertEqual(f.read_text(), "drift, then the user's")
        self.assertIn("qt6ct.conf: changed since Drift wrote it; the one from before Drift is", left[0])
        self.assertEqual(originals.kept(f).read_text(), "mine")

    def test_a_file_an_older_drift_wrote_is_no_original(self):
        f = self.config / "gtk.css"
        f.write_text("/* Written by `drift theme` from Drift's palette, do not edit. */\nold")
        self.write(f, "new")
        self.assertFalse(originals.kept(f).exists())
        self.assertEqual(self.back(), [])
        self.assertFalse(f.exists())

    def test_a_kept_original_outlives_a_second_install(self):
        f = self.config / "gtk.css"
        for text in ("first", "second", "third"):
            f.write_text(text)
            self.write(f, "drift")
            f.write_text("changed since")
            self.back()
        copy = originals.kept(f)
        self.assertEqual([copy.with_name(n).read_text() for n in ("gtk.css.1", "gtk.css.2", "gtk.css")], ["first", "second", "third"])

    def test_drifts_own_folder_is_not_kept(self):
        self.write(self.config / "drift/colors.json", "{}")
        self.assertFalse(originals.INDEX.exists())

    def test_desktop_settings_come_back_unless_changed_since(self):
        for key, new in (("font-name", "Drift 11"), ("cursor-size", 24)):
            originals.remember_key(key, self.keys.setdefault(key, "32"), new)
            self.keys[key] = f"'{new}'" if isinstance(new, str) else str(new)
        originals.remember_key("font-name", "'Drift 11'", "Drift 12")
        self.keys["font-name"] = "'Drift 12'"
        self.keys["cursor-size"] = "48"
        self.back()
        self.assertEqual(self.keys, {"font-name": "'Mine 12'", "cursor-size": "48"})

    def test_the_line_in_hyprland_lua(self):
        lua = self.config / "hyprland.lua"
        for text in ("-- mine\nhl.bind(1)\n", "hl.config({ autogenerated = false })\nhl.bind(1)\n"):
            lua.write_text(text)
            setup.add_require(lua)
            self.assertIn('require("drift")', lua.read_text())
            lua.write_text(lua.read_text() + "-- added later\n")
            self.back()
            self.assertEqual(lua.read_text(), text + "-- added later\n")
        lua.unlink()
        setup.write_new(lua)
        self.back()
        self.assertFalse(lua.exists(), "a file setup wrote and nobody touched goes")

    def test_no_part_writes_outside_drifts_folder(self):
        for sid, _, mod in generators():
            for f in getattr(mod, "FILES", None) or (mod.FILE,):
                self.assertNotIn("..", Path(f).parts, f"{sid}: a file of the user's? Only originals.remember() may write there")
                self.assertFalse(Path(f).is_absolute(), sid)


class Ask(unittest.TestCase):
    def test_enter_is_no_for_a_file_of_the_users(self):
        for typed, answer, want in ((True, "", False), (True, "y", True), (False, "", True), (False, "n", False)):
            with mock.patch("builtins.input", lambda _: answer):
                self.assertEqual(setup.ask("x", typed=typed), want, (typed, answer))


if __name__ == "__main__":
    unittest.main()
