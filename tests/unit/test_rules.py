"""Settings → Window Rules: the rules added on the page (parts/rules/apply.py →
rules-settings.lua → hypr/drift/rules.lua against tests/unit/hypr_mock.lua), the broken-rule fallback,
the page's checks held equal to the generator's (parts/rules/rules.js) and the rules listed from the
user's own Lua (parts/rules/yours.py). The Lua parts need a `lua`, the check against rules.js `node`."""
import importlib.util
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
LUA = shutil.which("lua5.4") or shutil.which("lua")
NODE = shutil.which("node")
sys.path.insert(0, str(REPO / "bin"))

spec = importlib.util.spec_from_file_location("rules_apply", REPO / "parts/rules/apply.py")
A = importlib.util.module_from_spec(spec)
spec.loader.exec_module(A)

CALC = {"app": "org.gnome.Calculator", "title": "", "place": "float", "size": "medium", "center": True,
        "workspace": "", "monitor": "", "pin": False, "opaque": False}


def drift(home, *args):
    env = {"PATH": os.environ["PATH"], "HOME": str(home), "DRIFT_HOME": str(home)}
    return subprocess.run([sys.executable, str(REPO / "bin/drift"), *args], capture_output=True, text=True, timeout=60, env=env)


def home_with(tmp, settings):
    home = Path(tmp)
    hypr = home / ".config/hypr"
    shutil.copytree(REPO / "hypr/drift", hypr / "drift")
    shutil.copy(REPO / "hypr/drift.lua", hypr / "drift.lua")
    (hypr / "hyprland.lua").write_text('require("drift")\n')
    (home / ".config/drift").mkdir(parents=True)
    (home / ".config/drift/settings.json").write_text(json.dumps({"$version": 1, **settings}))
    return home, hypr


class Generator(unittest.TestCase):
    def test_a_rule_becomes_a_window_rule(self):
        rules, problems = A.checked([CALC])
        self.assertEqual(problems, [])
        self.assertEqual(rules, [{"match": {"class": "^org\\.gnome\\.Calculator$"}, "float": True,
                                  "size": "monitor_w*0.6 monitor_h*0.6", "center": True}])

    def test_every_effect(self):
        r = dict(CALC, title="Library (1)", place="tile", size="large", workspace="web", monitor="Acme U2700", pin=True, opaque=True)
        self.assertEqual(A.checked([r])[0], [{"match": {"class": "^org\\.gnome\\.Calculator$", "title": ".*Library \\(1\\).*"},
                                              "tile": True, "workspace": "name:web", "monitor": "desc:Acme U2700", "pin": True, "opaque": True}])
        self.assertEqual(A.checked([dict(CALC, place="", center=False, size="", workspace="3")])[0][0]["workspace"], "3")

    def test_size_and_centre_only_for_floating_windows(self):
        out = A.checked([dict(CALC, place="tile")])[0][0]
        self.assertNotIn("size", out)
        self.assertNotIn("center", out)

    def test_unusable_rules_are_named(self):
        bad = [{"app": ""}, {"app": "a\"b", "place": "float"}, dict(CALC, place="sideways"), dict(CALC, size="huge"),
               dict(CALC, workspace="a b"), dict(CALC, pin="yes"), dict(CALC, place="", workspace=""), "x", None]
        rules, problems = A.checked(bad)
        self.assertEqual(rules, [])
        self.assertEqual(len(problems), len(bad))

    def test_the_file_is_lua(self):
        from drift_lib.apply import lua
        text = A.text(A.checked([CALC, dict(CALC, app="it's")])[0], lua)
        self.assertTrue(text.startswith("\nreturn {"), "drift apply writes the header line")
        if LUA:
            r = subprocess.run([LUA, "-e", "local t = (load(io.read('a')))(); print(#t, t[1].match.class, t[1].size)"],
                               input=text, capture_output=True, text=True, timeout=10)
            self.assertEqual(r.stdout.strip(), "1\t^org\\.gnome\\.Calculator$\tmonitor_w*0.6 monitor_h*0.6")


class Apply(unittest.TestCase):
    def test_a_broken_rule_keeps_the_last_file(self):
        with tempfile.TemporaryDirectory(prefix="drift-rules-") as tmp:
            home, _ = home_with(tmp, {"driftRules": {"rules": [CALC]}})
            self.assertEqual(drift(home, "apply").returncode, 0)
            target = home / ".config/drift/rules-settings.lua"
            good = target.read_text()
            self.assertIn("Calculator", good)
            (home / ".config/drift/settings.json").write_text(json.dumps({"$version": 1, "driftRules": {"rules": [{"app": "foot"}, dict(CALC, app="foot")]}}))
            r = drift(home, "apply")
            self.assertIn("driftRules.rules[0]", r.stdout)
            self.assertIn("the rules of the last apply stay", r.stdout)
            self.assertEqual(target.read_text(), good)
            (home / ".config/drift/settings.json").write_text(json.dumps({"$version": 1, "driftRules": {"rules": []}}))
            drift(home, "apply")
            self.assertNotIn("Calculator", target.read_text())


