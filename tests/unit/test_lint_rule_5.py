"""Rule 5 of "One way each" (bin/drift_lib/lint.py): the focused monitor outside the kit comes
from HyprMonitors, ShowOn or hypr.js `focused`; a default is not written again as a ternary.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import lint  # noqa: E402


class Monitors(unittest.TestCase):
    def hits(self, text):
        return sorted(lint.monitor_hits(text.splitlines()))

    def test_a_name_of_its_own_fails(self):
        self.assertEqual(self.hits("""Item {
    monitorName: () => Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? ""
    const screen = Hyprland.focusedMonitor.name;
    return Quickshell.screens[0]?.name ?? "";
    readonly property var target: Quickshell.screens.find(s => s.name === name) ?? Quickshell.screens[0]
    targets = names.length > 0 ? names : Quickshell.screens.slice(0, 1).map(s => s.name);
}"""), [1, 2, 3, 4, 5])

    def test_the_one_rule_and_screen_objects_pass(self):
        self.assertEqual(self.hits("""Item {
    readonly property string focused: Hypr.focused(Hyprland.focusedMonitor?.name, monitors)
    monitorName: () => monitors.focused || ask.fallbackScreen()
    readonly property var target: Quickshell.screens.find(s => s.name === name) ?? Mon.fallbackScreen(Quickshell.screens)
    readonly property bool active: Hyprland.focusedMonitor === monitor
    // Hyprland.focusedMonitor?.name in a comment
}"""), [])


class HyprTag(unittest.TestCase):
    def test_a_tag_of_its_own_fails(self):
        self.assertEqual(sorted(lint.hypr_tag_hits(["HyprQuery {", '    tag: "osd"', "    what: [\"monitors\"]", "    property string tag: \"\""])), [1])


class DefaultTernary(unittest.TestCase):
    def hits(self, text):
        return [l for l in text.splitlines() if lint.DEFAULT_TERNARY.search(l)]

    def test_a_ternary_default_fails(self):
        self.assertEqual(len(self.hits("""    const low = conf.low > 0 ? conf.low : 20;
    const critical = Math.min(conf.critical > 0 ? conf.critical : 10, low);
    readonly property string mode: conf.mode ? conf.mode : "auto"
    readonly property int gap: conf?.gap !== undefined ? conf?.gap : 4""")), 4)

    def test_a_clamp_or_another_value_passes(self):
        self.assertEqual(self.hits("""    readonly property string size: ["small", "normal"].includes(conf.size) ? conf.size : "normal"
    readonly property var actions: Array.isArray(conf.actions) ? conf.actions : []
    readonly property int low: conf.low > 0 ? conf.low : other
    readonly property int n: Math.max(1, conf.n)"""), [])


if __name__ == "__main__":
    unittest.main()
