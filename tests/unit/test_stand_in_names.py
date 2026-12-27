"""A stand-in for a kit service has no name the real service lacks: a property renamed in
kit/services/Network.qml fails the wifi suite instead of keeping it green.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import testing  # noqa: E402

REPO = Path(__file__).parents[2]


class StandInNames(unittest.TestCase):
    def test_the_wifi_stand_in_matches_the_service(self):
        self.assertEqual(testing.stand_in_strays(REPO / "tests/qml/wifi/Network.qml", REPO / "kit/services/Network.qml"), [])

    def test_a_renamed_property_in_the_service_is_a_stray(self):
        real = (REPO / "kit/services/Network.qml").read_text()
        self.assertIn("property bool wifiEnabled", real)
        with tempfile.TemporaryDirectory() as d:
            for f in (REPO / "kit/services").glob("*.qml"):
                (Path(d) / f.name).write_text(f.read_text())
            (Path(d) / "Network.qml").write_text(real.replace("property bool wifiEnabled", "property bool wifiOn", 1))
            self.assertEqual(testing.stand_in_strays(REPO / "tests/qml/wifi/Network.qml", Path(d) / "Network.qml"), ["wifiEnabled"])

    def test_names_come_from_the_root_type_too_and_the_stand_in_line(self):
        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "Base.qml").write_text("Item {\n    function addRef(m) {\n    }\n}\n")
            (Path(d) / "Real.qml").write_text("Base {\n    readonly property int a: 1\n    signal done(string x)\n}\n")
            stand = Path(d) / "Stand.qml"
            stand.write_text("// Stand-in only: helper\nItem {\n    property int a: 1\n    signal done(string x)\n"
                             "    function addRef(m) {\n    }\n    property var helper\n    property var b\n        property int nested\n}\n")
            self.assertEqual(testing.stand_in_strays(stand, Path(d) / "Real.qml"), ["b"])


if __name__ == "__main__":
    unittest.main()