@unittest.skipUnless(LUA, "no lua here")
class Module(unittest.TestCase):
    def rules(self, settings):
        """The `window_rule` lines once the module loaded with these settings."""
        with tempfile.TemporaryDirectory(prefix="drift-rules-") as tmp:
            home, hypr = home_with(tmp, settings)
            r = drift(home, "apply")
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            (home / "run").mkdir()
            r = subprocess.run([LUA, str(REPO / "tests/unit/hypr_mock.lua"), str(hypr)], capture_output=True, text=True, timeout=20,
                               env={"PATH": os.environ["PATH"], "HOME": str(home), "DRIFT_MOCK_ROOT": str(home), "XDG_RUNTIME_DIR": str(home / "run")})
        self.assertEqual(r.returncode, 0, r.stderr)
        return [l for l in r.stdout.splitlines() if l.startswith("rule\twindow_rule ")]

    def test_a_rule_from_the_page_comes_after_drifts_own(self):
        lines = self.rules({"driftRules": {"rules": [CALC]}})
        mine = [n for n, l in enumerate(lines) if "Calculator$}" in l and "size=" in l]
        self.assertEqual(len(mine), 1, lines)
        self.assertEqual(mine[0], len(lines) - 1)
        self.assertIn("center=true", lines[-1])
        self.assertIn("float=true", lines[-1])

    def test_a_workspace_name_is_its_id(self):
        lines = self.rules({"driftRules": {"rules": [dict(CALC, place="", workspace="web"), dict(CALC, place="", workspace="other")]},
                            "driftWorkspaces": {"monitors": [{"desc": "mock", "names": ["web"]}]}})
        self.assertIn("workspace=21", lines[-2])
        self.assertIn("workspace=name:other", lines[-1])

    def test_unknown_fields_are_not_passed_on(self):
        with tempfile.TemporaryDirectory(prefix="drift-rules-") as tmp:
            home, hypr = home_with(tmp, {})
            (home / ".config/drift/rules-settings.lua").write_text(
                'return { { match = { class = "^foot$" }, float = true, exec = "rm -rf ~" }, { float = true }, "x" }\n')
            (home / "run").mkdir()
            r = subprocess.run([LUA, str(REPO / "tests/unit/hypr_mock.lua"), str(hypr)], capture_output=True, text=True, timeout=20,
                               env={"PATH": os.environ["PATH"], "HOME": str(home), "DRIFT_MOCK_ROOT": str(home), "XDG_RUNTIME_DIR": str(home / "run")})
        self.assertEqual(r.returncode, 0, r.stderr)
        lines = [l for l in r.stdout.splitlines() if l.startswith("rule\twindow_rule ")]
        self.assertEqual(lines[-1], "rule\twindow_rule {float=true,match={class=^foot$}}")


@unittest.skipUnless(NODE, "no node here")
class SameChecks(unittest.TestCase):
    def test_the_page_and_the_generator_take_the_same_rules(self):
        cases = [CALC, {"app": ""}, {"app": "a\"b", "place": "float"}, dict(CALC, place="sideways"), dict(CALC, size="huge"),
                 dict(CALC, workspace="a b"), dict(CALC, workspace="web"), dict(CALC, pin="yes"), dict(CALC, place="", workspace=""),
                 dict(CALC, place="", workspace="", pin=True), dict(CALC, place="", workspace="", center=True), dict(CALC, title="a'b"),
                 dict(CALC, monitor="Acme U2700 ABC"), {"app": "foot", "place": "tile"}, "x", None]
        src = (REPO / "parts/rules/rules.js").read_text().replace(".pragma library", "")
        js = src + "\nconsole.log(JSON.stringify(JSON.parse(process.argv[1]).map(problem)));"
        r = subprocess.run([NODE, "-e", js, json.dumps(cases)], capture_output=True, text=True, timeout=20)
        self.assertEqual(r.returncode, 0, r.stderr)
        page = [p == "" for p in json.loads(r.stdout)]
        self.assertEqual(page, [A.problem(c) == "" for c in cases])


class Yours(unittest.TestCase):
    def test_rules_in_the_users_lua_are_listed(self):
        with tempfile.TemporaryDirectory(prefix="drift-rules-") as tmp:
            hypr = Path(tmp)
            (hypr / "conf").mkdir()
            (hypr / "hyprland.lua").write_text('require("drift")\nrequire("conf.rules")\n-- hl.window_rule({ match = { class = "^old$" } })\n')
            (hypr / "conf/rules.lua").write_text('hl.window_rule({ match = { class = "^(org\\\\.gnome\\\\.Calculator)$" }, float = true })\n'
                                                 "hl.window_rule({ match = { title = [[^Picture$]] }, pin = true })\n")
            (hypr / "drift").mkdir()
            (hypr / "drift.lua").write_text('hl.window_rule({ match = { class = "^drift$" } })\n')
            r = subprocess.run([sys.executable, str(REPO / "parts/rules/yours.py"), str(hypr)], capture_output=True, text=True, timeout=20)
        self.assertEqual(r.returncode, 0, r.stderr)
        out = json.loads(r.stdout)
        self.assertEqual([(o["file"], o["line"], o["app"]) for o in out],
                         [("~/.config/hypr/conf/rules.lua", 1, "org.gnome.Calculator"), ("~/.config/hypr/conf/rules.lua", 2, "")])


if __name__ == "__main__":
    unittest.main()
