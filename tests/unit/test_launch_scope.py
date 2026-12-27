"""Programs for the user start in their own scope: `Launch.app()` (kit/launch) puts them in an
`app-drift-*.scope`; a plain `Quickshell.execDetached` stays in the surface's cgroup, so a restart of
the surface ends it and `drift update` waits for it. Every `execDetached` in the product's QML must
run a short helper from the list below, or be one of the places that wrap a program in its own
scope themselves.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
CALL = re.compile(r"Quickshell\.execDetached\((.*)$", re.M)
# The program each allowed call starts, as its text begins.
HELPERS = (
    '["rm", ',
    '["qs", ',
    'Notify.args(',  # Drift's own notification (kit/qs/notify.js)
    '["hyprctl", ',
    '[drift, "settings", "keep", ',  # DriftSettings: keeps a version of settings.json
    '[drift, "settings", "stamp"]',  # DriftSettings: dates the keys it changed
    '[tool, verdict]',  # drift-displays answering its own running try
    'command(["try", ',  # drift-displays' try, in its own scope (launch.js)
    'command(["profile", ',  # drift-displays switching profiles, the same countdown in its own scope
    '[tool, "save"]',  # drift-displays saving a display profile (changes nothing on screen)
    '[tool, "forget", ',  # drift-displays removing one
    '[tool, "clear", ',  # drift-task forgetting a finished task
)
# Calls whose argument is a command handed in; what they run is checked where they are used.
PASS_THROUGH = {
    "parts/keyboardLayout/Layouts.qml": "cmd)",  # run: only hyprctl switchxkblayout
}


def calls():
    for path in sorted(ROOT.glob("*/**/*.qml")):
        rel = path.relative_to(ROOT).as_posix()
        if rel.startswith(("tests/", ".claude/", "templates/")):
            continue
        for m in CALL.finditer(path.read_text()):
            yield rel, m.group(1).strip()


class UserPrograms(unittest.TestCase):
    def test_every_detached_program_is_a_helper(self):
        found = list(calls())
        self.assertTrue(found, "no execDetached found: the pattern is broken")
        wrong = [f"{rel}: {arg}" for rel, arg in found
                 if not arg.startswith(HELPERS) and PASS_THROUGH.get(rel) != arg]
        self.assertEqual(wrong, [], "start programs for the user with Launch.app() (kit/launch)")

    def test_the_keyboard_layout_runs_only_hyprctl(self):
        text = (ROOT / "parts/keyboardLayout/Layouts.qml").read_text()
        self.assertEqual(re.findall(r"\brun\(\[\"(\w+)\"", text), ["hyprctl"])

    def test_the_bar_no_longer_keeps_sh(self):
        # Nothing in the bar starts `sh` detached any more: a calendar app through `sh -c` was
        # kept as the bar's own and died with it.
        import json
        helpers = json.loads((ROOT / "parts/bar/part.json").read_text())["helpers"]
        self.assertNotIn("sh", helpers)


if __name__ == "__main__":
    unittest.main()
