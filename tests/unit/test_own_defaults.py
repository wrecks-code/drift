"""No default is one person's own. Keyboard layout: the system's; holidays: the
country of the system's locale where Drift has a list; the date: the date language's pattern; the
idle lock: on with the screens off. A machine from before keeps what it had through `pin` steps,
once; a new home never gets them. (The holidays' and the date's language rules: calendar.test.mjs.)
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import importlib.util
import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import migrate  # noqa: E402
from drift_lib.apply import lua  # noqa: E402
from drift_lib.registry import registry  # noqa: E402
from drift_lib.settings import read_defaults  # noqa: E402


def part_module(part):
    spec = importlib.util.spec_from_file_location(f"apply_{part}", ROOT / f"parts/{part}/apply.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def defaults(part):
    return read_defaults(ROOT / f"parts/{part}/defaults.js")[0]


# What an older install ran on.
BEFORE = {"driftInput": {"kbLayout": ["de"]}, "driftRegion": {"holidays": "DE", "autoLocation": True}, "driftIdle": {"lockMinutes": 0}}


class Defaults(unittest.TestCase):
    def test_keyboard_layout_is_the_systems(self):
        self.assertEqual(defaults("input")["kbLayout"], [])
        inp = part_module("input")
        self.assertEqual(inp.system_layout("   X11 Layout: us\n    X11 Model: pc105\n"), "us")
        self.assertEqual(inp.system_layout("   X11 Layout: de,us\n  X11 Variant: nodeadkeys,\n"), "de(nodeadkeys),us")
        self.assertEqual(inp.system_layout("System Locale: LANG=C\n"), "us", "nothing set: XKB's own us")
        self.assertEqual(inp.system_layout("   X11 Layout: de;rm -rf\n"), "us", "only XKB names")
        c = dict(defaults("input"))
        orig = inp.system_layout
        inp.system_layout = lambda status=None: "us"
        try:
            self.assertIn('kb_layout = "us"', inp.generate(c, lua))
            self.assertIn('kb_layout = "fr"', inp.generate(dict(c, kbLayout=["fr"]), lua), "a chosen layout wins")
            self.assertIn('kb_layout = "fr,de"', inp.generate(dict(c, kbLayout="fr,de"), lua), "the older text too")
        finally:
            inp.system_layout = orig

    def test_holidays_follow_the_system(self):
        self.assertEqual(defaults("region")["holidays"], "system")

    def test_date_follows_the_date_language(self):
        self.assertEqual(defaults("date")["format"], "short")
        self.assertEqual(defaults("region")["dateLanguage"], "system")

    def test_idle_locks_with_the_screens_off(self):
        d = defaults("idle")
        self.assertEqual(d["lockMinutes"], d["screenOffMinutes"])
        conf = part_module("idle").hypridle(dict(d))
        self.assertRegex(conf, r"timeout = 900\n\s*on-timeout = loginctl lock-session")


class Pins(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.file, self.pins, self.versions = self.dir / "settings.json", self.dir / "pins.json", self.dir / "versions"
        self.reg = registry()

    def migrate(self):
        out = io.StringIO()
        with redirect_stdout(out):
            migrate.key_migrations(self.reg, self.file, self.versions, self.pins)
        return out.getvalue()

    def write(self, store):
        self.file.write_text(json.dumps(store, indent=2) + "\n")

    def read(self):
        return json.loads(self.file.read_text())

    def test_a_dry_run_says_what_and_writes_nothing(self):
        # drift migrate --dry-run.
        self.write({"driftBar": {"height": 40}})
        before = self.file.read_text()
        out = io.StringIO()
        with redirect_stdout(out):
            migrate.key_migrations(self.reg, self.file, self.versions, self.pins, dry_run=True)
        self.assertIn("not written (--dry-run", out.getvalue())
        self.assertIn("driftInput.kbLayout", out.getvalue())
        self.assertEqual(self.file.read_text(), before)
        self.assertFalse(self.pins.exists())
        self.assertFalse(self.versions.exists())
        self.migrate()
        out = io.StringIO()
        with redirect_stdout(out):
            migrate.key_migrations(self.reg, self.file, self.versions, self.pins, dry_run=True)
        self.assertIn("nothing to migrate", out.getvalue())

    def test_an_old_store_keeps_each_value(self):
        self.write({"driftBar": {"height": 40}})
        out = self.migrate()
        for store, values in BEFORE.items():
            for key, value in values.items():
                with self.subTest(key=key):
                    self.assertEqual(self.read()[store][key], value)
                    self.assertIn(f"{store}.{key} kept at", out)
        self.assertEqual(self.read()["driftBar"], {"height": 40})

    def test_once_and_a_later_reset_stays(self):
        self.write({"driftInput": {"kbLayout": "fr"}})
        self.migrate()
        self.assertEqual(self.read()["driftInput"]["kbLayout"], ["fr"], "a value set is left alone (as an array)")
        after = self.file.read_text()
        self.assertEqual(self.migrate(), "", "a second run says and writes nothing")
        self.assertEqual(self.file.read_text(), after)
        store = self.read()
        del store["driftIdle"]["lockMinutes"]   # reset to the new default on the page
        self.write(store)
        self.migrate()
        self.assertNotIn("lockMinutes", self.read()["driftIdle"])

    def test_a_new_home_is_never_pinned(self):
        self.migrate()   # no settings.json yet: what `drift install` does too
        self.assertFalse(self.file.exists())
        self.write({"driftBar": {"height": 40}})   # the settings app's first write
        self.assertEqual(self.migrate(), "")
        self.assertEqual(self.read(), {"$version": migrate.checkout_level(migrate.declared_migrations(self.reg)), "driftBar": {"height": 40}},
                         "no pin; only the stamp")

    def test_another_file_keeps_its_own_record(self):
        live = self.dir / "live-pins.json"
        orig = migrate.PINS
        migrate.PINS = live
        try:
            out = io.StringIO()
            with redirect_stdout(out):
                migrate.key_migrations(self.reg, self.file, self.versions)   # no settings.json: settle
        finally:
            migrate.PINS = orig
        self.assertFalse(live.exists(), "a test's settings file never marks the machine as pinned")
        self.assertTrue((self.dir / "settings.pins.json").exists())

    def test_every_pin_has_its_part(self):
        pinned = {f"{m['from'][0]}.{m['from'][1]}": m["pin"] for m in migrate.declared_migrations(self.reg) if "pin" in m}
        self.assertEqual(pinned, {f"{s}.{k}": v for s, kv in BEFORE.items() for k, v in kv.items()})



class KeyRead(unittest.TestCase):
    """A settings key counts as read only where code reads it, not in a comment or a sentence."""
    def setUp(self):
        from drift_lib import lint
        self.lint = lint

    def read(self, name, text):
        return self.lint.key_read("sound", self.lint.code_only(Path(name), text))

    def test_a_key_named_only_in_a_comment_is_not_read(self):
        self.assertFalse(self.read("Widget.qml", "// plays a sound when done\nText { text: \"Play a sound\" }\n/* sound */"))
        self.assertFalse(self.read("apply.py", "x = 1  # the sound\n"))
        self.assertFalse(self.read("x.lua", "-- sound\n"))

    def test_the_forms_that_read(self):
        for text in ("visible: conf.sound", "Config.conf.sound", 'v("sound")', 'key: "sound"', "c['sound']", 'KEYS = ("a", "sound")'):
            self.assertTrue(self.read("Widget.qml" if "conf" in text or ":" in text else "apply.py", text), text)
        self.assertTrue(self.read("a.qml", 'Text { text: "http://x" }\nvisible: conf.sound'))

    def test_another_parts_read(self):
        self.assertTrue(self.lint.read_elsewhere("driftBar", "bar", "style", 'SS.resolve(DriftSettings.store("driftBar").style)'))
        self.assertTrue(self.lint.read_elsewhere("driftSound", "sound", "inputSwitch", "QS.picked(soundConf.inputSwitch)"))
        self.assertFalse(self.lint.read_elsewhere("driftSound", "sound", "inputSwitch", "inputSwitch"))


if __name__ == "__main__":
    unittest.main()
