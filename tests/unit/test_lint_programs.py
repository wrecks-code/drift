"""The programs rule of `drift lint` (bin/drift_lib/lint_programs.py): a program a part runs is in
deps.json (or the base system), and the part names its entry in part.json `needs`.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import common, deps, lint_programs as L  # noqa: E402
from drift_lib.registry import registry  # noqa: E402


class Programs(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-programs-")
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)

    def file(self, name, text):
        f = self.dir / name
        f.write_text(text)
        return f

    def run_rule(self, part, files):
        """FAIL lines of the rule for one part made of `files` (the repo's deps.json)."""
        old = L.all_parts, L.part_files, L.REPO
        self.addCleanup(lambda: (setattr(L, "all_parts", old[0]), setattr(L, "part_files", old[1]), setattr(L, "REPO", old[2])))
        L.all_parts = lambda reg: [part]
        L.part_files = lambda p, exts: files
        fake = self.dir / "repo"
        (fake / "bin/drift_lib").mkdir(parents=True, exist_ok=True)
        (fake / "deps.json").write_text((REPO / "deps.json").read_text())
        L.REPO = fake
        common.items.clear()
        with redirect_stdout(io.StringIO()):
            L.lint_programs({})
        return [i["text"] for i in common.items if i["level"] == "FAIL"]

    def test_an_undeclared_program_fails(self):
        f = self.file("Widget.qml", 'Process { command: ["frobnicate", "--now"] }\n')
        fails = self.run_rule({"id": "x", "kind": "widget"}, [f])
        self.assertEqual(len(fails), 1, fails)
        self.assertIn("'frobnicate', which deps.json does not have", fails[0])

    def test_a_program_the_part_does_not_need_fails(self):
        f = self.file("Timers.qml", 'Process { command: ["pw-play", sound] }\n')
        fails = self.run_rule({"id": "time", "kind": "widget"}, [f])
        self.assertEqual(len(fails), 1, fails)
        self.assertIn("needs no 'pipewire'", fails[0])
        self.assertEqual(self.run_rule({"id": "time", "kind": "widget", "needs": ["pipewire"]}, [f]), [])

    def test_base_drift_and_session_programs_pass(self):
        f = self.file("A.qml", '\n'.join([
            'Process { command: ["systemctl", "--user", "start", unit] }',
            'Process { command: ["hyprctl", "-j", "monitors"] }',
            'Process { command: [Quickshell.env("HOME") + "/.local/bin/drift", "x"] }',
            'Process { command: ["drift-lock"] }',
        ]) + "\n")
        self.assertEqual(self.run_rule({"id": "x", "kind": "widget"}, [f]), [])

    def test_comments_and_exempt_lines_do_not_count(self):
        f = self.file("rules.lua", "\n".join([
            "-- notify-send would be wrong here",
            'hl.window_rule({ match = { class = [[^nwg-displays$]] } }) -- needs-exempt: a class',
            "-- needs-exempt: a class",
            'hl.window_rule({ match = { class = [[^blueman-manager$]] } })',
        ]) + "\n")
        self.assertEqual(self.run_rule({"id": "x", "kind": "widget"}, [f]), [])

    def test_a_shell_helper_is_read_word_for_word(self):
        f = self.file("drift-shot", '#!/usr/bin/env bash\npictures=$(xdg-user-dir PICTURES)\n')
        fails = self.run_rule({"id": "x", "kind": "widget"}, [f])
        self.assertTrue(any("needs no 'xdg-user-dirs'" in x for x in fails), fails)

    def test_lua_exec_runs_each_command_of_its_shell_line(self):
        self.assertEqual(L.shell_commands('app=$(xdg-mime query default x | sed s/a//); if [ -n "$app" ]; then gtk-launch "$app"; else xdg-open ~; fi'),
                         ["xdg-mime", "sed", "gtk-launch", "xdg-open"])
        self.assertEqual(L.shell_commands("xdg-terminal-exec"), ["xdg-terminal-exec"])

    def test_the_repo_passes(self):
        common.items.clear()
        with redirect_stdout(io.StringIO()):
            L.lint_programs(registry())
        self.assertEqual([i["text"] for i in common.items if i["level"] == "FAIL"], [])


class Declared(unittest.TestCase):
    """Programs Drift runs are declared in deps.json, so `drift deps` names them."""

    def test_entries(self):
        progs = L.programs(deps.load())
        for prog, dep, ubuntu in [("gtk-launch", "gtk-launch", "libgtk-3-bin"), ("gdbus", "glib", "libglib2.0-bin"),
                                  ("gsettings", "glib", "libglib2.0-bin"), ("dbus-send", "dbus", "dbus-bin"),
                                  ("xdg-user-dir", "xdg-user-dirs", "xdg-user-dirs")]:
            self.assertEqual((progs[prog]["id"], progs[prog]["ubuntu"]), (dep, ubuntu))

    def test_drift_deps_names_gtk_launch_where_it_is_missing(self):
        with tempfile.TemporaryDirectory() as empty:
            old = os.environ["PATH"]
            os.environ["PATH"] = empty
            try:
                miss = [e["id"] for e in deps.missing({"gtk-launch"})]
            finally:
                os.environ["PATH"] = old
        self.assertEqual(miss, ["gtk-launch"])
        self.assertIn("libgtk-3-bin", deps.command([e for e in deps.load()["deps"] if e["id"] == "gtk-launch"], "ubuntu"))

    def test_ibus_is_not_started(self):
        self.assertNotIn("ibus", (REPO / "hypr/drift/autostart.lua").read_text())


if __name__ == "__main__":
    unittest.main()
