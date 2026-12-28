"""The `drift` command line: argparse per command, an unknown option or a surplus argument is a
usage error (exit 2, nothing runs), every command has --help, no run as root, and every fixed command
line Drift itself runs still parses. Plus one shebang for every Python program.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import importlib.machinery
import importlib.util
import io
import re
import subprocess
import sys
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest import mock

REPO = Path(__file__).parents[2]
sys.dont_write_bytecode = True


def load_cli():
    loader = importlib.machinery.SourceFileLoader("drift_cli", str(REPO / "bin/drift"))
    spec = importlib.util.spec_from_loader("drift_cli", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


cli = load_cli()


def call(argv, euid=1000):
    """main(argv) as a user (or root): (exit code, stdout, stderr)."""
    out, err = io.StringIO(), io.StringIO()
    with mock.patch.object(cli.os, "geteuid", return_value=euid), redirect_stdout(out), redirect_stderr(err):
        code = cli.main(argv)
    return code, out.getvalue(), err.getvalue()


def parsed(argv):
    with redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO()):
        return cli.parse(argv)


class Update(unittest.TestCase):
    def setUp(self):
        p = mock.patch.object(cli, "update_cmd", return_value=0)
        self.update = p.start()
        self.addCleanup(p.stop)

    def test_help_prints_help_and_runs_nothing(self):
        code, out, _ = call(["update", "--help"])
        self.assertEqual(code, 0)
        self.assertIn("usage: drift update", out)
        self.assertIn("--no-fetch", out)
        self.update.assert_not_called()

    def test_typo_is_a_usage_error(self):
        for argv in (["update", "--chek"], ["update", "--ch"], ["update", "now"]):
            code, _, err = call(argv)
            self.assertEqual(code, 2, argv)
            self.assertIn("usage: drift update", err)
        self.update.assert_not_called()

    def test_flags_reach_the_update(self):
        self.assertEqual(call(["update", "--json", "--check"])[0], 0)
        self.update.assert_called_once_with(["--check", "--json"], allow=[])

    def test_the_commands_settings_showed_reach_the_update(self):
        self.assertEqual(call(["update", "--json", "--allow=sudo a -y b", "--allow=sudo c"])[0], 0)
        self.update.assert_called_once_with(["--json"], allow=["sudo a -y b", "sudo c"])


class Usage(unittest.TestCase):
    def test_unknown_options_and_surplus_arguments(self):
        for argv in (["install", "--replcae"], ["install", "foo"], ["apply", "--relaod"], ["lint", "x"],
                     ["doctor", "--jsno"], ["parts", "dock"], ["new"], ["new", "thing", "X"],
                     ["settings", "restore", "1", "2"], ["settings", "restore", "1", "--json"], ["settings", "prune", "--dry"], ["settings", "keep", "a", "b"],
                     ["mem", "-j"]):
            self.assertEqual(parsed(argv), 2, argv)

    def test_unknown_command(self):
        code, _, err = call(["frob"])
        self.assertEqual(code, 2)
        self.assertIn("unknown command 'frob'", err)
        self.assertEqual(call(["settings-keep", "{}"])[0], 2)

    def test_every_command_has_help(self):
        _, commands = cli.build_parser()
        names = [n.removeprefix("settings-") for n in commands.choices]
        for name in names:
            argv = (["settings", name] if name in cli.SETTINGS_WORDS else [name]) + ["--help"]
            code, out, _ = call(argv)
            self.assertEqual(code, 0, argv)
            self.assertIn("usage: drift ", out, argv)
        for kind in ("widget", "surface", "drop-in"):
            self.assertEqual(call(["new", kind, "--help"])[0], 0)
        code, out, _ = call(["help", "settings", "restore"])
        self.assertIn("usage: drift settings restore", out)

    def test_top_level_help_keeps_the_text_and_states_the_exit_codes(self):
        for argv in ([], ["-h"], ["--help"], ["help"]):
            code, out, _ = call(argv)
            self.assertEqual(code, 0)
            self.assertTrue(out.startswith("drift: build, install, check and keep Drift healthy."))
            self.assertIn("Exit codes", out)

    def test_quiet_goes_anywhere(self):
        self.assertTrue(parsed(["-q", "doctor"]).quiet)
        self.assertTrue(parsed(["test", "-q", "--changed", "0123abc"]).quiet)


class Callers(unittest.TestCase):
    """The command lines Drift runs itself (QML, hooks, units, Lua, the update's steps): each parses."""

    CALLS = [
        ["settings", "keep", '{\n  "$version": 1\n}\n'],     # kit/qs/DriftSettings.qml
        ["settings", "keep", "-not json"],                    # whatever the file held
        ["settings", "keep", "--", "-not json"], ["settings", "keep", "--", "--not json"],
        ["settings"], ["settings", "driftDock"],              # binds.lua, Popout, DockMenu, BarStrip, Search
        ["apply", "-q"], ["apply", "--reload", "-q"],         # kit/DriftApply.qml
        ["parts", "on", "dock"], ["parts", "off", "dock"],    # surfaces/settings/Switches.qml
        ["new", "drop-in", "myWidget"],                       # parts/bar/NewWidget.qml
        ["update", "--check", "--json"], ["update", "--check", "--json", "--no-fetch"], ["update", "--json"], ["update", "--json", "--allow=sudo pacman -S x"],
        ["deps", "--install"], ["deps", "--json"], ["doctor", "--json"],   # parts/updates/Settings.qml
        ["test", "-q", "--changed", "0123abc"], ["test", "-q", "--commit", "0123abc"],  # hooks/
        ["test", "--static"], ["test"],                       # .github/workflows/test.yml
        ["heal"],                                             # systemd/drift-heal.service
        ["heal", "--failed", "drift-bar.service"],            # systemd/drift-failed@.service
        ["update", "--back"],                                 # what a failed update offers
        ["install"], ["migrate"], ["apply", "--reload"], ["theme"], ["reload"], ["doctor", "-q"],  # update steps
        ["install", "--parts", "tools"], ["install", "--replace"], ["settings", "restore", "1"],
        ["settings", "prune", "--dry-run"], ["new", "widget", "Probe", "Shows", "a", "probe"], ["mem", "--json"],
    ]

    def test_each_parses(self):
        for argv in self.CALLS:
            a = parsed(argv)
            self.assertNotIsInstance(a, int, argv)

    def test_what_they_mean(self):
        self.assertEqual(parsed(self.CALLS[0]).text, self.CALLS[0][2])
        for text in ("-not json", "--not json", "-x"):
            self.assertEqual(parsed(["settings", "keep", text]).text, text)    # without the marker
        for text in ("-not json", "--not json", "-x", "--"):
            self.assertEqual(parsed(["settings", "keep", "--", text]).text, text)  # with it: the app's call
        self.assertEqual(parsed(["install", "--parts", "tools"]).parts, "tools")
        a = parsed(["apply", "--reload", "-q"])
        self.assertTrue(a.reload and a.quiet)


class Parts(unittest.TestCase):
    """`drift parts --json` and -q: the rows as JSON; quiet, only the parts installed partly."""

    def test_json_and_quiet(self):
        import json
        code, out, _ = call(["parts", "--json"])
        self.assertEqual(code, 0)
        rows = json.loads(out)
        self.assertIn("dock", [r["id"] for r in rows])
        self.assertEqual(set(rows[0]), {"id", "kind", "store", "service", "installed", "switch"})
        code, out, _ = call(["-q", "parts", "--json"])
        self.assertEqual(code, 0)
        self.assertTrue(all(r["installed"] == "partly" for r in json.loads(out)))
        self.assertEqual(parsed(["migrate", "--dry-run"]).dry_run, True)
        self.assertEqual(parsed(["migrate", "--dry"]), 2)


class KeepText(unittest.TestCase):
    """`drift settings keep` keeps the text as broken-*.txt whatever it starts with."""

    def test_text_starting_with_a_dash_is_kept(self):
        import tempfile
        for argv, text in ((["-x"], "-x"), (["--", "-x"], "-x"), (["--y"], "--y"), (["--", "--y"], "--y")):
            with tempfile.TemporaryDirectory() as home:
                env = {"HOME": home, "PATH": "/usr/bin:/bin"}
                r = subprocess.run([sys.executable, str(REPO / "bin/drift"), "settings", "keep", *argv],
                                   env=env, capture_output=True, text=True)
                self.assertEqual(r.returncode, 0, (argv, r.stderr))
                kept = list((Path(home) / ".local/state/drift/settings").glob("broken-*.txt"))
                self.assertEqual([f.read_text() for f in kept], [text], argv)


class Root(unittest.TestCase):
    def test_refused_before_anything_runs(self):
        with mock.patch.object(cli, "update_cmd") as update, mock.patch.object(cli.os, "execvp") as execvp:
            for argv in (["update"], ["git", "status"], ["--help"]):
                code, out, err = call(argv, euid=0)
                self.assertEqual(code, 2, argv)
                self.assertIn("as root", err)
                self.assertEqual(out, "")
            update.assert_not_called()
            execvp.assert_not_called()


class Shebangs(unittest.TestCase):
    def test_python_programs_use_the_system_python(self):
        # Same path on Arch and Ubuntu; `env python3` would pick a venv's Python first on PATH.
        files = subprocess.run(["git", "-C", str(REPO), "ls-files", "-z"], capture_output=True, text=True).stdout.split("\0")
        bad = []
        for name in filter(None, files):
            f = REPO / name
            if not f.is_file():
                continue
            with open(f, "rb") as fh:
                first = fh.readline().decode(errors="replace").rstrip("\n")
            if first.startswith("#!") and "python" in first and first != "#!/usr/bin/python3":
                bad.append(f"{name}: {first}")
        self.assertEqual(bad, [])

    def test_units_and_helpers_run_the_system_python(self):
        # A unit's ExecStart (and a helper's inline Python) names /usr/bin/python3 or a script with
        # the shebang above: the session's PATH may start with a venv.
        files = subprocess.run(["git", "-C", str(REPO), "ls-files", "-z", "*.service", "bin/drift-*"],
                               capture_output=True, text=True).stdout.split("\0")
        bad = []
        for name in filter(None, files):
            for n, line in enumerate((REPO / name).read_text().splitlines(), 1):
                if name.endswith(".service"):
                    if not line.startswith(("ExecStart", "ExecStop", "ExecReload", "ExecCondition")):
                        continue
                    program = line.split("=", 1)[1].lstrip("-@:+!").split()[:1]
                    if program and Path(program[0]).name.startswith(("python", "env")) and program[0] != "/usr/bin/python3":
                        bad.append(f"{name}:{n}: {line}")
                elif re.search(r"(^|[\s;|&(])(python3?|env python3?)\s+-", line):
                    bad.append(f"{name}:{n}: {line.strip()}")
        self.assertEqual(bad, [])


if __name__ == "__main__":
    unittest.main()
