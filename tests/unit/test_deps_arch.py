"""A first install on Arch without an AUR helper: the recipes that work there, a unit link that has
to go once the package brings its own, and an install whose check still fails.
Run: python3 -m unittest tests.unit.test_deps_arch"""
import io
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import common, deps, paths, registry  # noqa: E402


class Arch(unittest.TestCase):
    def setUp(self):
        self.data = deps.load()
        self.by = {e["id"]: e for e in self.data["deps"]}

    def test_an_aur_program_with_steps_for_arch_can_be_built(self):
        for i in ("grimblast", "manrope", "bibata-cursor"):
            self.assertIsNone(deps.buildable(self.by[i], "arch"), i)
            text = "\n".join(deps.recipe(self.by[i], self.data["sources"], "arch"))
            self.assertIn("yay -S", text)
            self.assertIn("sha256sum -c", text)
            self.assertNotIn("apt", text)

    def test_ubuntus_steps_are_not_shown_on_arch(self):
        self.assertIn("yay -S", deps.buildable(self.by["sunshine"], "arch"))
        text = "\n".join(deps.recipe(self.by["sunshine"], self.data["sources"], "arch"))
        self.assertNotIn(".deb", text)

    def test_no_recipe_for_arch_uses_apt(self):
        for sid, s in self.data["sources"].items():
            if s.get("arch"):
                self.assertNotIn("apt", " ".join(s["steps"]), sid)

    def test_the_link_goes_once_the_package_has_the_unit(self):
        with tempfile.TemporaryDirectory() as d:
            link = Path(d) / "cliphist.service"
            ours = paths.REPO / "systemd/cliphist.service"
            for shipped, target, stays in ((False, ours, True), (True, ours, False), (True, "/dev/null", True)):
                link.unlink(missing_ok=True)
                link.symlink_to(target)
                with mock.patch.object(paths, "UNITS", Path(d)), mock.patch.object(registry, "system_unit", lambda u: shipped), \
                        mock.patch.object(deps, "LIVE", False), redirect_stdout(io.StringIO()):
                    deps.drop_shadowing_units()
                self.assertEqual(link.is_symlink(), stays)

    def test_installed_but_still_not_found_is_a_fail(self):
        jq = self.by["jq"]
        out, before = io.StringIO(), common.fails
        with mock.patch.object(deps, "missing", lambda ids=None, dist=None: [jq] if ids and "jq" in ids else []), \
                mock.patch.object(deps, "present", lambda e: e["id"] != "jq"), \
                mock.patch.object(deps, "distro", lambda: ("arch", "Arch Linux")), \
                mock.patch.object(deps, "outdated", lambda *a: []), mock.patch.object(deps, "behind_recipe", lambda *a: []), \
                mock.patch.object(deps, "drop_shadowing_units", lambda: None), \
                mock.patch.object(deps, "install_argv", lambda cmd, tty=None: ["true"]), redirect_stdout(out):
            code = deps.deps_cmd(["--install"])
        common.fails = before
        self.assertEqual(code, 1)
        self.assertIn("its check still finds nothing", out.getvalue())
        self.assertNotIn("installed: jq", out.getvalue())


if __name__ == "__main__":
    unittest.main()
