"""tests/install/run.py, the install proof in containers: what it takes from the README, what of
doctor's words it sets aside, and what it accepts as left after an uninstall. No container here.
Run: python3 -m unittest tests.unit.test_install_proof"""
import importlib.util
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
spec = importlib.util.spec_from_file_location("install_proof", REPO / "tests/install/run.py")
proof = importlib.util.module_from_spec(spec)
spec.loader.exec_module(proof)


class Readme(unittest.TestCase):
    def test_this_repos_readme_can_be_followed(self):
        readme = (REPO / "README.md").read_text()
        for distro, manager in (("arch", "pacman"), ("ubuntu", "apt-get")):
            commands = proof.commands_for(readme, distro)
            order = [next(i for i, c in enumerate(commands) if what in c) for what in (manager, "git clone", "drift install", "drift setup")]
            self.assertEqual(order, sorted(order), commands)
        self.assertFalse(any("apt-get" in c for c in proof.commands_for(readme, "arch")))

    def test_comments_go_and_other_sections_stay_out(self):
        text = "## Installation\n\nOn Arch:\n\n```sh\na  # why\n```\n\nThen:\n\n```sh\n# only words\nb\n```\n\n## Every day\n\n```sh\nc\n```\n"
        self.assertEqual(proof.commands_for(text, "arch"), ["a", "b"])
        self.assertEqual(proof.commands_for(text, "ubuntu"), ["b"])


class Doctor(unittest.TestCase):
    def test_only_named_lines_are_set_aside(self):
        problems = [{"level": "WARN", "text": "hyprctl not reachable (not in a Hyprland session?)"},
                    {"level": "FAIL", "text": "drift-bar.service: qs not found where systemd looks (/usr/bin), the unit can't start (`drift deps`)"},
                    {"level": "FAIL", "text": "drift-idle.service: hypridle not found where systemd looks (/usr/bin), the unit can't start"}]
        keep, aside = proof.set_aside(problems, proof.CONTAINER + proof.skipped_rules(["quickshell"]))
        self.assertEqual([p["text"][:10] for p in keep], ["drift-idle"])
        self.assertEqual(len(aside), 2)
        keep, _ = proof.set_aside(problems, proof.CONTAINER)
        self.assertEqual(len(keep), 2, "a build that ran explains nothing")


class Home(unittest.TestCase):
    def test_what_is_left_needs_a_reason(self):
        bad, known = proof.leftovers({".bashrc": "1", "notes": "2"}, {".bashrc": "9", ".config/drift/x": "3", ".local/share/drift-backups/before-drift": "4"})
        self.assertEqual(bad, [".bashrc (changed)", ".config/drift/x", "notes (gone)"])
        self.assertEqual([p for ps in known.values() for p in ps], [".local/share/drift-backups/before-drift"])


if __name__ == "__main__":
    unittest.main()
