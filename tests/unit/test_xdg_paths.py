"""The drift CLI finds its folders by the XDG base directories, as the desktop does
(kit/qs/Paths.qml): with XDG_CONFIG_HOME set, `drift doctor` and a surface name the same settings.json.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
SHOW = "from drift_lib import paths as p; print(p.DRIFT_SETTINGS, p.DRIFT_STATE, p.APPLY_STATE, p.DRIFT_CACHE, sep='\\n')"


def paths(**env):
    """The folders paths.py finds with `env` (no XDG variable of this session), one per line."""
    base = {k: v for k, v in os.environ.items() if not k.startswith("XDG_") and k != "DRIFT_HOME"}
    out = subprocess.run([sys.executable, "-c", SHOW], env={**base, **env}, cwd=ROOT / "bin",
                         capture_output=True, text=True, check=True).stdout
    return out.split()


class Xdg(unittest.TestCase):
    def test_the_variables_place_the_store_state_and_cache(self):
        self.assertEqual(paths(XDG_CONFIG_HOME="/tmp/x", XDG_STATE_HOME="/tmp/s", XDG_CACHE_HOME="/tmp/c"),
                         ["/tmp/x/drift/settings.json", "/tmp/s/drift", "/tmp/s/drift/apply", "/tmp/c/drift"])

    def test_without_them_the_home_folders(self):
        home = str(Path.home())
        self.assertEqual(paths(), [f"{home}/.config/drift/settings.json", f"{home}/.local/state/drift",
                                   f"{home}/.local/state/drift/apply", f"{home}/.cache/drift"])

    def test_a_relative_value_counts_as_unset(self):
        self.assertEqual(paths(XDG_CONFIG_HOME="cfg")[0], f"{Path.home()}/.config/drift/settings.json")

    def test_a_sandbox_never_reaches_outside_its_home(self):
        with tempfile.TemporaryDirectory() as home:
            self.assertEqual(paths(DRIFT_HOME=home, XDG_CONFIG_HOME=str(Path.home() / ".config"))[0], f"{home}/.config/drift/settings.json")
            self.assertEqual(paths(DRIFT_HOME=home, XDG_CONFIG_HOME=f"{home}/cfg")[0], f"{home}/cfg/drift/settings.json")

    def test_the_kit_reads_the_same_variables(self):
        qml = (ROOT / "kit/qs/Paths.qml").read_text()
        for var, default in (("XDG_CONFIG_HOME", "/.config"), ("XDG_STATE_HOME", "/.local/state"), ("XDG_CACHE_HOME", "/.cache")):
            self.assertIn(f'base("{var}", "{default}")', qml)


class Desktop(unittest.TestCase):
    """The desktop finds every folder and helper through kit/qs/Paths.qml; the Updates page
    read ~/.local/state/drift whatever XDG_STATE_HOME said."""

    def qml_paths(self, **env):
        """Paths as Quickshell evaluates it with `env` (HOME a scratch folder)."""
        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "kit").symlink_to(ROOT / "kit")
            (Path(d) / "shell.qml").write_text(
                'import QtQuick\nimport Quickshell\nimport "kit/qs"\nShellRoot { Component.onCompleted: console.log("PATHS " + JSON.stringify('
                '{ state: Paths.state, config: Paths.config, runtime: Paths.runtime, drift: Paths.tool("drift"), apps: Paths.tool("drift-default-apps") })) }\n')
            run = Path(d) / "run"
            run.mkdir()
            full = {"HOME": d, "PATH": os.environ.get("PATH", ""), "QT_QPA_PLATFORM": "offscreen", "XDG_RUNTIME_DIR": str(run), **env}
            proc = subprocess.Popen(["qs", "-p", str(Path(d) / "shell.qml")], env=full, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            try:
                for line in proc.stdout:
                    if "PATHS " in line:
                        return d, json.loads(line.split("PATHS ", 1)[1])
            finally:
                proc.kill()
                proc.wait()
        self.fail("Paths printed nothing")

    @unittest.skipUnless(shutil.which("qs"), "needs Quickshell")
    def test_paths_follow_the_variables_and_the_overrides(self):
        home, p = self.qml_paths(XDG_STATE_HOME="/tmp/drift-xdg-state", XDG_CONFIG_HOME="relative", DRIFT_DEFAULT_APPS="/opt/apps")
        self.assertEqual(p["state"], "/tmp/drift-xdg-state/drift")
        self.assertEqual(p["config"], f"{home}/.config/drift")
        self.assertEqual(p["drift"], f"{home}/.local/bin/drift")
        self.assertEqual(p["apps"], "/opt/apps")
        self.assertTrue(p["runtime"].endswith("/run"), p["runtime"])

    def test_the_updates_page_takes_its_state_folder_from_paths(self):
        page = (ROOT / "parts/updates/Settings.qml").read_text()
        self.assertIn("readonly property string stateDir: Paths.state", page)
        self.assertNotIn('"/.local/state/drift"', page)


class Runtime(unittest.TestCase):
    """without XDG_RUNTIME_DIR every helper takes /run/user/<uid>, never /tmp; DATA_HOME follows XDG_DATA_HOME."""
    def show(self, code, **env):
        base = {k: v for k, v in os.environ.items() if not k.startswith("XDG_") and k != "DRIFT_HOME"}
        return subprocess.run([sys.executable, "-c", code], env={**base, **env}, cwd=ROOT / "bin",
                              capture_output=True, text=True, check=True).stdout.strip()

    def test_python_takes_run_user_and_the_variable(self):
        code = "from drift_lib import paths as p, helpers as h; print(p.RUNTIME, h.hypr_folder({'HYPRLAND_INSTANCE_SIGNATURE': 'x'}), p.DATA_HOME, p.BACKUPS)"
        own = f"/run/user/{os.getuid()}"
        self.assertEqual(self.show(code).split()[:2], [own, f"{own}/hypr/x"])
        self.assertEqual(self.show(code, XDG_RUNTIME_DIR="relative").split()[0], own)
        self.assertEqual(self.show(code, XDG_RUNTIME_DIR="/run/x", XDG_DATA_HOME="/d").split(), ["/run/x", "/run/user/%d/hypr/x" % os.getuid(), "/d", "/d/drift-backups"])

    def test_the_shell_helpers_take_run_user(self):
        for tool, folder in (("drift-record", "drift/record"), ("drift-screenshot", "drift/screenshot")):
            line = next(l for l in (ROOT / "bin" / tool).read_text().splitlines() if l.startswith("state="))
            env = {k: v for k, v in os.environ.items() if k != "XDG_RUNTIME_DIR"}
            out = subprocess.run(["sh", "-c", line + '; echo "$state"'], env=env, capture_output=True, text=True).stdout.strip()
            self.assertEqual(out, f"/run/user/{os.getuid()}/{folder}", tool)

    def test_lint_catches_a_tmp_fallback(self):
        sys.path.insert(0, str(ROOT / "bin"))
        from drift_lib import lint
        for bad in ('x = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"', 'd="${XDG_RUNTIME_DIR:-/tmp}/x"',
                    'local r = os.getenv("XDG_RUNTIME_DIR") or "/tmp"'):
            self.assertTrue(lint.TMP_FALLBACK.search(bad), bad)
        self.assertFalse(lint.TMP_FALLBACK.search('d="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/x"'))
        self.assertTrue(lint.DATA_BY_HAND.search('DATA = os.environ.get("XDG_DATA_HOME") or HOME'))


if __name__ == "__main__":
    unittest.main()


class Install(unittest.TestCase):
    """The install links what it puts under .config/ into $XDG_CONFIG_HOME, where Quickshell,
    systemd and Hyprland look, and doctor finds them there."""

    def test_links_go_to_the_config_home(self):
        with tempfile.TemporaryDirectory() as d:
            home = Path(d)
            cfg = home / "cfg"
            base = {k: v for k, v in os.environ.items() if not k.startswith(("XDG_", "GIT_")) and k not in ("DRIFT_HOME", "DRIFT_REPO")}
            env = {**base, "HOME": d, "DRIFT_HOME": d, "XDG_CONFIG_HOME": str(cfg), "DRIFT_SKIP_SYNTAX": "1"}
            r = subprocess.run([sys.executable, str(ROOT / "bin/drift"), "install"], env=env, capture_output=True, text=True, timeout=120)
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            for link, target in (("quickshell/bar", "surfaces/bar"), ("systemd/user/drift-bar.service", "systemd/drift-bar.service"),
                                 ("hypr/drift.lua", "hypr/drift.lua")):
                self.assertTrue((cfg / link).is_symlink(), link)
                self.assertEqual((cfg / link).resolve(), (ROOT / target).resolve(), link)
            self.assertFalse((home / ".config/quickshell").exists())
            self.assertFalse((home / ".config/systemd").exists())
            self.assertTrue((home / ".local/bin/drift").is_symlink(), "not under .config: in $HOME as before")
            r = subprocess.run([sys.executable, str(ROOT / "bin/drift"), "parts", "--json"], env=env, capture_output=True, text=True, timeout=60)
            import json
            rows = {p["id"]: p["installed"] for p in json.loads(r.stdout)}
            self.assertEqual(rows["bar"], "installed", r.stdout)
            self.assertNotIn("partly", rows.values())
            check = ("import sys; sys.path.insert(0, sys.argv[1]); from drift_lib import common, doctor; from drift_lib.registry import registry\n"
                     "doctor.check_install(registry()); print('fails', common.fails)")
            r = subprocess.run([sys.executable, "-c", check, str(ROOT / "bin")], env=env, capture_output=True, text=True, timeout=60)
            self.assertIn("fails 0", r.stdout, r.stdout + r.stderr)
