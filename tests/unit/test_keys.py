"""Settings → Keys: the keys added on the page (parts/keys/apply.py → keys-settings.lua →
hypr/drift/keys.lua, against tests/unit/hypr_mock.lua), `drift keys --json` with a stand-in hyprctl,
and Drift's own key list (`drift docs`). The Lua parts need a `lua`."""
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock
from pathlib import Path

REPO = Path(__file__).parents[2]
LUA = shutil.which("lua5.4") or shutil.which("lua")
sys.path.insert(0, str(REPO / "bin"))

spec = importlib.util.spec_from_file_location("keys_apply", REPO / "parts/keys/apply.py")
A = importlib.util.module_from_spec(spec)
spec.loader.exec_module(A)


def drift(home, *args, path=None):
    env = {"PATH": f"{path}:{os.environ['PATH']}" if path else os.environ["PATH"], "HOME": str(home), "DRIFT_HOME": str(home)}
    return subprocess.run([sys.executable, str(REPO / "bin/drift"), *args], capture_output=True, text=True, timeout=60, env=env)


class Apply(unittest.TestCase):
    def test_one_spelling_for_a_key(self):
        self.assertEqual(A.key_spec("shift+super + b"), "SUPER + SHIFT + B")
        self.assertEqual(A.key_spec("CONTROL + ALT + Delete"), "CTRL + ALT + Delete")
        self.assertEqual(A.key_spec("XF86AudioPlay"), "XF86AudioPlay")
        self.assertEqual(A.key_spec("SUPER + code:59"), "SUPER + code:59")
        self.assertEqual(A.key_spec("SUPER + mouse_down"), "SUPER + mouse_down")
        for bad in ("", "SUPER", "SUPER + ", "SUPER + B + C", "SUPER + a\"b", "SUPER + SUPER + B", 3, None, "SUPER + mouse:272"):
            self.assertIsNone(A.key_spec(bad), bad)

    def test_entries_checked(self):
        binds, problems = A.checked([
            {"key": "super+b", "action": "app", "arg": "firefox.desktop", "description": "Firefox"},
            {"key": "SUPER + C", "action": "close", "arg": "ignored"},
            {"key": "SUPER + B", "action": "close"},  # the key again: the first one stays
            {"key": "SUPER + D", "action": "explode"},
            {"key": "SUPER + E", "action": "command", "arg": "a\nb"},
            {"key": "SUPER + F", "action": "workspace", "arg": "web"},
            {"key": "SUPER + G", "action": "app", "arg": "x; rm -rf ~"},
            "junk",
        ])
        self.assertEqual(binds, [
            {"key": "SUPER + B", "action": "app", "arg": "firefox", "description": "Firefox"},
            {"key": "SUPER + C", "action": "close", "arg": "", "description": "close window"},
            {"key": "SUPER + F", "action": "workspace", "arg": "web", "description": "workspace web"},
        ])
        self.assertEqual(len(problems), 5, problems)
        self.assertEqual(A.checked("not a list"), ([], []))

    def test_app_shortcuts_checked(self):
        """A portal shortcut "<app id>:<id>"; Drift's own and a bare name are refused."""
        with mock.patch.object(A, "shortcut_description", return_value="Push to talk"):
            binds, problems = A.checked([
                {"key": "SUPER + T", "action": "appShortcut", "arg": "org.mumble.Mumble:ptt"},
                {"key": "SUPER + U", "action": "appShortcut", "arg": "driftbar:popout"},
                {"key": "SUPER + I", "action": "appShortcut", "arg": "nocolon"},
            ])
        self.assertEqual(binds, [{"key": "SUPER + T", "action": "appShortcut", "arg": "org.mumble.Mumble:ptt", "description": "Push to talk"}])
        self.assertEqual(len(problems), 2, problems)

    def test_an_empty_description_follows_the_action(self):
        """Only what the user typed is stored; the text is made where the bind is written, so
        a key with none names its current action, an app by its desktop entry's name."""
        with tempfile.TemporaryDirectory() as tmp:
            apps = Path(tmp) / "applications"
            apps.mkdir()
            (apps / "org.mozilla.firefox.desktop").write_text("[Desktop Entry]\nName=Firefox\n\n[Desktop Action new]\nName=New Window\n")
            # drift_lib.paths reads XDG_DATA_HOME once, at its import: in a batch another test file
            # imported it first, so the data home is set on the module, not in the environment.
            from drift_lib import paths
            with mock.patch.object(paths, "DATA_HOME", Path(tmp)), mock.patch.dict(os.environ, {"XDG_DATA_DIRS": str(Path(tmp) / "none")}):
                binds, _ = A.checked([
                    {"key": "SUPER + B", "action": "app", "arg": "org.mozilla.firefox", "description": ""},
                    {"key": "SUPER + C", "action": "app", "arg": "chromium"},
                    {"key": "SUPER + 3", "action": "moveToWorkspace", "arg": "3", "description": "  "},
                    {"key": "SUPER + T", "action": "command", "arg": "foot", "description": "terminal"},
                    {"key": "SUPER + L", "action": "launcher"},
                    {"key": "SUPER + N", "action": "none"},
                ])
        self.assertEqual([b["description"] for b in binds],
                         ["Firefox", "chromium", "window to workspace 3", "terminal", "launcher", ""])

    def test_the_same_actions_everywhere(self):
        lua = set(re.findall(r"^\t(\w+) = ", (REPO / "hypr/drift/keys.lua").read_text(), re.M))
        js = set(re.findall(r'\{ id: "(\w+)", kind:', (REPO / "parts/keys/keys.js").read_text()))
        self.assertEqual(set(A.ACTIONS), js)
        self.assertEqual(set(A.ACTIONS), lua)

    def test_drift_apply_writes_the_lua(self):
        with tempfile.TemporaryDirectory(prefix="drift-keys-") as tmp:
            home = Path(tmp)
            (home / ".config/drift").mkdir(parents=True)
            (home / ".config/drift/settings.json").write_text(json.dumps({"$version": 1, "driftKeys": {"binds": [
                {"key": "SUPER + B", "action": "command", "arg": 'notify-send "a \\\\ b"', "description": "say ä"},
                {"key": "SUPER +", "action": "close"}]}}))
            r = drift(home, "apply")
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            self.assertIn("driftKeys.binds[1]", r.stdout)
            text = (home / ".config/drift/keys-settings.lua").read_text()
        self.assertTrue(text.startswith("-- generated by drift apply"))
        self.assertIn('key = "SUPER + B", action = "command"', text)
        if LUA:
            r = subprocess.run([LUA, "-e", "local t = (load(io.read('a')))(); print(#t, t[1].arg, t[1].description)"],
                               input=text, capture_output=True, text=True, timeout=10)
            self.assertEqual(r.stdout.strip(), '1\tnotify-send "a \\\\ b"\tsay ä')


