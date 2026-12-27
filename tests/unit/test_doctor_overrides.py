"""`drift doctor` warns when a later file of the Hyprland config overrides an option Drift sets.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import doctor  # noqa: E402
from drift_lib.hypr import overridden, running, same  # noqa: E402

STORE = {"driftInput": {"followMouse": 0, "kbLayout": "de"}, "driftHypr": {"gapsIn": 8}}


def fake(answers):
    """`hyprctl -j getoption` as Hyprland answers: its own default for what the test doesn't name."""
    base = {
        "general:gaps_in": {"css": "8 8 8 8"}, "general:gaps_out": {"css": "12 12 12 12"},
        "general:border_size": {"int": 0}, "decoration:rounding": {"int": 14},
        "decoration:blur:enabled": {"bool": True}, "decoration:blur:passes": {"int": 2},
        "animations:enabled": {"bool": True}, "input:kb_layout": {"str": "de"},
        "input:kb_variant": {"str": "[[EMPTY]]"}, "input:kb_model": {"str": "[[EMPTY]]"},
        "input:repeat_delay": {"int": 600}, "input:repeat_rate": {"int": 25},
        "input:follow_mouse": {"int": 0}, "input:accel_profile": {"str": "[[EMPTY]]"},
        "input:sensitivity": {"float": 0.0}, "input:touchpad:natural_scroll": {"int": 1},
        "input:touchpad:tap_to_click": {"bool": True}, "cursor:no_warps": {"int": 0},
    }
    base.update(answers)
    return lambda o: {"option": o, "set": True, **base[o]} if o in base else None


class Overrides(unittest.TestCase):
    def check(self, answers, files=True):
        with tempfile.TemporaryDirectory() as d:
            if files:
                for f, t in doctor.drift_options(STORE, Path(d))[0].items():
                    f.write_text(t)
            out = io.StringIO()
            with redirect_stdout(out):
                doctor.check_option_overrides(STORE, fake(answers), Path(d))
            return out.getvalue()

    def test_equal_options_are_ok(self):
        out = self.check({})
        self.assertIn("ok", out)
        self.assertNotIn("WARN", out)

    def test_differing_option_names_the_drift_key(self):
        out = self.check({"input:follow_mouse": {"int": 1}})
        self.assertIn("WARN", out)
        self.assertIn("input:follow_mouse is 1, Drift's driftInput.followMouse says 0", out)
        self.assertNotIn("gaps_in", out)

    def test_window_corners_come_from_the_corner_rounding(self):
        # drift · Windows READS Appearance's "Corner rounding": doctor expects what apply writes.
        with tempfile.TemporaryDirectory() as d:
            store = {**STORE, "driftStyle": {"cornerRounding": 50, "reduceMotion": True}}
            want = doctor.drift_options(store, Path(d))[1]
        self.assertEqual((want["decoration:rounding"], want["animations:enabled"]), (7, False))

    def test_left_out_option_at_hyprland_value(self):
        # noWarps off is written as nothing; a later `no_warps = true` still overrides the page.
        out = self.check({"cursor:no_warps": {"bool": True}})
        self.assertIn("driftInput.noWarps", out)

    def test_option_drift_leaves_to_the_user(self):
        # No Compose and one layout: Drift writes no kb_options, the user's own is not an override.
        self.assertNotIn("WARN", self.check({"input:kb_options": {"str": "caps:escape"}}))

    def listed(self, answers, files=True):
        with tempfile.TemporaryDirectory() as d:
            if files:
                for f, t in doctor.drift_options(STORE, Path(d))[0].items():
                    f.write_text(t)
            return doctor.overrides_list(STORE, fake(answers), Path(d))

    def test_the_pages_get_the_overridden_row(self):
        # A later gap names the gaps row, with what Hyprland runs, and nothing else.
        self.assertEqual(self.listed({"general:gaps_in": {"css": "20 20 20 20"}}),
                         [{"store": "driftHypr", "key": "gapsIn", "option": "general:gaps_in", "value": "20 20 20 20"}])
        self.assertEqual(self.listed({}), [])

    def test_the_pages_get_nothing_while_the_files_are_old(self):
        self.assertEqual(self.listed({"general:gaps_in": {"css": "20 20 20 20"}}, files=False), [])

    def test_old_files_ask_for_apply(self):
        out = self.check({"input:follow_mouse": {"int": 1}}, files=False)
        self.assertIn("drift apply", out)
        self.assertNotIn("follow_mouse", out)


class Forms(unittest.TestCase):
    def test_hyprland_forms(self):
        self.assertTrue(same(True, running({"int": 1})))
        self.assertTrue(same(0.3, running({"float": 0.300000})))
        self.assertTrue(same(12, running({"css": "12 12 12 12"})))
        self.assertFalse(same(12, running({"css": "12 12 20 12"})))
        self.assertTrue(same("", running({"str": "[[EMPTY]]"})))
        self.assertTrue(same(0, running({"custom": "0xff000000"})))  # a form it doesn't know: not compared

    def test_unknown_option_is_skipped(self):
        self.assertEqual(overridden({"input:follow_mouse": 0, "misc:x": 1}, lambda o: {"int": 0} if o == "input:follow_mouse" else None), [])


if __name__ == "__main__":
    unittest.main()
