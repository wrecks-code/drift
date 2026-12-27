"""One icon theme for every Quickshell unit, the portal configuration, doctor's portal and
drop-in checks, minVersion in deps.json.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import common, deps, doctor, install, lint  # noqa: E402


def out(fn, *a, **kw):
    buf = io.StringIO()
    with redirect_stdout(buf):
        fn(*a, **kw)
    return buf.getvalue()


class IconTheme(unittest.TestCase):
    def test_every_quickshell_unit_sets_the_one_theme(self):
        units = [u for u in (ROOT / "systemd").glob("*.service") if "ExecStart=qs " in u.read_text()]
        self.assertGreaterEqual(len(units), 11)
        for u in units:
            self.assertIn(lint.ICON_THEME, u.read_text(), u.name)

    def test_lint_names_a_unit_without_it(self):
        with tempfile.TemporaryDirectory() as d:
            u = Path(d) / "drift-x.service"
            u.write_text("[Service]\nExecStart=qs -c x\n")
            with mock.patch.object(common, "fails", 0):
                self.assertIn("QS_ICON_THEME", out(lint.icon_theme_problem, u))
            u.write_text("[Service]\n" + lint.ICON_THEME + "\nExecStart=qs -c x\n")
            self.assertEqual(out(lint.icon_theme_problem, u), "")


class Portals(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        for p in (mock.patch.object(install, "HOME", self.home),
                  mock.patch.object(install, "home_path", lambda rel: self.home / rel)):
            p.start()
            self.addCleanup(p.stop)
        self.conf = self.home / install.PORTALS_DIR / "hyprland-portals.conf"

    def test_written_where_there_is_none(self):
        out(install.write_portals)
        self.assertIn("Secret=gnome-keyring", self.conf.read_text())

    def test_a_configuration_of_the_user_stays(self):
        self.conf.parent.mkdir(parents=True)
        (self.conf.parent / "portals.conf").write_text("[preferred]\ndefault=gtk\n")
        out(install.write_portals)
        self.assertFalse(self.conf.exists())

    def test_doctor_names_a_missing_portal_and_config(self):
        text = out(doctor.check_portals, names={"org.freedesktop.secrets"}, folder=self.home / "none")
        self.assertIn("xdg-desktop-portal-hyprland", text)
        self.assertIn("xdg-desktop-portal-gtk", text)
        self.assertNotIn("secret service", text)
        self.assertIn("no portal configuration", text)

    def test_doctor_warns_on_a_locked_keyring_after_a_minute(self):
        self.assertIn("keyring is locked", out(doctor.check_keyring, locked=True, age=120))
        self.assertNotIn("locked", out(doctor.check_keyring, locked=True, age=10))
        self.assertIn("unlocked", out(doctor.check_keyring, locked=False, age=120))

    def test_keyring_locked_reads_the_property(self):
        names = {"org.freedesktop.secrets"}
        self.assertIs(doctor.keyring_locked(names, lambda *a: (0, "b true\n")), True)
        self.assertIs(doctor.keyring_locked(names, lambda *a: (0, "b false\n")), False)
        self.assertIsNone(doctor.keyring_locked(names, lambda *a: (1, "")))
        self.assertIsNone(doctor.keyring_locked(set(), lambda *a: (0, "b true")))

    def test_doctor_ok_when_all_there(self):
        out(install.write_portals)
        names = {n for n, _, _ in doctor.BUS_NAMES}
        self.assertIn("ok", out(doctor.check_portals, names=names, folder=self.conf.parent))

    def test_bus_names_from_busctl(self):
        names = doctor.bus_names("org.freedesktop.secrets 5070 gnome-keyring-d u :1.1 x - -\norg.freedesktop.portal.Tracker - - - (activatable) - - -\n")
        self.assertEqual(names, {"org.freedesktop.secrets", "org.freedesktop.portal.Tracker"})


class DropIns(unittest.TestCase):
    def test_only_links_into_the_repo_are_ours(self):
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            repo, units = d / "repo", d / "units"
            (repo / "drift-a.service.d").mkdir(parents=True)
            (repo / "drift-a.service.d/x.conf").write_text("[Service]\n")
            (units / "drift-a.service.d").mkdir(parents=True)
            (units / "drift-a.service.d/x.conf").symlink_to(repo / "drift-a.service.d/x.conf")
            (units / "drift-dock.service.d").mkdir()
            (units / "drift-dock.service.d/icon-theme.conf").write_text("[Service]\n")
            (units / "pipewire.service.d").mkdir()
            (units / "pipewire.service.d/y.conf").write_text("[Service]\n")
            text = out(doctor.check_unit_dropins, units=units, repo_units=repo)
            self.assertIn("drift-dock.service.d/icon-theme.conf", text)
            self.assertNotIn("drift-a", text)
            self.assertNotIn("pipewire", text)


class MinVersion(unittest.TestCase):
    ENTRY = {"id": "x", "check": {"command": "sh"}, "minVersion": {"argv": ["x", "--version"], "min": "0.56"}}

    def test_version_of(self):
        self.assertEqual(deps.version_of("Hyprland 0.56.2 built from branch"), (0, 56, 2))
        self.assertIsNone(deps.version_of("no number"))

    def test_too_old_only_below_min(self):
        self.assertEqual(deps.too_old(self.ENTRY, lambda argv: "Hyprland 0.53.1"), "0.53.1")
        self.assertIsNone(deps.too_old(self.ENTRY, lambda argv: "Hyprland 0.56.2"))
        self.assertIsNone(deps.too_old(self.ENTRY, lambda argv: "garbled"))

    def test_every_minimum_has_a_recipe(self):
        # A program older than its minVersion is built by hand, even where the distro packages it.
        data = deps.load()
        for e in data["deps"]:
            if e.get("minVersion"):
                self.assertIn(e.get("source"), data["sources"], e["id"])
        self.assertEqual(next(e for e in data["deps"] if e["id"] == "nwg-displays")["minVersion"]["min"], "0.4.3")

    def test_deps_prints_the_recipe_of_a_program_too_old(self):
        e = next(e for e in deps.load()["deps"] if e["id"] == "hypridle")
        with mock.patch.object(deps, "distro", return_value=("ubuntu", "Ubuntu 26.04")), \
             mock.patch.object(deps, "not_needed_here", return_value={}), \
             mock.patch.object(deps, "missing", return_value=[]), \
             mock.patch.object(deps, "outdated", return_value=[(e, "0.1.7")]), \
             mock.patch.object(deps, "behind_recipe", return_value=[]):
            buf = io.StringIO()
            with redirect_stdout(buf):
                code = deps.deps_cmd([])
        text = buf.getvalue()
        self.assertEqual(code, 1)
        self.assertIn("hypridle 0.1.7 here, Drift needs 0.1.8 or newer", text)
        self.assertIn("git clone --depth 1 --branch v0.1.8 https://github.com/hyprwm/hypridle", text)
        self.assertNotIn("every program Drift needs here is installed", text)

    def test_outdated_asks_only_entries_with_a_minimum(self):
        asked = []
        with mock.patch.object(deps, "present", return_value=True):
            old = deps.outdated({"hypridle", "nwg-displays", "cliphist"}, lambda argv: asked.append(argv[0]) or {"hypridle": "hypridle v0.1.7", "nwg-displays": "nwg-displays version 0.3.26"}[argv[0]])
        self.assertEqual(sorted((e["id"], v) for e, v in old), [("hypridle", "0.1.7"), ("nwg-displays", "0.3.26")])
        self.assertEqual(sorted(asked), ["hypridle", "nwg-displays"])

    def test_deps_json_names_a_minimum_for_hyprland(self):
        e = next(e for e in deps.load()["deps"] if e["id"] == "hyprland")
        self.assertTrue(deps.version_of(e["minVersion"]["min"]))


if __name__ == "__main__":
    unittest.main()


class RecipePin(unittest.TestCase):
    """A recipe's pin is a field; a hand-built program older than it is a WARN."""
    SOURCES = {"qs": {"title": "Quickshell", "version": "0.3.2", "steps": ["git clone --branch v{version} x"]}}
    ENTRY = {"id": "quickshell", "check": {"command": "sh"}, "ubuntu": None, "arch": "quickshell", "source": "qs",
             "minVersion": {"argv": ["qs", "--version"], "min": "0.3"}}

    def behind(self, here, dist="ubuntu"):
        with mock.patch.object(deps, "load", return_value={"deps": [self.ENTRY], "sources": self.SOURCES}):
            return deps.behind_recipe(dist, run_version=lambda argv: f"Quickshell {here}")

    def test_an_older_build_is_named_with_both_versions(self):
        self.assertEqual([(e["id"], a, b) for e, a, b in self.behind("0.3.0")], [("quickshell", "0.3.0", "0.3.2")])

    def test_the_pin_or_newer_is_fine(self):
        self.assertEqual(self.behind("0.3.2"), [])
        self.assertEqual(self.behind("0.4.0"), [])

    def test_below_the_minimum_is_outdated_not_this(self):
        self.assertEqual(self.behind("0.2.9"), [])

    def test_a_distro_package_is_not_held_to_the_recipe(self):
        self.assertEqual(self.behind("0.3.0", dist="arch"), [])

    def test_the_steps_get_the_pin(self):
        self.assertEqual(deps.recipe(self.ENTRY, self.SOURCES, "ubuntu")[1], "    $ git clone --branch v0.3.2 x")

    def test_every_real_recipe_fills_its_placeholders(self):
        data = deps.load()
        for sid, s in data["sources"].items():
            for step in s["steps"]:
                filled = deps.pinned(s, step)
                self.assertNotIn("{version}", filled, sid)
                self.assertNotIn("{commit}", filled, sid)

    def test_update_check_names_a_moved_pin(self):
        from drift_lib import update
        old = {"sources": {"qs": {"version": "0.3.2"}, "g": {"commit": "a" * 40}}}
        new = {"sources": {"qs": {"version": "0.3.3"}, "g": {"commit": "b" * 40}, "n": {"version": "1.0"}}}
        self.assertEqual(update.pin_changes(old, new), ["qs 0.3.2 → 0.3.3", "g aaaaaaaaaa → bbbbbbbbbb"])
        self.assertEqual(update.pin_changes(new, new), [])

    def test_lint_refuses_a_literal_pin(self):
        from drift_lib.registry import registry
        data = deps.load()
        data["sources"]["quickshell"]["steps"].append("echo v" + data["sources"]["quickshell"]["version"])
        out = io.StringIO()
        before = common.fails, common.warns
        with mock.patch.object(lint, "load_json", return_value=(data, None)), redirect_stdout(out):
            lint.lint_deps(registry())
        common.fails, common.warns = before
        self.assertIn("names its version 0.3.2 literally", out.getvalue())