@unittest.skipUnless(LUA, "no lua here")
class Module(unittest.TestCase):
    FREE = """
local cmd
local real = hl.exec_cmd
hl.exec_cmd = function(c) if c:find("drift.free_keys", 1, true) then cmd = c end end
mock.emit("config.reloaded", nil)
hl.exec_cmd = real
local file = cmd and cmd:match([[drift%.free_keys%("(.-)"%)]])
local f = io.open(file, "w")
f:write(DUMP)
f:close()
drift.free_keys(file)
"""

    def load(self, binds, before="", dump="[\\n]", all_lines=False):
        """{key: bind line} once the module loaded with these page keys and Hyprland reported `dump`."""
        with tempfile.TemporaryDirectory(prefix="drift-keys-") as tmp:
            home = Path(tmp)
            hypr = home / ".config/hypr"
            shutil.copytree(REPO / "hypr/drift", hypr / "drift")
            shutil.copy(REPO / "hypr/drift.lua", hypr / "drift.lua")
            (hypr / "hyprland.lua").write_text(before + 'require("drift")\n' + self.FREE.replace("DUMP", json.dumps(dump)))
            for s in ("launcher", "clipboard", "overview", "power", "osd", "bar", "settings"):
                (home / ".config/quickshell" / s).mkdir(parents=True)
                (home / ".config/quickshell" / s / "shell.qml").touch()
            (home / ".config/drift").mkdir(parents=True)
            (home / ".config/drift/settings.json").write_text(json.dumps({"$version": 1, "driftKeys": {"binds": binds}}))
            r = drift(home, "apply")
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            (home / "run").mkdir()
            r = subprocess.run([LUA, str(REPO / "tests/unit/hypr_mock.lua"), str(hypr)], capture_output=True, text=True, timeout=20,
                               env={"PATH": os.environ["PATH"], "HOME": str(home), "DRIFT_MOCK_ROOT": str(home), "XDG_RUNTIME_DIR": str(home / "run")})
        self.assertEqual(r.returncode, 0, r.stderr)
        lines = [l for l in r.stdout.splitlines() if l.startswith("bind\t")]
        if all_lines:
            return lines
        binds = {l.split("\t")[1]: l for l in lines}
        self.assertEqual(len(binds), len(lines), "a key bound twice")
        return binds

    def test_a_key_added_on_the_page_is_bound(self):
        binds = self.load([{"key": "SUPER + B", "action": "app", "arg": "firefox", "description": "Firefox"},
                           {"key": "SUPER + SHIFT + W", "action": "workspace", "arg": "web", "description": ""},
                           {"key": "ALT + F2", "action": "command", "arg": "foot -e htop", "description": "htop"}])
        self.assertIn("exec_cmd(gtk-launch firefox)", binds["SUPER + B"])
        self.assertTrue(binds["SUPER + B"].endswith("\tFirefox"))
        self.assertIn("focus({workspace=web})", binds["SUPER + SHIFT + W"])
        self.assertIn("exec_cmd(foot -e htop)", binds["ALT + F2"])

    def test_an_app_shortcut_is_pressed_and_released(self):
        """The app's portal shortcut on the press and again on the release (push-to-talk)."""
        lines = self.load([{"key": "SUPER + T", "action": "appShortcut", "arg": "org.mumble.Mumble:ptt", "description": "Talk"}], all_lines=True)
        mine = [l.split("\t") for l in lines if l.split("\t")[1] == "SUPER + T"]
        self.assertEqual(len(mine), 2, mine)
        press, release = mine
        self.assertIn("global(org.mumble.Mumble:ptt)", press[3])
        self.assertNotIn("release", press[2])
        self.assertEqual(press[4], "Talk")
        self.assertIn("global(org.mumble.Mumble:ptt)", release[3])
        self.assertIn("release", release[2].split(","))
        self.assertTrue(release[4].startswith("internal:"), "the page and drift keys list it once")

    def test_scratchpad_actions(self):
        """Show scratchpad and Move to scratchpad as page actions."""
        binds = self.load([{"key": "SUPER + F9", "action": "scratchpad", "description": ""},
                           {"key": "SUPER + F10", "action": "moveToScratchpad", "description": ""}])
        self.assertIn("workspace.toggle_special(scratchpad)", binds["SUPER + F9"])
        self.assertTrue(binds["SUPER + F9"].endswith("\tshow the scratchpad"))
        self.assertIn("special:scratchpad", binds["SUPER + F10"])

    def test_a_page_key_takes_drifts_key(self):
        # Super+V is the clipboard's (a plain bind), Super+Q a basic window key (bind_free): both go
        # to the page's key; "none" only frees one.
        binds = self.load([{"key": "SUPER + V", "action": "launcher", "description": "launcher"},
                           {"key": "SUPER + Q", "action": "command", "arg": "true", "description": ""},
                           {"key": "SUPER + X", "action": "none", "description": ""}])
        self.assertIn("global(driftlauncher:toggle-", binds["SUPER + V"])
        self.assertNotIn("clipboard", binds["SUPER + V"])
        self.assertIn("exec_cmd(true)", binds["SUPER + Q"])
        self.assertNotIn("SUPER + X", binds)
        self.assertIn("SUPER + N", binds, "the other keys stay")

    def test_keys_in_the_users_own_lua_are_left_alone(self):
        # Bound before the include: the page's key unbinds Drift's spelling of it, Hyprland's own
        # list (the dump) then has the page's, so bind_free leaves it be. A file the user writes is
        # never touched (nothing here writes under ~/.config/hypr but the test).
        binds = self.load([{"key": "SUPER + T", "action": "command", "arg": "foot", "description": ""}],
                          dump='[{"modmask": 64, "key": "T", "submap": ""}\\n]')
        self.assertIn("exec_cmd(foot)", binds["SUPER + T"])


