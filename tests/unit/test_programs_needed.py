"""`drift doctor` warns about a program missing for a part that is on here: the parts name what they
need in their part.json `needs`; a part switched off, or a bar widget not in the bar, does not count.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
# Named to sort after test_doctor_polkit: that one keeps drift_lib functions from its import, and the
# fresh import here (DRIFT_HOME) would leave it with modules it does not patch.
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

REPO = Path(__file__).parents[2]


class Needs(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-needs-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        (self.home / ".config/drift").mkdir(parents=True)
        old = os.environ.get("DRIFT_HOME")
        self.addCleanup(lambda: os.environ.pop("DRIFT_HOME", None) if old is None else os.environ.__setitem__("DRIFT_HOME", old))
        os.environ["DRIFT_HOME"] = str(self.home)
        sys.path.insert(0, str(REPO / "bin"))
        self.addCleanup(sys.path.remove, str(REPO / "bin"))
        self.forget()
        self.addCleanup(self.forget)
        from drift_lib import common, deps, doctor, registry
        self.common, self.deps, self.doctor, self.reg = common, deps, doctor, registry.registry()
        # Every part counts as installed here; ~/.config/drift/off still switches parts off. Nothing
        # is installed but what a test says. The modules are shared with other tests: put back after.
        self.here = set()
        self.old = {}
        for mod, name, fn in ((registry, "installed_parts", registry.all_parts),
                              (deps, "missing", lambda ids=None, dist=None: [e for e in deps.load()["deps"] if (ids is None or e["id"] in ids) and e["id"] not in self.here]),
                              (deps, "hint", lambda ids: "`drift deps`"),
                              (deps, "outdated", lambda ids=None, run_version=None: [(e, v) for e in deps.load()["deps"] if (ids is None or e["id"] in ids) and (v := self.old.get(e["id"]))]),
                              (deps, "behind_recipe", lambda dist, ids=None, run_version=None: [])):
            self.addCleanup(setattr, mod, name, getattr(mod, name))
            setattr(mod, name, fn)

    def forget(self):
        """drift_lib reads DRIFT_HOME on import: a fresh import here, none left for other tests."""
        for name in [m for m in sys.modules if m.startswith("drift_lib")]:
            del sys.modules[name]

    def run_check(self, store):
        self.common.items.clear()
        out = io.StringIO()
        with redirect_stdout(out):
            self.doctor.check_needs(self.reg, store)
        return [i["text"] for i in self.common.items if i["level"] == "WARN"]

    def test_a_widget_in_the_bar(self):
        self.here = {e["id"] for e in self.deps.load()["deps"]} - {"nethogs"}
        warns = self.run_check({"driftBar": {"rightItems": "networkTraffic,quickSettings"}})
        self.assertEqual(len(warns), 1, warns)
        self.assertIn("nethogs not installed", warns[0])
        self.assertIn("networkTraffic", warns[0])

    def test_a_widget_not_in_the_bar(self):
        self.here = {e["id"] for e in self.deps.load()["deps"]} - {"nethogs"}
        self.assertEqual(self.run_check({"driftBar": {"leftItems": "", "centerItems": "time", "rightItems": "tray"}}), [])

    def test_the_default_layout(self):
        # No driftBar in the store: the bar's defaults.js has Network Traffic in it.
        self.here = {e["id"] for e in self.deps.load()["deps"]} - {"nethogs"}
        self.assertEqual(len(self.run_check({})), 1)

    def test_a_part_switched_off(self):
        self.here = {e["id"] for e in self.deps.load()["deps"]} - {"ffmpegthumbnailer"}
        self.assertEqual(len(self.run_check({})), 1)
        (self.home / ".config/drift/off").write_text("clipboard\n")
        self.assertEqual(self.run_check({}), [])

    def test_a_setting_that_needs_a_program(self):
        # drift · Games needs xembedsniproxy only while it and "Tray icons of Wine apps" are on.
        self.here = {e["id"] for e in self.deps.load()["deps"]} - {"xembedsniproxy"}
        # Game Streaming on, so only the games' program is left out.
        rest = {"driftStreaming": {"enabled": True}}
        for store in (rest, {**rest, "driftGames": {"enabled": False}}, {**rest, "driftGames": {"enabled": True, "wineTray": False}}):
            self.assertEqual(self.run_check(store), [], store)
            self.assertEqual(self.deps.not_needed_here(store), {"xembedsniproxy": ["games"]}, store)
            self.assertNotIn("xembedsniproxy", self.deps.wanted(store))
        on = {**rest, "driftGames": {"enabled": True}}
        warns = self.run_check(on)
        self.assertEqual(len(warns), 1, warns)
        self.assertIn("xembedsniproxy not installed", warns[0])
        self.assertEqual(self.deps.not_needed_here(on), {})
        self.assertIn("xembedsniproxy", self.deps.wanted(on))

    def test_streaming_off_by_default(self):
        self.assertEqual(self.deps.not_needed_here({"driftGames": {"enabled": True}}), {"sunshine": ["streaming"]})
        self.assertNotIn("sunshine", self.deps.not_needed_here({"driftStreaming": {"enabled": True}}))

    def test_the_camera_light_needs_inotifywait(self):
        # kit/services/Privacy.qml follows /dev/video* with it, for the Privacy Indicator.
        self.here = {e["id"] for e in self.deps.load()["deps"]} - {"inotify-tools"}
        warns = self.run_check({"driftBar": {"leftItems": "", "centerItems": "time", "rightItems": "privacyIndicator"}})
        self.assertEqual(len(warns), 1, warns)
        self.assertIn("privacyIndicator", warns[0])

    def test_install_leaves_out_a_switched_off_part(self):
        self.assertNotIn("ffmpegthumbnailer", self.deps.not_needed_here({}))
        (self.home / ".config/drift/off").write_text("clipboard\n")
        skip = self.deps.not_needed_here({})
        self.assertIn("ffmpegthumbnailer", skip)
        # wl-clipboard is other parts' too (launcher, notifications, tools): still needed.
        self.assertNotIn("wl-clipboard", skip)
        self.assertNotIn("quickshell", skip)

    def test_too_old_hypridle_is_named(self):
        # hypridle's missing warning is check_session's, its version is checked here with the rest.
        self.here = {e["id"] for e in self.deps.load()["deps"]}
        self.old = {"hypridle": "0.1.7"}
        warns = self.run_check({})
        self.assertEqual(len(warns), 1, warns)
        self.assertIn("hypridle 0.1.7 is older than the 0.1.8", warns[0])
        self.assertIn("`drift deps`", warns[0])

    def test_everything_installed(self):
        self.here = {e["id"] for e in self.deps.load()["deps"]}
        self.assertEqual(self.run_check({}), [])
        self.assertTrue(any(i["level"] == "ok" and i["text"].startswith("programs:") for i in self.common.items))

    def test_every_part_need_is_an_entry(self):
        have = {e["id"] for e in self.deps.load()["deps"]}
        needed = self.deps.needed_by(self.registry_parts())
        self.assertLessEqual(set(needed), have)
        optional = self.deps.optional_ids()
        self.assertEqual(set(needed), have - optional, "every deps.json entry but the optional ones is needed by a part")
        self.assertFalse(set(needed) & optional, "no part needs an optional entry")
        self.assertFalse(any("parts" in e for e in self.deps.load()["deps"]), "deps.json names no part")

    def test_blueman_is_optional(self):
        """Blueman is never installed by `drift deps` and nothing warns without it."""
        data = self.deps.load()
        self.assertIn("blueman", self.deps.optional_ids(data))
        self.assertNotIn("blueman", self.deps.wanted({}))
        self.here = {e["id"] for e in data["deps"]} - {"blueman"}
        self.assertEqual(self.run_check({}), [])
        self.assertFalse([p["id"] for p in self.registry_parts() if "blueman" in p.get("needs", [])])
        parts = {p["id"]: p for p in self.registry_parts()}
        self.addCleanup(setattr, self.deps, "present", self.deps.present)
        self.deps.present = lambda e: e["id"] != "blueman"
        self.assertEqual(self.deps.would_install(data, parts, {}, "ubuntu"), ([], []))
        row = next(d for d in self.deps.as_json(data, "ubuntu", "x", [], {})["deps"] if d["id"] == "blueman")
        self.assertEqual((row["installed"], row["neededHere"], row["optional"]), (False, False, True))

    def registry_parts(self):
        return [self.reg["core"]] + self.reg["parts"]


if __name__ == "__main__":
    unittest.main()
