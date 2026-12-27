"""`drift deps --build <id>`: a pinned recipe, shown, asked for once, run in a build folder
of Drift's own that is gone afterwards, its version checked. Run against a fake deps.json whose
recipes need no network and no sudo.
Run: python3 -m unittest tests.unit.test_deps_build"""
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import deps  # noqa: E402


class Build(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix="drift-build-"))
        self.bin = self.dir / "bin"
        self.bin.mkdir()
        tool = self.bin / "faketool"
        data = {"deps": [
            {"id": "faketool", "what": "a test program", "without": "nothing", "arch": None, "ubuntu": None,
             "source": "faketool", "check": {"command": "faketool"},
             "minVersion": {"argv": [str(tool), "--version"], "min": "1.0"}},
            {"id": "broken", "what": "a test program", "without": "nothing", "arch": None, "ubuntu": None,
             "source": "broken", "check": {"command": "no-such-program"}},
            {"id": "packaged", "what": "a test program", "without": "nothing", "arch": "packaged", "ubuntu": "packaged",
             "source": "broken", "check": {"command": "packaged"}},
        ], "sources": {
            "faketool": {"title": "faketool (a script)", "version": "{v}", "needs": [], "steps": [
                'echo "built in $tmp" > "$tmp/out"',
                f'printf \'#!/bin/sh\\necho faketool {{version}}\\n\' > {tool} && chmod +x {tool}',
                f'cp "$tmp/out" {self.dir}/seen']},
            "broken": {"title": "broken", "needs": [], "steps": ["touch \"$tmp/a\"", "echo first; false", "echo never"]},
        }}
        self.data = data
        self.os_release = self.dir / "os-release"
        self.os_release.write_text('ID=ubuntu\nPRETTY_NAME="Ubuntu 26.04"\n')
        self.patches = [mock.patch.object(deps, "DRIFT_CACHE", self.dir / "cache"),
                        mock.patch.object(deps, "LIVE", True),
                        mock.patch.dict(os.environ, {"DRIFT_OS_RELEASE": str(self.os_release),
                                                     "PATH": f"{self.bin}:{os.environ['PATH']}"})]
        for p in self.patches:
            p.start()

    def tearDown(self):
        for p in self.patches:
            p.stop()

    def build(self, dep_id, version="1.2.0", **kw):
        src = json.loads(json.dumps(self.data).replace("{v}", version))
        out = io.StringIO()
        with mock.patch.object(deps, "load", lambda: src), redirect_stdout(out):
            code = deps.build_cmd(dep_id, **kw)
        return code, out.getvalue()

    def test_dry_run_prints_the_pinned_steps_and_runs_nothing(self):
        code, out = self.build("faketool", dry_run=True)
        self.assertEqual(code, 0)
        self.assertIn("echo faketool 1.2.0", out)
        self.assertNotIn("mktemp", out)
        self.assertFalse((self.dir / "seen").exists())

    def test_a_build_runs_the_steps_removes_its_folder_and_checks_the_version(self):
        code, out = self.build("faketool", yes=True)
        self.assertEqual(code, 0, out)
        self.assertIn(str(self.dir / "cache/build/faketool"), (self.dir / "seen").read_text())
        self.assertFalse((self.dir / "cache/build/faketool").exists(), "the build folder is gone")
        self.assertIn("faketool 1.2.0 installed", out)

    def test_a_version_below_the_pin_fails(self):
        src = json.loads(json.dumps(self.data).replace("{v}", "1.2.0"))
        src["sources"]["faketool"]["steps"][1] = src["sources"]["faketool"]["steps"][1].replace("{version}", "1.1.0")
        out = io.StringIO()
        with mock.patch.object(deps, "load", lambda: src), redirect_stdout(out):
            code = deps.build_cmd("faketool", yes=True)
        self.assertEqual(code, 1)
        self.assertIn("says 1.1.0, the recipe pins 1.2.0", out.getvalue())

    def test_a_failing_step_stops_with_its_output(self):
        code, out = self.build("broken", yes=True)
        self.assertEqual(code, 1)
        self.assertIn("step 2 of 3 ended with 1: echo first; false", out)
        self.assertIn("    first", out)
        ran = out.split("removed afterwards")[1]
        self.assertNotIn("$ echo never", ran, "nothing after the failing step")
        self.assertFalse((self.dir / "cache/build/broken").exists(), "gone after a failure too")

    def test_it_asks_once_and_a_no_runs_nothing(self):
        asked = []
        code, out = self.build("faketool", ask=lambda q: asked.append(q) or "n", tty=True)
        self.assertEqual((code, len(asked)), (1, 1))
        self.assertFalse((self.dir / "seen").exists())

    def test_without_a_terminal_it_needs_yes(self):
        code, out = self.build("faketool", tty=False)
        self.assertEqual(code, 1)
        self.assertIn("--yes", out)

    def test_a_sandbox_only_prints(self):
        with mock.patch.object(deps, "LIVE", False):
            code, out = self.build("faketool", yes=True)
        self.assertEqual(code, 0)
        self.assertIn("sandbox", out)
        self.assertFalse((self.dir / "seen").exists())

    def test_what_it_does_not_build(self):
        self.assertIn("has a package here", self.build("packaged", yes=True)[1])
        self.assertIn("not in deps.json", self.build("nothing", yes=True)[1])


class Recipes(unittest.TestCase):
    def test_the_hand_path_makes_its_own_build_folder(self):
        data = deps.load()
        e = next(x for x in data["deps"] if x.get("source") == "awww")
        lines = deps.recipe(e, data["sources"], "ubuntu")
        steps = [l for l in lines if l.startswith("    $ ")]
        self.assertEqual(steps[0], "    $ tmp=$(mktemp -d)")

    def test_no_recipe_makes_a_folder_of_its_own(self):
        for sid, s in deps.load()["sources"].items():
            self.assertFalse(any("mktemp" in st for st in s["steps"]), sid)


if __name__ == "__main__":
    unittest.main()