class Listing(unittest.TestCase):
    HYPRCTL = """#!/bin/sh
cat "$HOME/binds.json"
"""

    def listing(self, dump, binds=(), user=None):
        with tempfile.TemporaryDirectory(prefix="drift-keys-") as tmp:
            home = Path(tmp)
            stubs = home / "stubs"
            stubs.mkdir()
            (stubs / "hyprctl").write_text(self.HYPRCTL)
            (stubs / "hyprctl").chmod(0o755)
            (home / "binds.json").write_text(json.dumps(dump))
            (home / ".config/drift").mkdir(parents=True)
            (home / ".config/drift/settings.json").write_text(json.dumps({"driftKeys": {"binds": list(binds)}}))
            (home / ".config/hypr/conf").mkdir(parents=True)
            (home / ".config/hypr/hyprland.lua").write_text('require("conf.binds")\nrequire("drift")\n')
            (home / ".config/hypr/conf/binds.lua").write_text(user or "")
            # Not required by hyprland.lua: never read.
            (home / ".config/hypr/old.lua").write_text('hl.bind("SUPER + Z", hl.dsp.exit())\n')
            r = drift(home, "keys", "--json", path=stubs)
        self.assertEqual(r.returncode, 0, r.stderr)
        return json.loads(r.stdout)

    @staticmethod
    def bind(mask, key, desc="", keycode=0):
        return {"modmask": mask, "key": key, "keycode": keycode, "description": desc, "submap": "", "dispatcher": "__lua", "arg": "1"}

    def test_where_each_key_comes_from(self):
        user = ('hl.bind("SUPER + T", hl.dsp.exec_cmd("ghostty"))\n'
                '-- hl.bind("SUPER + Y", hl.dsp.exit())\n'
                'hl.bind("SUPER + E", hl.dsp.exec_cmd("nautilus"), { description = "file manager" })\n')
        dump = [self.bind(64, "T"), self.bind(64, "E", "file manager"), self.bind(64, "V", "clipboard history"),
                self.bind(64, "B", "Firefox"), self.bind(65, "H"), self.bind(64, "SUPER_L", "internal: x"),
                self.bind(0, "", "play / pause"), self.bind(64, "1", "workspace 1")]
        out = self.listing(dump, [{"key": "SUPER + B", "action": "app", "arg": "firefox", "description": "Firefox"}], user)
        by = {(b["key"], b["source"]): b for b in out["binds"]}
        self.assertTrue(out["live"])
        self.assertEqual(by[("Super+T", "config")]["where"], "~/.config/hypr/conf/binds.lua:1")
        self.assertEqual(by[("Super+T", "config")]["what"], "run ghostty")
        # Drift's words, but the user's line has the key and Drift's basic key yields to it.
        self.assertEqual(by[("Super+E", "config")]["where"], "~/.config/hypr/conf/binds.lua:3")
        self.assertEqual(by[("Super+V", "drift")]["section"], "Panels")
        self.assertEqual(by[("Super+B", "page")]["page"], 0)
        self.assertEqual(by[("Super+Shift+H", "other")]["section"], "Yours")
        # A keycode bind, which Hyprland lists without its key, found by its description.
        self.assertIn(("Play/pause", "drift"), by)
        # A Drift key whose words a setting changed ("of the monitor" or not) is still Drift's.
        self.assertEqual(by[("Super+1", "drift")]["section"], "Workspaces")
        self.assertFalse([b for b in out["binds"] if b["description"].startswith("internal:")])
        self.assertFalse([b for b in out["binds"] if b["key"] == "Super+Z"])
        sections = [b["section"] for b in out["binds"]]
        self.assertEqual(sections, sorted(sections, key=["Panels", "Windows", "Workspaces", "Apps", "Media", "Screenshots", "Accessibility", "Session", "Laptop", "Yours"].index))

    def test_a_key_bound_twice_is_named(self):
        dump = [self.bind(64, "V", "clipboard history"), self.bind(64, "V")]
        out = self.listing(dump, user='hl.bind("SUPER + V", hl.dsp.exec_cmd("x"))\n')
        self.assertEqual(out["conflicts"], ["64:v"])
        self.assertEqual(sorted(b["source"] for b in out["binds"]), ["config", "drift"])

    def test_without_hyprland_the_configured_keys(self):
        with tempfile.TemporaryDirectory(prefix="drift-keys-") as tmp:
            home = Path(tmp)
            stubs = home / "stubs"
            stubs.mkdir()
            (stubs / "hyprctl").write_text("#!/bin/sh\nexit 1\n")
            (stubs / "hyprctl").chmod(0o755)
            r = drift(home, "keys", "--json", path=stubs)
        out = json.loads(r.stdout)
        self.assertFalse(out["live"])
        self.assertTrue(out["problems"])
        self.assertIn("Super+V", [b["key"] for b in out["binds"]])


@unittest.skipUnless(LUA, "no lua here")
class DriftList(unittest.TestCase):
    def test_every_drift_key_has_a_description_and_a_group(self):
        from drift_lib import keys
        listed = keys.module_keys()
        self.assertGreater(len(listed), 60)
        for k in listed:
            self.assertTrue(k["description"].strip(), k)
            self.assertIn(k["section"], keys.SECTIONS, k)
        self.assertIn({"key": "SUPER + F1", "description": "every key (Settings → Keys)", "section": "Panels"}, listed)

    def test_the_key_table_rows(self):
        from drift_lib import keys
        table = keys.keys_table(keys.module_keys())
        self.assertNotIn("internal:", table)
        self.assertIn("| Workspaces | `Super+1` … `Super+9` | workspace 1 … 9 of the monitor |", table)
        self.assertIn("| Windows | `Super+left/right/up/down/H/L/K/J` | focus the window that way |", table)


if __name__ == "__main__":
    unittest.main()
