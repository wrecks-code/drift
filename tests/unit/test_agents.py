"""The files for coding agents: AGENTS.md and the skill carry the generated command block,
and `drift install` links the skill only into an agent's skills folder that is there already.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]


class Agents(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-agents-test-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        old = os.environ.get("DRIFT_HOME")
        self.addCleanup(lambda: os.environ.pop("DRIFT_HOME", None) if old is None else os.environ.__setitem__("DRIFT_HOME", old))
        os.environ["DRIFT_HOME"] = str(self.home)
        sys.path.insert(0, str(REPO / "bin"))
        self.addCleanup(sys.path.remove, str(REPO / "bin"))
        self.forget()
        self.addCleanup(self.forget)
        from drift_lib import registry
        self.registry = registry

    def forget(self):
        for name in [m for m in sys.modules if m.startswith("drift_lib")]:
            del sys.modules[name]

    def core(self):
        return self.registry.install_map({"id": "core", "kind": "core"})

    def test_no_agent_no_link(self):
        self.assertFalse(any("skills" in h for h in self.core()))

    def test_linked_where_the_folder_is(self):
        (self.home / ".claude/skills").mkdir(parents=True)
        links = self.core()
        self.assertEqual(links.get(".claude/skills/drift"), "skills/drift")
        self.assertNotIn(".codex/skills/drift", links)
        self.assertTrue((REPO / links[".claude/skills/drift"] / "SKILL.md").is_file())

    def test_the_skill_says_what_it_is_for(self):
        text = (REPO / "skills/drift/SKILL.md").read_text()
        head = re.match(r"---\nname: drift\ndescription: (.+)\n---\n", text)
        self.assertTrue(head, "SKILL.md starts with name and description")
        self.assertIn("drift settings set", text)

    def test_both_carry_the_commands(self):
        for f in ("AGENTS.md", "skills/drift/SKILL.md"):
            text = (REPO / f).read_text()
            self.assertIn("drift settings set <store> <key> <value>", text, f)
            self.assertIn("never edit", text.lower(), f)


if __name__ == "__main__":
    unittest.main()
