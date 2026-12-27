"""The step lint: a step whose fn checks and whose first element is no condition
(a number of any size, an expression, a condition on the clock alone) is a fixed wait before a
check; a `[cond, fn]` step, a call that makes a condition and one that checks nothing are not.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import lint  # noqa: E402

STEPS = """run.steps([
    [600, () => {
            run.check("up", shown);
        }],
    [() => shown, () => t.check("up", true)],
    [100, () => t.check("quick", true)],
    [400, () => open()],
    [1500, function () {
            check("late", [1, 2].length === 2);
        }],
    [shot.wait + 20, () => t.check("shot", true)],
    [() => Date.now() - t.mark > 600, () => t.check("clock", true)],
    [() => t.ready && Date.now() - t.mark > 600, () => t.check("ready, then a moment", true)],
    [t.still(() => shown), () => t.check("still", true)],
    [idle, () => t.check("idle", true)]
]);
readonly property var idle: () => !busy

"""


class StepWaits(unittest.TestCase):
    def test_finds_the_fixed_waits_before_a_check(self):
        self.assertEqual(lint.step_waits(STEPS), [(1, "600 ms"), (5, "100 ms"), (7, "1500 ms"), (10, "`shot.wait + 20`"), (11, "a wait on the clock")])

    def test_a_bracket_inside_the_step_does_not_end_it(self):
        self.assertEqual(lint.step_waits("[900, () => { const a = [1]; t.check('x', a[0]); }]"), [(0, "900 ms")])

    def test_a_step_exempt_mark_covers_the_step_below_it(self):
        lines = ["run.steps([", "    // step-exempt: nothing may come in this time", "    [900, () => t.check('none', n === 0)]", "]);"]
        covers, whole, bare = lint.exempt_marks(lines, "step")
        self.assertEqual((covers, whole, bare), ({2: 1}, None, []))
        self.assertEqual([i for i, _ in lint.step_waits("\n".join(lines))], [2])

    def test_a_runner_of_its_own_is_found(self):
        self.assertTrue(lint.STEP_RUNNER.search("const s = t.steps[t.step];"))
        self.assertFalse(lint.STEP_RUNNER.search("run.steps([a, b]);"))

    def test_the_ratchet_names_only_files_that_exist(self):
        root = Path(__file__).parents[2]
        self.assertEqual([k for k in lint.STEP_WAITS_KNOWN if not (root / k).is_file()], [])


if __name__ == "__main__":
    unittest.main()
