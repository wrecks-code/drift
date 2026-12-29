"""Which suites the gate runs (`gate_suites` in testing.py), and how a suite's result is read.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import contextlib
import io
import os
import subprocess
import sys
import tempfile
import time
import unittest
from contextlib import contextmanager
from pathlib import Path
from unittest import mock

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import testing  # noqa: E402
from drift_lib.testing import GATE, SUITES, gate_suites  # noqa: E402

REPO = BIN.parent


class UnitPieces(unittest.TestCase):
    def test_the_pieces_are_the_whole_file(self):
        with tempfile.TemporaryDirectory(prefix="drift-pieces-") as tmp:
            Path(tmp, "test_x.py").write_text("import unittest\nclass Base:\n    def test_shared(self): pass\n"
                                              "class A(Base, unittest.TestCase):\n    def test_a(self): pass\n    def test_b(self): self.fail()\n"
                                              "class B(Base, unittest.TestCase):\n    def test_c(self): pass\n")
            ran, codes = [], []
            for k in range(6):
                r = subprocess.run([sys.executable, "-I", "-c", testing.UNIT_PIECE, tmp, "test_x.py", str(k), "6"], capture_output=True, text=True)
                ran += [line.split(")")[0] for line in r.stderr.splitlines() if line.startswith("test_") and " ... " in line]
                codes.append(r.returncode)
        self.assertEqual(sorted(ran), sorted(set(ran)))
        self.assertEqual(len(ran), 5)
        self.assertEqual(codes.count(1), 2, "the failing test, and the piece nothing is left for")

    def test_a_file_that_skips_itself_is_no_failure(self):
        with tempfile.TemporaryDirectory(prefix="drift-pieces-") as tmp:
            Path(tmp, "test_x.py").write_text("import unittest\nraise unittest.SkipTest('no libsoup here')\n")
            runs = [subprocess.run([sys.executable, "-I", "-c", testing.UNIT_PIECE, tmp, "test_x.py", str(k), "3"], capture_output=True, text=True) for k in range(3)]
        self.assertEqual([r.returncode for r in runs], [0, 0, 0])
        self.assertEqual([len(testing.python_skips(r.stderr)) for r in runs], [1, 0, 0])

    def test_the_long_files_are_there(self):
        files = [p.name for p in (REPO / "tests/unit").glob("test_*.py")]
        self.assertLessEqual(set(testing.UNIT_PIECES), set(files))
        self.assertEqual(sorted({f for f, _, _ in testing.unit_jobs(files)}), sorted(files))


class Memory(unittest.TestCase):
    def test_a_suite_waits_for_memory_only_beside_another(self):
        gb = 2 ** 30
        with mock.patch.object(testing, "memory", lambda: (3 * gb, 32 * gb)):
            self.assertTrue(testing.memory_short())
            with mock.patch.dict(os.environ, {"DRIFT_TEST_FREE_GB": "2"}):
                self.assertFalse(testing.memory_short())
        with mock.patch.object(testing, "memory", lambda: (3 * gb, 8 * gb)):
            self.assertFalse(testing.memory_short(), "a small machine: a quarter of it")
        order = []
        with mock.patch.dict(testing.SUITES, {n: (lambda n=n: (order.append(n), time.sleep(0.2), order.append(n))) for n in ("one", "two")}), \
                mock.patch.object(testing, "memory_short", lambda: True), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(testing.run_parallel(["one", "two"]), [])
        self.assertEqual(order, ["one", "one", "two", "two"])


class Gate(unittest.TestCase):
    def test_docs_run_lint_only(self):
        self.assertEqual(gate_suites(["docs/PROCESS.md", "parts/time/README.md", ".github/workflows/test.yml"]), [])

    def test_code_runs_the_quick_ones(self):
        for path in ("kit/qs/Appear.qml", "parts/time/Widget.qml", "bin/drift_lib/testing.py", "somewhere/new.txt"):
            self.assertEqual(set(gate_suites(["docs/a.md", path])), set(GATE), path)
        self.assertEqual(set(gate_suites(["surfaces/dock/Dock.qml"])), {*GATE, "dock"})

    def test_what_could_cost_the_desktop_runs_its_long_tests(self):
        for path in ("hypr/drift/init.lua", "session/x", "bin/drift-session", "bin/drift-lock", "bin/drift_lib/update.py", "bin/drift_lib/migrate.py", "deps.json"):
            self.assertLessEqual({"unit", "selftest", "shells"}, set(gate_suites([path])), path)

    def test_other_migrations_are_careful(self):
        has = {"old": '{"migrations": [1]}', "new": '{"migrations": [1, 2]}'}
        with mock.patch.object(testing, "git_out", lambda _, what: has[what.split(":")[0]]):
            self.assertEqual(testing.risky_files(["parts/time/part.json", "parts/time/Widget.qml"], "old", "new"), ["parts/time/part.json"])
            self.assertEqual(testing.risky_files(["parts/time/part.json"], "old", "old"), [])
        self.assertIn("selftest", gate_suites(["parts/time/part.json"], risky=True))

    def test_every_name_is_there(self):
        self.assertLessEqual({*GATE, *testing.GATE_OWN}, set(SUITES))
        for path in (*testing.CAREFUL, *testing.LINT_ONLY):
            self.assertTrue((REPO / path).exists(), path)


class Reports:
    """testing.report captured: [(level, text)]."""
    def setUp(self):
        self.got = []
        patcher = mock.patch.object(testing, "report", lambda level, text: self.got.append((level, text)))
        patcher.start()
        self.addCleanup(patcher.stop)

    def levels(self):
        return [level for level, _ in self.got]


@contextmanager
def no_home(*args, **kw):
    """temp_home without its stubs and compositor: a bare folder as HOME."""
    with tempfile.TemporaryDirectory() as home:
        yield [f"HOME={home}"]


class HeadlessResult(Reports, unittest.TestCase):
    def test_passed_checks_are_ok(self):
        testing.headless_result("suite (what)", "DRIFT-TEST RESULT pass=3 fail=0\n")
        self.assertEqual(self.got, [("ok", "suite (what): 3 passed")])

    def test_a_shell_that_quits_before_its_first_check_fails(self):
        testing.headless_result("suite (what)", "DRIFT-TEST RESULT pass=0 fail=0\n")
        self.assertEqual(self.levels(), ["FAIL"])
        self.assertIn("no check ran", self.got[0][1])

    def test_no_result_or_a_failed_check_fails(self):
        testing.headless_result("suite", "qs: crashed\n")
        testing.headless_result("suite", "DRIFT-TEST FAIL x\nDRIFT-TEST RESULT pass=3 fail=1\n")
        self.assertEqual(self.levels(), ["FAIL", "FAIL"])

    def test_a_runtime_error_fails_a_passing_run(self):
        for line in ("qml: TypeError: Cannot read property 'x' of undefined", "file.qml:3: ReferenceError: y is not defined",
                     "Unable to assign [undefined] to int", "Foo is not a type"):
            self.got.clear()
            testing.headless_result("suite (what)", f"{line}\nDRIFT-TEST RESULT pass=3 fail=0\n")
            self.assertEqual(self.levels(), ["FAIL"], line)
            self.assertIn("runtime errors", self.got[0][1])

    def test_a_missing_daemon_is_no_error(self):
        testing.headless_result("suite", " ERROR quickshell.service.pipewire.loop: Failed to connect pipewire context. Errno: 112\n"
                                         "DRIFT-TEST RESULT pass=3 fail=0\n")
        self.assertEqual(self.levels(), ["ok"])

    def test_every_runner_reads_runtime_errors(self):
        """The runners that once read no runtime errors: a TypeError fails each."""
        out = "qml: TypeError: oops\nDRIFT-TEST RESULT pass=3 fail=0\n"
        with mock.patch.object(testing, "run", return_value=(0, out)), mock.patch.object(testing, "temp_home", no_home), \
                mock.patch.object(testing, "registry", return_value={}), mock.patch.object(testing, "all_parts", return_value=[]):
            for name in ("services", "settings", "barnarrow"):
                self.got.clear()
                testing.SUITES[name]()
                self.assertEqual(self.levels(), ["FAIL"], name)


class Skips(Reports, unittest.TestCase):
    def test_a_python_skip_names_the_test_and_its_reason(self):
        out = ("test_a (test_hypr.Binds.test_a)\nDocstring. ... skipped 'no lua here'\n"
               "test_b (test_hypr.Binds.test_b) ... skipped 'no lua here'\n"
               "test_c (test_hypr.Binds.test_c) ... ok\n\nOK (skipped=2)\n")
        self.assertEqual(testing.python_skips(out), [("test_a", "no lua here"), ("test_b", "no lua here")])

    def test_skips_are_a_warn(self):
        testing.skip_warning("python unit tests", [("test_hypr.py", "no lua here")] * 3 + [("test_hyprquery.py", "needs qs")])
        self.assertEqual(self.levels(), ["WARN"])
        self.assertIn("4 skipped", self.got[0][1])
        self.assertIn("no lua here: test_hypr.py ×3", self.got[0][1])
        self.assertIn("needs qs: test_hyprquery.py", self.got[0][1])
        self.got.clear()
        testing.skip_warning("python unit tests", [])
        self.assertEqual(self.got, [])

    def test_a_node_skip_names_the_test(self):
        m = testing.NODE_SKIP.match("﹣ Launch.app starts a process (0.1ms) # needs a systemd user manager")
        self.assertEqual(m.groups(), ("Launch.app starts a process", "needs a systemd user manager"))

    def test_a_missing_test_tool_is_a_warn(self):
        """`drift test` without lua says so before it runs."""
        from drift_lib import deps
        with mock.patch.object(deps, "present", lambda e: e["id"] != "lua"):
            testing.test_tools()
        self.assertEqual(self.levels(), ["WARN"])
        self.assertIn("lua", self.got[0][1])

    def test_the_test_tools_are_one_group(self):
        from drift_lib import deps
        group = {e["id"] for e in deps.load()["deps"] if e.get("group") == "test"}
        self.assertEqual(group, {"sway", "lua", "qmlformat", "qsb", "node", "dbus-run-session", "shellcheck"})


if __name__ == "__main__":
    unittest.main()
