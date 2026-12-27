"""The generated parts of the docs (bin/drift_lib/docs.py): `drift lint` holds the Commands block
and docs/INSTALL.md's units to the code. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import ast
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import docs  # noqa: E402
from drift_lib.registry import registry  # noqa: E402


class Generated(unittest.TestCase):
    def test_repo_docs_match_the_code(self):
        self.assertEqual(docs.docs_problems(registry()), [])

    def test_commands_block_is_the_usage_text(self):
        usage = ast.get_docstring(ast.parse((REPO / "bin/drift").read_text()))
        block = docs.commands_block()
        for line in ("drift theme", "drift heal [--failed unit]", "drift settings keep [text]", "drift settings prune [--dry-run]"):
            self.assertIn(line, block)
        self.assertIn("Exit codes", block)
        self.assertTrue(block.startswith("```text\ndrift new widget"), block[:40])
        self.assertNotIn("The repo is the source", block, "the intro of the usage text stays out")
        self.assertIn("--force runs it anyway", block)
        self.assertEqual(block.count("\n") - 1, len(usage.splitlines()) - next(i for i, x in enumerate(usage.splitlines()) if x.startswith("  drift ")))

    def test_units_are_the_login_services(self):
        reg = registry()
        units = docs.session_units(reg)
        self.assertIn("drift-bar", units)
        self.assertIn("cliphist", units)
        self.assertNotIn("drift-settings", units, "on demand: never enabled")
        self.assertEqual(len(units), len(set(units)))

    def test_a_stale_block_fails(self):
        reg = registry()
        with tempfile.TemporaryDirectory() as d:
            page = Path(d) / "INSTALL.md"
            byhand = f"{docs.BYHAND[0]}\n{docs.byhand_sentence()}\n{docs.BYHAND[1]}\n"
            page.write_text(f"{docs.UNITS[0]}\nold\n{docs.UNITS[1]}\n\n{byhand}")
            old = docs.INSTALLDOC
            docs.INSTALLDOC = page
            try:
                problems = [p for f, p in docs.docs_problems(reg) if f == page]
                self.assertEqual(len(problems), 1, problems)
                page.write_text(f"{docs.UNITS[0]}\n{docs.units_block(reg)}\n{docs.UNITS[1]}\n\n{byhand}")
                self.assertEqual([p for f, p in docs.docs_problems(reg) if f == page], [])
            finally:
                docs.INSTALLDOC = old


if __name__ == "__main__":
    unittest.main()
