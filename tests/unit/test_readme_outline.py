"""Part READMEs follow one outline: the part's name as H1, "Reference for `parts/<id>/`" first,
then only the outline's H2s in order, no paragraph over the cap (`readme_outline_problems` in
bin/drift_lib/lint_docs.py); `drift new` writes a README in it.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import sys
import unittest
from pathlib import Path
from string import Template

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib.lint_docs import OUTLINE, PARA_MAX, readme_outline_problems  # noqa: E402
from drift_lib.registry import all_parts, registry  # noqa: E402

PART = {"id": "probe", "name": "Probe"}
GOOD = "# Probe\n\nReference for `parts/probe/`.\n\nShows a probe.\n\n## Settings\n\nx\n\n### Finer\n\ny\n\n## Tests\n\nz\n"


class Outline(unittest.TestCase):
    def test_a_readme_in_the_outline_passes(self):
        self.assertEqual(readme_outline_problems(PART, GOOD), [])

    def test_the_h1_is_the_parts_name(self):
        self.assertIn("H1", readme_outline_problems(PART, GOOD.replace("# Probe", "# Probe and more", 1))[0])

    def test_the_first_line_is_the_reference(self):
        self.assertIn("Reference for", readme_outline_problems(PART, GOOD.replace("Reference for", "About", 1))[0])

    def test_only_the_outlines_h2s(self):
        self.assertIn("'Other'", readme_outline_problems(PART, GOOD + "\n## Other\n")[0])

    def test_in_the_outlines_order_once_each(self):
        self.assertIn("order", readme_outline_problems(PART, GOOD + "\n## Settings\n")[0])
        self.assertIn("order", readme_outline_problems(PART, GOOD + "\n## Keys\n")[0])

    def test_a_long_paragraph_fails_a_table_and_code_do_not(self):
        long = "word " * (PARA_MAX // 5 + 1)
        self.assertIn("characters", readme_outline_problems(PART, GOOD + "\n" + long + "\n")[0])
        self.assertEqual(readme_outline_problems(PART, GOOD + "\n| " + long + " |\n\n```\n" + long + "\n```\n"), [])

    def test_every_part_readme_follows_it(self):
        for p in all_parts(registry()):
            readme = REPO / "parts" / p["id"] / "README.md"
            with self.subTest(part=p["id"]):
                self.assertEqual(readme_outline_problems(p, readme.read_text()), [])


class Templates(unittest.TestCase):
    def test_drift_new_writes_a_readme_in_the_outline(self):
        values = {"id": "probe", "name": "probe", "human": "Probe", "pid": "driftProbe"}
        for kind in ("widget", "surface"):
            text = Template((REPO / "templates" / kind / "README.md").read_text()).substitute(values)
            with self.subTest(kind=kind):
                self.assertEqual(readme_outline_problems(PART, text), [])
                self.assertEqual([l[3:] for l in text.splitlines() if l.startswith("## ")], list(OUTLINE))

    def test_a_drop_in_has_one_too(self):
        text = (REPO / "templates/drop-in/README.md").read_text()
        self.assertTrue(text.startswith("# Example\n"))
        self.assertTrue(all(l[3:] in OUTLINE for l in text.splitlines() if l.startswith("## ")))

    def test_an_example_has_one_named_like_the_widget(self):
        for d in sorted((REPO / "examples/widgets").iterdir()):
            with self.subTest(example=d.name):
                text = (d / "README.md").read_text()
                self.assertTrue(text.startswith(f"# {json.loads((d / 'widget.json').read_text())['name']}\n"))
                self.assertTrue(all(l[3:] in OUTLINE for l in text.splitlines() if l.startswith("## ")))


if __name__ == "__main__":
    unittest.main()
