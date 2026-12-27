"""Helpers read settings, log and are checked one way: drift_lib.helpers.log and drift_log
(bin/drift_lib/log.sh) write one line form, and `drift lint` (lint_helpers) fails on a raw read of
settings.json, a log of a helper's own and a shellcheck finding.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import common  # noqa: E402
from drift_lib.lint_helpers import lint_helpers  # noqa: E402


class LogForm(unittest.TestCase):
    def test_python(self):
        r = subprocess.run([sys.executable, "-c", "import sys; sys.path.insert(0, sys.argv[1]); from functools import partial; "
                            "from drift_lib.helpers import log; log = partial(log, 'drift-x'); log('a', 3)", str(REPO / "bin")],
                           capture_output=True, text=True, timeout=20)
        self.assertEqual((r.stdout, r.stderr), ("", "drift-x: a 3\n"))

    def shell(self, journal):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            (tmp / "systemd-cat").write_text('#!/bin/sh\necho "$* | $(cat)" >>"$CALLS"\n')
            (tmp / "systemd-cat").chmod(0o755)
            err = tmp / "err"
            err.touch()
            env = {**os.environ, "PATH": f"{tmp}:{os.environ['PATH']}", "CALLS": str(tmp / "calls")}
            env.pop("JOURNAL_STREAM", None)
            if journal:  # stderr is the journal's stream, as in a unit
                st = os.stat(err)
                env["JOURNAL_STREAM"] = f"{st.st_dev}:{st.st_ino}"
            with open(err, "w") as fh:
                subprocess.run(["bash", "-c", '. "$1"; drift_log drift-y "it broke" warning', "x", str(REPO / "bin/drift_lib/log.sh")],
                               env=env, stderr=fh, timeout=20, check=True)
            calls = (tmp / "calls").read_text() if (tmp / "calls").exists() else ""
            return err.read_text(), calls

    def test_shell_outside_a_unit_also_writes_the_journal(self):
        self.assertEqual(self.shell(False), ("drift-y: it broke\n", "-t drift-y -p warning | drift-y: it broke\n"))

    def test_shell_in_a_unit_writes_stderr_only(self):
        self.assertEqual(self.shell(True), ("drift-y: it broke\n", ""))


class Lint(unittest.TestCase):
    def fails(self, files):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            paths = []
            for name, text in files.items():
                p = root / name
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_text(text)
                paths.append(p)
            common.items.clear()
            with redirect_stdout(io.StringIO()):
                lint_helpers(paths, lambda f: f.read_text(), root)
            return [i["text"] for i in common.items if i["level"] == "FAIL"]

    def test_clean_helpers_pass(self):
        self.assertEqual(self.fails({
            "bin/drift-ok": "#!/usr/bin/python3\nfrom drift_lib.settings import conf\nprint(conf('driftX'))\n",
            "bin/drift-sh": '#!/usr/bin/env bash\nset -u\necho "${1:-ok}"\n',
            # bin/drift_lib/ is the settings layer itself.
            "bin/drift_lib/settings.py": "import json\nstore = json.loads(SETTINGS.read_text())\n",
        }), [])

    def test_a_raw_read_and_an_own_log_fail(self):
        fails = self.fails({"bin/drift-raw": '#!/usr/bin/python3\nimport json\n\n\ndef log(*a):\n    print(*a)\n\n\n'
                                              'store = json.loads((CONFIG / "settings.json").read_text())\n'})
        self.assertEqual(len(fails), 2, fails)
        self.assertIn("bin/drift-raw:9: reads settings.json itself", fails[1])
        self.assertIn("bin/drift-raw:5: a log() of its own", fails[0])

    def test_a_shell_logger_fails(self):
        fails = self.fails({"parts/x/drift-x": '#!/bin/sh\nlogger -t drift-x -- "hi"\n'})
        self.assertTrue(any("parts/x/drift-x:2: logs through logger itself" in f for f in fails), fails)

    @unittest.skipUnless(shutil.which("shellcheck"), "shellcheck is not installed")
    def test_a_shellcheck_finding_fails(self):
        fails = self.fails({"bin/drift-q": '#!/usr/bin/env bash\nrm $1\n'})
        self.assertTrue(any(f.startswith("shellcheck: bin/drift-q:2:") and "SC2086" in f for f in fails), fails)


if __name__ == "__main__":
    unittest.main()
