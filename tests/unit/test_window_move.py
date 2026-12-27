"""Hyprland 0.56's Lua `hl.dsp.window.move({ workspace = … })` reads `follow` (`follow = false`
moves silently) and ignores `silent`: a move with `silent = true` takes the view along."""
import re
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
FOLDERS = ("hypr", "surfaces", "parts", "kit", "templates")


class WindowMoveTest(unittest.TestCase):
    def test_no_window_move_passes_silent(self):
        found = []
        for folder in FOLDERS:
            for f in sorted((REPO / folder).rglob("*")):
                if f.suffix not in (".lua", ".qml", ".js") or not f.is_file():
                    continue
                for m in re.finditer(r"window\.move\(\{[^}]*\bsilent\s*=", f.read_text(errors="replace")):
                    line = f.read_text(errors="replace").count("\n", 0, m.start()) + 1
                    found.append(f"{f.relative_to(REPO)}:{line}")
        self.assertEqual(found, [], "use follow = false: Hyprland ignores silent")


if __name__ == "__main__":
    unittest.main()
