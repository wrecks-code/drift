"""The keys a part declares (part.json `settings`, bin/drift_lib/declared.py): the limits `drift
apply` takes from them, the module's own LIMITS over them, lint's checks of a declaration, doctor's
WARN for a stored value outside it and `drift settings set`'s refusal (fixtures), and the lists a
declaration must match where a consumer keeps its own (Lua tables, the motion engine).
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import importlib.util
import io
import json
import re
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import apply, declared, doctor, settings_cli  # noqa: E402
from drift_lib.apply import INVALID, value  # noqa: E402

SETTINGS = {
    "gapsIn": {"label": "Gaps between windows", "min": 0, "max": 40, "unit": "px", "limit": [0, 100]},
    "scale": {"label": "Scale", "min": 0.5, "max": 2, "step": 0.25},
    "blur": {"label": "Blur", "options": [{"value": 0, "label": "Off"}, {"value": 2, "label": "Light"}, {"value": 4, "label": "Strong"}]},
    "hideMode": {"label": "Hide", "options": [{"value": "never", "label": "Never"}, {"value": "auto", "label": "Automatically"}]},
    "font": {"label": "Font", "options": "computed"},
    "prefix": {"label": "Prefix", "pattern": "[a-z]*"},
}
DEFAULTS = {"gapsIn": 5, "scale": 1, "blur": 2, "hideMode": "never", "font": "Inter", "prefix": "ab", "free": 3}
PART = {"id": "fixture", "store": "driftFixture", "kind": "page", "name": "Fixture", "what": "x", "settings": SETTINGS}
REG = {"core": {"id": "style", "store": "driftStyle", "kind": "core", "name": "s", "what": "s"}, "parts": [PART]}


def quiet(f, *a, **kw):
    out = io.StringIO()
    with redirect_stdout(out):
        r = f(*a, **kw)
    return r, out.getvalue()


class Limits(unittest.TestCase):
    def setUp(self):
        self.lims = declared.limits(PART)

    def v(self, key, stored):
        return value(self.lims, {key: stored}, DEFAULTS, key)

    def test_a_range_takes_its_limit(self):
        self.assertEqual(self.v("gapsIn", 60), 60, "limit [0, 100] is wider than the slider")
        self.assertEqual(self.v("gapsIn", "12"), 12)
        self.assertIs(self.v("gapsIn", 101), INVALID)
        self.assertIs(self.v("gapsIn", -1), INVALID)
        self.assertIs(self.v("gapsIn", True), INVALID)

    def test_a_fractional_step_keeps_fractions(self):
        self.assertEqual(self.v("scale", 1.25), 1.25)
        self.assertIs(self.v("scale", 3), INVALID)

    def test_options(self):
        self.assertEqual(self.v("blur", 4.0), 4)
        self.assertIs(self.v("blur", 3), INVALID)
        self.assertEqual(self.v("hideMode", "auto"), "auto")
        self.assertIs(self.v("hideMode", "sometimes"), INVALID)
        self.assertEqual(self.v("hideMode", ""), "never", "unset or empty is the default, not invalid")

    def test_computed_options_and_free_keys_take_any_value_of_their_type(self):
        self.assertNotIn("font", self.lims)
        self.assertEqual(self.v("font", "Anything"), "Anything")
        self.assertEqual(self.v("free", 99), 99)

    def test_a_pattern_matches_the_whole_value(self):
        self.assertEqual(self.v("prefix", "abc"), "abc")
        self.assertIs(self.v("prefix", "abc1"), INVALID)

    def test_the_module_limits_win(self):
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            (d / "part.json").write_text(json.dumps(PART))
            (d / "apply.py").write_text("import re\nLIMITS = {'prefix': re.compile(r'^x+$')}\nFILE = 'x'\n")
            mod = apply.load("drift_apply_fixture_test", d / "apply.py")
        self.assertEqual(mod.LIMITS["prefix"].pattern, r"^x+$")
        self.assertIsInstance(mod.LIMITS["gapsIn"], declared.Range)


class Lint(unittest.TestCase):
    def problems(self, settings, defaults=DEFAULTS, **part):
        return declared.declaration_problems(dict(PART, settings=settings, **part), defaults)

    def test_the_fixture_is_clean(self):
        self.assertEqual(self.problems(SETTINGS), [])

    def test_bad_declarations(self):
        cases = {
            "not a key of its defaults.js": {"nope": {"label": "x"}},
            "the default 5 is outside 10..40": {"gapsIn": {"min": 10, "max": 40}},
            "`limit` is [low, high] around min..max": {"gapsIn": {"min": 0, "max": 40, "limit": [0, 20]}},
            "the default 2 is not one of the options": {"blur": {"options": [{"value": 0}, {"value": 4}]}},
            "an option value twice": {"blur": {"options": [{"value": 2}, {"value": 2}]}},
            "another type than the default": {"blur": {"options": [{"value": 2}, {"value": "4"}]}},
            "does not match its pattern": {"prefix": {"pattern": "[0-9]+"}},
            "not a regular expression": {"prefix": {"pattern": "("}},
            "one of `options`, `min` with `max`, or `pattern`": {"gapsIn": {"min": 0}},
            "a range on a key whose default is not a number": {"hideMode": {"min": 0, "max": 1}},
            "unknown fields hint": {"gapsIn": {"min": 0, "max": 40, "hint": "x"}},
            "`unit` on a key whose default is not a number": {"hideMode": {"unit": "px"}},
            "`count` names the entries of a list": {"gapsIn": {"count": "gap"}},
            "`words` is {stored value: text}": {"hideMode": {"words": {"never": ""}}},
            "`limit` and `step` go with `min` and `max`": {"hideMode": {"step": 2}},
        }
        for want, s in cases.items():
            with self.subTest(want):
                self.assertTrue(any(want in p for p in self.problems(s)), self.problems(s))

    def test_a_part_without_a_store(self):
        self.assertIn("the part has no store", self.problems({}, store=None)[0])


class Stored(unittest.TestCase):
    def setUp(self):
        p = mock.patch.object(declared, "read_defaults", lambda path: (DEFAULTS, None))
        p.start()
        self.addCleanup(p.stop)

    def test_every_value_outside_is_named(self):
        store = {"driftFixture": {"gapsIn": 120, "blur": 3, "hideMode": "auto", "font": "Odd", "free": 1}}
        self.assertEqual(declared.stored_problems(store, REG),
                         ["driftFixture.gapsIn: 120 outside 0..100", "driftFixture.blur: 3 not one of 0, 2, 4"])

    def test_doctor_warns_and_rewrites_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            f = Path(tmp) / "settings.json"
            text = json.dumps({"$version": 2, "driftFixture": {"hideMode": "sometimes"}})
            f.write_text(text)
            with mock.patch.object(doctor, "DRIFT_SETTINGS", f), mock.patch.object(doctor, "DRIFT_CONFIG", Path(tmp)), \
                    mock.patch.object(doctor, "known_keys", lambda reg: {"driftFixture": set(DEFAULTS)}):
                _, out = quiet(doctor.check_settings, REG)
            self.assertEqual(f.read_text(), text)
        line = next(l for l in out.splitlines() if "does not offer" in l)
        self.assertTrue(line.startswith("WARN"), line)
        self.assertIn('driftFixture.hideMode: "sometimes" not one of "never", "auto"', line)


class SettingsSet(unittest.TestCase):
    def test_set_refuses_what_the_declaration_does_not_take(self):
        with mock.patch.object(settings_cli, "limits_of", lambda store, reg=None: declared.limits(PART)):
            self.assertEqual(settings_cli.checked("driftFixture", "blur", 4, DEFAULTS), 4)
            with self.assertRaisesRegex(ValueError, re.escape("driftFixture.blur: 3 not one of 0, 2, 4")):
                settings_cli.checked("driftFixture", "blur", 3, DEFAULTS)
            with self.assertRaisesRegex(ValueError, "outside 0..100"):
                settings_cli.checked("driftFixture", "gapsIn", 101, DEFAULTS)


class Repeats(unittest.TestCase):
    """Lint's door: a page that writes a declared label, range or option list again, and a
    surface clamping a declared key with its own numbers or list (a slider that stops at 90 while
    the surface clamps at 100)."""
    S = {"gaps": {"label": "Gaps", "min": 0, "max": 40, "unit": "px"},
         "mode": {"label": "Mode", "options": [{"value": "a", "label": "A"}]},
         "font": {"label": "Font", "options": "computed"}}

    def test_page(self):
        page = ('DriftPage {\n  DriftSlider { page: page; key: "gaps"; text: "Gaps"; minimumLabel: "Off"; maximum: 40 }\n'
                '  DriftSegments {\n    page: page\n    key: "mode"\n    options: [{ value: "a", label: "A" }]\n  }\n'
                '  DriftTiles { page: page; key: "font"; text: ""; options: page.installed([]) }\n'
                '  DriftToggle { page: page; key: "other"; text: "Other" }\n  DriftSlider { key: "gaps"; maximum: 40 } }')
        self.assertEqual([(line, msg.split(";")[0]) for line, msg in declared.page_repeats(page, self.S)],
                         [(2, "gaps: `text` again"), (2, "gaps: `maximum` again"), (6, "mode: `options` again")])

    def test_consumer(self):
        src = ('readonly property var conf: DS.read(DriftSettings.store("driftFixture"), D.defaults)\n'
               'readonly property real gaps: Math.max(0, Math.min(100, conf.gaps))\n'
               'readonly property string mode: ["a", "b"].includes(conf.mode) ? conf.mode : "a"\n'
               'readonly property real other: Math.max(0, conf.other)\n'
               'readonly property real fine: Parts.clamp("driftFixture", "gaps", conf.gaps, 5)\n')
        self.assertEqual([(line, msg.split(";")[0]) for line, msg in declared.consumer_repeats(src, {"driftFixture": self.S})],
                         [(2, "gaps: a clamp of its own"), (3, "mode: a list of its own")])
        self.assertEqual(declared.consumer_repeats(src, {"driftOther": self.S}), [])


REPO = Path(__file__).parents[2]


def declared_values(part, key):
    return [o["value"] for o in json.loads((REPO / "parts" / part / "part.json").read_text())["settings"][key]["options"]]


class Consumers(unittest.TestCase):
    """A consumer that keeps its own table of a declared key's options or range: the same ones."""

    def test_workspace_switch_lua(self):
        lua = (REPO / "hypr/drift/look.lua").read_text()
        table = re.search(r"local workspace_switches = \{\n(.*?)\n\}", lua, re.S).group(1)
        names = re.findall(r"^\t(\w+) = \{", table, re.M)
        self.assertEqual(sorted(names + ["off"]), sorted(declared_values("hypr", "workspaceSwitch")))

    def test_hypr_apply_lists(self):
        spec = importlib.util.spec_from_file_location("drift_apply_hypr_declared", REPO / "parts/hypr/apply.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        self.assertEqual(list(mod.WORKSPACE_SWITCHES), declared_values("hypr", "workspaceSwitch"))
        self.assertEqual(list(mod.LAYOUTS), declared_values("hypr", "layout"))

    def test_motion_styles_and_speed(self):
        js = (REPO / "kit/motion/motion.js").read_text()
        table = re.search(r"var STYLES = \{\n(.*?)\n\};", js, re.S).group(1)
        self.assertEqual(re.findall(r"^    (\w+): \{", table, re.M), declared_values("style", "style"))
        low, high = json.loads((REPO / "parts/style/part.json").read_text())["settings"]["speed"]["limit"]
        self.assertIn(f"Math.min({high / 100:g}, Math.max({low / 100:g}, n / 100))", js)


if __name__ == "__main__":
    unittest.main()
