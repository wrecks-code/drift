"""No hot reload in installed surfaces: Quickshell's file watch reloaded them while
`drift update` was still rewriting the checkout. Every surfaces/*/shell.qml (and the template of
`drift new surface`) has kit/qs SurfaceShell as its root, which watches its files only with
DRIFT_HOT_RELOAD=1. The headless check runs a shell whose root is that SurfaceShell from a git checkout, fast-forwards the checkout the way `drift update` does
(`merge --ff-only`), with a file saved in place before it, and reads Quickshell's log: no "Reloading configuration" without the variable,
one with it.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import os
import re
import shutil
import subprocess
import tempfile
import threading
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).parents[2]
SHELLS = sorted(ROOT.glob("surfaces/*/shell.qml")) + [ROOT / "templates/surface/qs/shell.qml"]
KIT_SHELL = ROOT / "kit/qs/SurfaceShell.qml"


class EverySurface(unittest.TestCase):
    def test_the_kit_root_watches_only_with_the_variable(self):
        text = KIT_SHELL.read_text()
        self.assertRegex(text, r'(?m)^ShellRoot \{\n    settings\.watchFiles: Quickshell\.env\("DRIFT_HOT_RELOAD"\) === "1"$')
        self.assertIn('target: "drift"', text)
        self.assertIn("Quickshell.reload(false)", text)

    def test_every_surface_stands_on_it(self):
        for f in SHELLS:
            text = f.read_text()
            with self.subTest(file=str(f.relative_to(ROOT))):
                self.assertRegex(text, r"(?m)^SurfaceShell \{$")
                self.assertRegex(text, r'(?m)^import "kit/qs"$')
                self.assertNotIn("ShellRoot", text)
                self.assertNotIn("watchFiles", text)
                self.assertNotIn("function reload()", text)


class DriftReload(unittest.TestCase):
    """`drift reload` calls the target "drift"; a surface from an older version answers under its own
    name. `qs ipc call` exits 0 on "Target not found.", so the answer is read."""
    def calls(self, answers):
        import sys
        from unittest import mock
        sys.path.insert(0, str(ROOT / "bin"))
        from drift_lib import reload
        asked = []
        def run(cmd, timeout=30):
            asked.append(cmd[5])
            return answers[cmd[5]]
        with mock.patch.object(reload, "run", run):
            return reload.call_reload("dock")[0], asked

    def test_the_drift_target(self):
        self.assertEqual(self.calls({"drift": (0, "")}), (0, ["drift"]))

    def test_an_older_surface_under_its_own_name(self):
        self.assertEqual(self.calls({"drift": (0, "Target not found.\n"), "dock": (0, "")}), (0, ["drift", "dock"]))

    def test_none_answers(self):
        code, asked = self.calls({"drift": (0, "Target not found.\n"), "dock": (0, "Function not found.\n")})
        self.assertNotEqual(code, 0)
        self.assertEqual(asked, ["drift", "dock"])


def clean_env():
    """The environment without git's: run from a hook (pre-commit, pre-push), GIT_DIR and
    GIT_INDEX_FILE point at Drift's own repository, and `git init` there turned it bare."""
    return {k: v for k, v in os.environ.items() if not k.startswith("GIT_")}


def git(repo, *args):
    subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True,
                   env={**clean_env(), "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1",
                        "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t"})


