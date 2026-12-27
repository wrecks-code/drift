"""Every kit Overlay has an owner that holds its contract: an owner without windowOn() broke
Overlay's `visible` binding, and a PanelWindow whose binding fails is visible: the bar's Wi-Fi and
Bluetooth prompts mapped an empty fullscreen layer on every monitor all the time.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
CONTRACT = ("mapped", "shown", "screenName", "windowOn", "close", "finish")


def root_type(path):
    """The type a QML file's root object is (`SurfaceState`, `PromptQueue`, `Item` …)."""
    text = re.sub(r"//.*", "", path.read_text())
    m = re.search(r"^([A-Z]\w*)\s*\{", text, re.M)
    return m.group(1) if m else None


def find_type(name, near):
    """The file of QML type `name`, next to `near` or in kit/qs."""
    for d in (near.parent, ROOT / "kit/qs"):
        if (d / f"{name}.qml").is_file():
            return d / f"{name}.qml"
    return None


def members(path):
    """What a QML type and the types it is built on declare (properties, aliases, functions)."""
    found, seen = set(), set()
    while path and path not in seen:
        seen.add(path)
        text = path.read_text()
        found |= set(re.findall(r"^\s*(?:readonly\s+)?(?:required\s+)?property\s+\S+\s+(\w+)", text, re.M))
        found |= set(re.findall(r"^\s*function\s+(\w+)\s*\(", text, re.M))
        base = root_type(path)
        path = find_type(base, path) if base else None
    return found


class OverlayOwners(unittest.TestCase):
    def test_every_overlay_owner_holds_the_contract(self):
        uses = 0
        for f in [*ROOT.glob("surfaces/*/*.qml"), *ROOT.glob("parts/*/*.qml"), *ROOT.glob("templates/surface/qs/*.qml")]:
            # The surface template names its state ${Name}State, rendered from State.qml beside it.
            text = f.read_text().replace("${Name}", "")
            for block in re.finditer(r"\bOverlay\s*\{(.*?)\n\s*owner:\s*([\w.]+)", text, re.S):
                uses += 1
                owner = block.group(2).split(".")[-1]
                decl = re.search(r"^\s*([A-Z]\w*)\s*\{\s*\n\s*id:\s*" + re.escape(owner) + r"\b", text, re.M)
                with self.subTest(file=str(f.relative_to(ROOT)), owner=owner):
                    self.assertIsNotNone(decl, "the owner's declaration is not in the same file")
                    typ = find_type(decl.group(1), f)
                    self.assertIsNotNone(typ, f"no file for type {decl.group(1)}")
                    missing = [m for m in CONTRACT if m not in members(typ)]
                    self.assertEqual(missing, [], f"{decl.group(1)} lacks Overlay's owner contract")
        self.assertGreaterEqual(uses, 5, "fewer Overlay users than expected: the pattern no longer finds them")


if __name__ == "__main__":
    unittest.main()
