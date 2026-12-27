"""The lock screen: `drift apply` writes Appearance's font and rounding for hyprlock, and
`drift doctor` says when hyprlock would be started with something else.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

REPO = Path(__file__).parents[2]


class Lock(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-lock-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.cfg = self.home / ".config/drift"
        self.cfg.mkdir(parents=True)
        old = os.environ.get("DRIFT_HOME")
        self.addCleanup(lambda: os.environ.pop("DRIFT_HOME", None) if old is None else os.environ.__setitem__("DRIFT_HOME", old))
        os.environ["DRIFT_HOME"] = str(self.home)
        sys.path.insert(0, str(REPO / "bin"))
        self.addCleanup(sys.path.remove, str(REPO / "bin"))
        self.forget()
        self.addCleanup(self.forget)
        from drift_lib import doctor, registry
        self.doctor, self.reg = doctor, registry.registry()
        doctor.deps.hint = lambda ids: None
        (self.cfg / "hyprlock.conf").symlink_to(REPO / "config/hyprlock.conf")

    def forget(self):
        """drift_lib reads DRIFT_HOME on import: a fresh import here, none left for other tests."""
        for name in [m for m in sys.modules if m.startswith("drift_lib")]:
            del sys.modules[name]

    def apply(self, style=None):
        if style is not None:
            (self.cfg / "settings.json").write_text(json.dumps({"$version": 1, "driftStyle": style}))
        r = subprocess.run([sys.executable, str(REPO / "bin/drift"), "apply"], capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return (self.cfg / "lock-style.conf").read_text()

    def check(self):
        out = io.StringIO()
        with redirect_stdout(out):
            self.doctor.check_lock(self.reg)
        return out.getvalue()

    def test_style_values(self):
        self.assertIn("$drift_font = Manrope\n$drift_rounding = 26\n", self.apply())
        self.assertIn("$drift_font = Inter\n$drift_rounding = 13\n", self.apply({"font": "Inter", "cornerRounding": 50}))
        # A value hyprlang can't take keeps the last applied one.
        self.assertIn("$drift_font = Inter\n$drift_rounding = 13\n", self.apply({"font": "x # $y", "cornerRounding": 500}))

    def test_field_has_one_shape(self):
        """No surface styles: the field is a pill at 100% rounding, its size fixed in the config."""
        self.assertNotIn("$drift_lock_field", self.apply({}))
        self.assertNotIn("$drift_lock_field", (REPO / "config/hyprlock.conf").read_text())

    def test_motion_follows_the_style(self):
        """The lock screen comes and goes in the motion style and speed, still with "Reduce motion"."""
        pop = self.apply({})
        self.assertIn("$drift_lock_motion = true\n$drift_lock_in = 1.2\n$drift_lock_in_curve = 0.34, 1, 0.64, 1\n", pop)
        glide = self.apply({"style": "glide"})
        self.assertIn("$drift_lock_in = 2.2\n$drift_lock_in_curve = 0.05, 0.7, 0.1, 1\n$drift_lock_out = 1.7\n", glide)
        self.assertIn("$drift_lock_in = 1.1\n", self.apply({"style": "glide", "speed": 200}))
        self.assertIn("$drift_lock_motion = false\n", self.apply({"reduceMotion": True}))
        # A style motion.js does not know is its default, as everywhere else.
        self.assertIn("$drift_lock_in_curve = 0.34, 1, 0.64, 1\n", self.apply({"style": "wobble"}))
        # Every variable the block in config/hyprlock.conf reads is written.
        conf = (REPO / "config/hyprlock.conf").read_text()
        block = conf[conf.index("animations {"):conf.index("}", conf.index("animations {"))]
        for var in set(re.findall(r"\$(drift_lock_\w+)", block)):
            self.assertIn(f"${var} = ", pop)

    def text(self, settings, env=None):
        """lock-text.conf for these settings ({"driftRegion": …, "driftInput": …}), in `env`'s language."""
        (self.cfg / "settings.json").write_text(json.dumps({"$version": 1, **settings}))
        r = subprocess.run([sys.executable, str(REPO / "bin/drift"), "apply"], capture_output=True, text=True, timeout=30,
                           env={**os.environ, "LC_ALL": "", "LC_TIME": "", "LANG": "de_DE.UTF-8", **(env or {})})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return (self.cfg / "lock-text.conf").read_text()

    def test_time_follows_the_time_format(self):
        """The lock screen's time as Region & Location → Time format, as Clock.time writes it."""
        self.assertIn('$drift_lock_time = <span font_features="tnum">$TIME</span>\n', self.text({}))
        twelve = self.text({"driftRegion": {"timeFormat": "h:mm AP"}})
        self.assertIn("$drift_lock_time = cmd[update:1000] LC_TIME=C date +'<span font_features=\"tnum\">%-I:%M %p</span>'\n", twelve)
        self.assertIn("%-H:%M", self.text({"driftRegion": {"timeFormat": "H:mm"}}))
        # A value Region & Location does not offer is 24 h, as in Clock.time.
        self.assertIn("$TIME</span>", self.text({"driftRegion": {"timeFormat": "x"}}))

    def test_date_in_the_language_of_dates(self):
        self.assertIn("$drift_lock_date = cmd[update:60000] date +'%A, %-d. %B'\n", self.text({}))
        self.assertIn("$drift_lock_date = cmd[update:60000] LC_TIME=C date +'%A, %-d %B'\n", self.text({"driftRegion": {"dateLanguage": "english"}}))
        self.assertIn("date +'%A, %B %-d'", self.text({}, {"LANG": "en_US.UTF-8"}))
        self.assertIn("date +'%A, %-d %B'", self.text({}, {"LANG": "en_GB.UTF-8"}))
        self.assertIn("LC_TIME=C date +'%A, %-d %B'", self.text({}, {"LANG": "C"}))

    def test_layout_only_with_several(self):
        self.assertIn("$drift_lock_placeholder = Password\n", self.text({}))
        self.assertIn("$drift_lock_placeholder = Password  ·  $LAYOUT\n", self.text({"driftInput": {"kbLayout": "de,us"}}))
        self.assertIn("$drift_lock_placeholder = Password\n", self.text({"driftInput": {"kbLayout": "us"}}))

    def test_fallback_lines_are_the_defaults(self):
        """The lines in config/hyprlock.conf that hold until lock-text.conf exists: the defaults'."""
        conf = (REPO / "config/hyprlock.conf").read_text()
        text = self.text({})
        for key in ("time", "placeholder"):
            line = next(l for l in text.splitlines() if l.startswith(f"$drift_lock_{key} = "))
            self.assertIn(line + "\n", conf)
        self.assertIn("$drift_lock_date = cmd[update:60000] date +'%A, %-d %B'\n", conf)
        self.assertLess(conf.index("source = ~/.config/drift/lock-text.conf"), conf.index("general {"))
        self.assertIn("capslock_color = $drift_tertiary", conf)
        self.assertIn("placeholder_text = $drift_lock_placeholder", conf)

    def test_doctor(self):
        self.apply()
        self.assertIn("ok", self.check())
        self.assertNotIn("FAIL", self.check())
        (self.cfg / "settings.json").write_text(json.dumps({"$version": 1, "driftStyle": {"cornerRounding": 0}}))
        self.assertIn("WARN", self.check())
        self.apply()
        idle = self.cfg / "hypridle.conf"
        idle.write_text(idle.read_text().replace("drift/hyprlock.conf", "hypr/hyprlock.conf"))
        self.assertIn("does not start hyprlock with", self.check())
        self.apply()
        (self.cfg / "hyprlock.conf").unlink()
        (self.cfg / "hyprlock.conf").write_text("general {}\n")
        # A real file there counts as installed and is reported as not the repo's.
        self.assertIn("is not the repo's", self.check())


if __name__ == "__main__":
    unittest.main()