@unittest.skipUnless(shutil.which("qs") and shutil.which("git"), "needs qs and git")
class FastForward(unittest.TestCase):
    def run_through_update(self, hot):
        """Quickshell's log of a shell (the surfaces' watch line, components and a JS file next to
        it) while one file is saved in place and its checkout is then fast-forwarded to a commit
        that rewrites two others."""
        with tempfile.TemporaryDirectory(prefix="drift-hot-reload-") as tmp:
            src, live = Path(tmp) / "src", Path(tmp) / "live"
            src.mkdir()
            # The kit's root as it is, beside the shell as a surface has it (kit/qs).
            shutil.copy(KIT_SHELL, src / "SurfaceShell.qml")
            shutil.copy(KIT_SHELL.parent / "SurfaceHost.qml", src / "SurfaceHost.qml")
            (src / "qmldir").write_text("SurfaceShell 1.0 SurfaceShell.qml\nsingleton SurfaceHost 1.0 SurfaceHost.qml\n"
                                        "Part 1.0 Part.qml\nExtra 1.0 Extra.qml\n")
            (src / "shell.qml").write_text("import QtQuick\nimport Quickshell\nimport \"helper.js\" as H\n\nSurfaceShell {\n    Part {}\n    Extra {}\n"
                                           "    Timer { running: true; interval: 60000; onTriggered: Qt.exit(0) }\n}\n")
            (src / "Part.qml").write_text("import QtQuick\n\nItem {\n    Component.onCompleted: console.log(\"PART v1\")\n}\n")
            (src / "helper.js").write_text(".pragma library\nvar v = 1;\n")
            (src / "Extra.qml").write_text("import QtQuick\n\nItem {}\n")
            git(src, "init", "-q", "-b", "main")
            git(src, "add", "-A")
            git(src, "commit", "-q", "-m", "one")
            git(Path(tmp), "clone", "-q", str(src), str(live))
            (src / "Part.qml").write_text((src / "Part.qml").read_text().replace("v1", "v2"))
            (src / "helper.js").write_text(".pragma library\nvar v = 2;\n")
            git(src, "commit", "-q", "-am", "two")
            env = {k: v for k, v in clean_env().items() if k not in ("HYPRLAND_INSTANCE_SIGNATURE", "DRIFT_HOT_RELOAD")}
            env.update({"QT_QPA_PLATFORM": "offscreen", "XDG_RUNTIME_DIR": tmp, **({"DRIFT_HOT_RELOAD": "1"} if hot else {})})
            p = subprocess.Popen(["qs", "-p", str(live / "shell.qml")], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            lines = []
            reader = threading.Thread(target=lambda: lines.extend(p.stdout), daemon=True)
            reader.start()
            def seen(text, secs):
                end = time.monotonic() + secs
                while time.monotonic() < end:
                    if any(text in l for l in lines):
                        return True
                    time.sleep(0.05)
                return False

            # The update lands once the shell stands and watches (if it does).
            self.assertTrue(seen("Configuration Loaded", 20), "".join(lines)[-800:])
            # A save in place first, to a file the update leaves alone: Quickshell's watch sees a
            # write every time but at times misses git's rename over a file, so this is what makes
            # the run with the watch on reload for sure. With the watch on, saved again until the
            # reload shows (the watch may not stand yet); without, once.
            for _ in range(20 if hot else 1):
                with open(live / "Extra.qml", "a") as f:
                    f.write("// saved\n")
                if not hot or seen("Reloading configuration", 1):
                    break
            git(live, "fetch", "-q", "origin")
            git(live, "merge", "-q", "--ff-only", "origin/main")
            # Without the watch: 3 s for a reload that must not come (a positive run reloads within 1 s).
            seen("Reloading configuration" if not hot else "PART v2", 3)
            p.terminate()
            try:
                p.wait(timeout=10)
            except subprocess.TimeoutExpired:
                p.kill()
            reader.join(5)
            out = "".join(lines)
            self.assertIn("PART v1", out, out[-800:])
            return out

    def test_an_update_does_not_reload_a_running_surface(self):
        out = self.run_through_update(hot=False)
        self.assertNotIn("Reloading configuration", out, out[-800:])
        self.assertNotIn("PART v2", out)

    def test_with_drift_hot_reload_it_reloads(self):
        out = self.run_through_update(hot=True)
        self.assertIn("Reloading configuration", out, out[-800:])


if __name__ == "__main__":
    unittest.main()
