"""A surface reads a setting as `Config.conf.<key>`: a Config.qml line that only renames a
key fails lint, a derived value does not.
Run: python3 -m unittest tests.unit.test_lint_config_alias"""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import lint  # noqa: E402


class ConfigAlias(unittest.TestCase):
    def test_a_second_name_is_a_hit(self):
        text = """Singleton {
    readonly property var conf: DS.read(DriftSettings.store("x"), D.defaults)
    readonly property bool landingOn: landingConf.showOnEmpty
    property string scope: conf.scope // the windows it lists
    readonly property real scale: S.step(conf.size)
    readonly property int windows: conf.windows ? 4 : 0
}"""
        self.assertEqual(lint.config_alias_hits(text), [(3, "landingOn", "landingConf", "showOnEmpty"), (4, "scope", "conf", "scope")])


if __name__ == "__main__":
    unittest.main()
