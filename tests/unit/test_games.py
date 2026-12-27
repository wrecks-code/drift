"""drift · Games: hypr/drift/games.lua's game detection on a fake /proc (window classes, SteamAppId in
the environment, launcher and Wine helper programs in the command line, installer titles), and that
the module changes nothing in Hyprland while the part is off. No game, Steam or Wine needed. Needs a `lua`."""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
LUA = shutil.which("lua5.4") or shutil.which("lua")

# pid -> (environ entries, command line arguments): what /proc/<pid>/ holds.
PROCS = {
    100: (["HOME=/home/u", "SteamAppId=570", "SteamGameId=570"], ["/games/dota/game/bin/linuxsteamrt64/dota2"]),
    101: (["HOME=/home/u"], ["/usr/bin/firefox"]),
    102: (["SteamAppId="], ["/usr/bin/thing"]),
    103: (["WINEPREFIX=/p"], ["C:\\Program Files (x86)\\Battle.net\\Battle.net Launcher.exe --exec=x"]),
    104: (["SteamAppId=2357570"], ["C:\\windows\\system32\\explorer.exe /desktop"]),
    105: (["SteamAppId=1"], ["/usr/bin/wine64-preloader", "/p/drive_c/windows/system32/winedevice.exe"]),
    106: (["SteamAppId=1"], ["Z:\\games\\Overwatch\\Overwatch.exe"]),
    107: (["SteamAppId=1"], ["Z:\\games\\SecretAgent.exe"]),
    108: ([], ["C:\\Program Files (x86)\\Ubisoft\\Ubisoft Game Launcher\\UbisoftConnect.exe"]),
    109: ([], ["c:\\windows\\system32\\conhost.exe", "--headless"]),
    110: ([], ["C:\\Program Files\\Epic Games\\Launcher\\Portal\\Binaries\\Win64\\EpicGamesLauncher.exe"]),
}


@unittest.skipUnless(LUA, "no lua here")
class Games(unittest.TestCase):
    def run_config(self, user, games=None, procs=PROCS, module=None, store=None, left=None):
        """The mock's output lines for a config `require("drift")` + `user`. games: the driftGames
        values, then `drift apply` (None: no settings, no generated file). store: more settings
        groups ({"driftWorkspaces": …}). module: games.lua's text instead of the repo's. left: drift-games-want as an earlier config left it."""
        with tempfile.TemporaryDirectory(prefix="drift-games-") as tmp:
            home = Path(tmp)
            hypr = home / ".config/hypr"
            hypr.mkdir(parents=True)
            shutil.copy(REPO / "hypr/drift.lua", hypr / "drift.lua")
            shutil.copytree(REPO / "hypr/drift", hypr / "drift")
            if module is not None:
                (hypr / "drift/games.lua").write_text(module)
            (hypr / "hyprland.lua").write_text('require("drift")\n' + user)
            (home / ".config/drift").mkdir()
            (home / ".config/drift/off").write_text("")
            env = {"PATH": os.environ["PATH"], "HOME": str(home), "DRIFT_HOME": str(home)}
            if games is not None:
                (home / ".config/drift/settings.json").write_text(json.dumps({"$version": 1, "driftGames": games, **(store or {})}))
                a = subprocess.run([sys.executable, str(REPO / "bin/drift"), "apply"], capture_output=True, text=True, timeout=60, env=env)
                self.assertEqual(a.returncode, 0, a.stdout + a.stderr)
                self.generated = (home / ".config/drift/games-settings.lua").read_text()
            for pid, (environ, argv) in procs.items():
                d = home / "proc" / str(pid)
                d.mkdir(parents=True)
                (d / "environ").write_bytes(b"".join(e.encode() + b"\0" for e in environ))
                (d / "cmdline").write_bytes(b"".join(a.encode() + b"\0" for a in argv))
            run = home / "run"
            run.mkdir()
            if left is not None:
                (run / "drift-games-want").write_text(left)
            r = subprocess.run([LUA, str(REPO / "tests/unit/hypr_mock.lua"), str(hypr)], capture_output=True, text=True, timeout=20,
                               env={"PATH": os.environ["PATH"], "HOME": str(home), "DRIFT_MOCK_ROOT": str(home), "XDG_RUNTIME_DIR": str(run)})
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertNotIn("!error", r.stdout)
            # The sandbox's path and the file names made from it differ between runs.
            return [re.sub(r"drift-free-keys-[0-9a-f]+", "drift-free-keys-N", l.replace(str(home), "~")) for l in r.stdout.splitlines()]

    def detect(self, windows, **kw):
        """{label: "<is_game> <why>"} for windows {label: {class, title, pid}}."""
        calls = "".join(f'w = {{ class = {json.dumps(w.get("class", ""))}, title = {json.dumps(w.get("title", ""))}, pid = {w.get("pid", 0)} }}\n'
                        f'g, why = games.is_game(w)\nprint("got\\t{label}\\t" .. tostring(g) .. " " .. tostring(why))\n'
                        for label, w in windows.items())
        lines = self.run_config('local games = require("drift.games")\nlocal w, g, why\n' + calls, **kw)
        return {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}

    def test_classes(self):
        got = self.detect({
            "proton": {"class": "steam_app_1245620"},
            "default": {"class": "steam_app_default"},
            "no digits": {"class": "steam_app_"},
            "letters": {"class": "steam_app_12x"},
            "prefix": {"class": "xsteam_app_12"},
            "steam itself": {"class": "steam"},
            "browser": {"class": "firefox", "pid": 101},
        })
        self.assertEqual(got, {"proton": "true class", "default": "true class", "no digits": "false nil", "letters": "false nil",
                               "prefix": "false nil", "steam itself": "false nil", "browser": "false nil"})

    def test_steam_app_id_in_the_environment(self):
        got = self.detect({
            "native": {"class": "dota2", "pid": 100},
            "empty id": {"class": "thing", "pid": 102},
            "no process": {"class": "x", "pid": 999},
            "no pid": {"class": "x"},
            "game in proton": {"class": "steam_app_1", "pid": 106},
            "a name ending in agent.exe": {"class": "x", "pid": 107},
        })
        self.assertEqual(got, {"native": "true steam", "empty id": "false nil", "no process": "false nil", "no pid": "false nil",
                               "game in proton": "true class", "a name ending in agent.exe": "true steam"})
        lines = self.run_config('local g = require("drift.games")\nprint("got\\t" .. tostring(g.steam_app_id(100)) .. "\\t" .. tostring(g.steam_app_id(101)))\n')
        self.assertIn("got\t570\tnil", lines)

    def test_launchers_and_wine_helpers_are_not_games(self):
        got = self.detect({
            "battle.net launcher": {"class": "steam_app_default", "pid": 103},
            "explorer in a game's prefix": {"class": "steam_app_2357570", "pid": 104},
            "winedevice after the loader": {"class": "steam_app_1", "pid": 105},
            "ubisoft, any case": {"class": "steam_app_default", "pid": 108},
            "conhost": {"class": "steam_app_default", "pid": 109},
            "epic": {"class": "steam_app_default", "pid": 110},
        })
        self.assertEqual(set(got.values()), {"false nil"}, got)
        # Every listed program is recognised, as the start of a path and after a folder.
        names = ["battle.net.exe", "battle.net launcher.exe", "battle.net helper.exe", "agent.exe", "blizzarderror.exe", "epicgameslauncher.exe",
                 "epicwebhelper.exe", "upc.exe", "ubisoftconnect.exe", "uplaywebcore.exe",
                 "explorer.exe", "services.exe", "winedevice.exe", "rundll32.exe", "conhost.exe"]
        procs = {}
        for i, n in enumerate(names):
            procs[200 + i] = (["SteamAppId=1"], [f"C:\\Games\\Some Dir\\{n.upper()}"])
            procs[300 + i] = (["SteamAppId=1"], [f"/opt/x/{n}", "-flag"])
        got = self.detect({str(pid): {"class": "steam_app_default", "pid": pid} for pid in procs}, procs=procs)
        self.assertEqual(set(got.values()), {"false nil"}, got)
        lines = self.run_config('local g = require("drift.games")\nprint("got\\t" .. #g.LAUNCHERS + #g.WINE_HELPERS)\n')
        self.assertIn(f"got\t{len(names)}", lines)

    def test_launcher_and_installer_titles_are_not_games(self):
        got = self.detect({
            "setup": {"class": "steam_app_default", "title": "Setup - Some Game"},
            "installshield": {"class": "steam_app_1", "title": "Some Game - InstallShield Wizard"},
            "setup later in the title": {"class": "steam_app_1", "title": "Game Setup"},
        })
        self.assertEqual(got, {"setup": "false nil", "installshield": "false nil", "setup later in the title": "true class"})

    def test_off_by_default_and_changes_nothing(self):
        # The same as without the module at all: what Hyprland got before drift · Games.
        for games in (None, {}, {"enabled": False}):
            without = sorted(self.run_config("", games=games, module="return {}\n"))
            self.assertEqual(sorted(self.run_config("", games=games)), without, games)
        self.assertIn("enabled = false", self.generated)
        lines = self.run_config('print("got\\t" .. tostring(require("drift.games").enabled))\n', games={})
        self.assertIn("got\tfalse", lines)
        lines = self.run_config('print("got\\t" .. tostring(require("drift.games").enabled))\n', games={"enabled": True})
        self.assertIn("got\ttrue", lines)
        self.assertIn("enabled = true", self.generated)


# Two monitors, the game monitor on the right; the focus on the left.
MONITORS = '{ { name = "DP-1", description = "Left Mon X" }, { name = "DP-2", description = "Centre Mon Y" } }'
ON = {"enabled": True, "monitor": "Centre Mon"}


def lua_windows(windows):
    fields = []
    for w in windows:
        f = ", ".join(f"{k} = {json.dumps(v) if isinstance(v, str) else str(v).lower() if isinstance(v, bool) else v}"
                      for k, v in w.items() if k not in ("at", "size"))
        if "at" in w:
            f += f", at = {{ {w['at'][0]}, {w['at'][1]} }}, size = {{ {w['size'][0]}, {w['size'][1]} }}"
        fields.append("{ " + f + " }")
    return "{ " + ", ".join(fields) + " }"


@unittest.skipUnless(LUA, "no lua here")
class Handling(Games):
    """drift · Games switched on: games, launchers and Wine helpers, the Steam client,
    Wine's tray icons, on the mock's monitors, workspaces and windows."""

    def act(self, steps, workspaces, windows=(), games=ON, store=None, cursor=None, pre="", left=None):
        """{label: what was dispatched} for steps [(label, lua expression returning mock.* output)]."""
        state = (f"mock.state{{ monitors = {MONITORS}, focused = \"DP-1\", workspaces = {{ {workspaces} }}, "
                 f"windows = {lua_windows(windows)}" + (f", cursor = {{ x = {cursor[0]}, y = {cursor[1]} }}" if cursor else "") + " }\n")
        user = pre + state + "".join(f'print("got\\t{label}\\t" .. ({expr}))\n' for label, expr in steps)
        lines = self.run_config(user, games=games, store=store, left=left)
        self.lines = lines
        return {l.split("\t")[1]: l.split("\t", 2)[2] for l in lines if l.startswith("got\t")}

    def open(self, address):
        return f'mock.emit("window.open", mock.window("{address}"))'

    WS = ('{ id = 1, monitor = "DP-1", windows = 1 }, { id = 30, monitor = "DP-2", persistent = true }, '
          '{ id = 31, monitor = "DP-2", windows = 1 }, { id = 33, monitor = "DP-1", windows = 1 }')

    def test_each_game_gets_a_fresh_workspace_on_the_chosen_monitor(self):
        got = self.act([("game", self.open("g1")), ("check", "mock.timers()")], self.WS,
                       [{"address": "g1", "class": "steam_app_1", "title": "Game", "pid": 106, "workspace": 1}])
        # Without drift · Workspaces blocks: the next id above the monitor's highest that nothing has.
        self.assertEqual(got["game"], "lua[window.move({follow=false,window=address:g1,workspace=32}); "
                         "workspace.move({monitor=DP-2,workspace=32}); focus({workspace=32}); "
                         "window.fullscreen({action=set,mode=fullscreen,window=address:g1})]")
        # Checked again after 5 s: not fullscreen (the mock's window has none) gets it again.
        self.assertIn("window.fullscreen({action=set,mode=fullscreen,window=address:g1})", got["check"])
        self.assertIn("rule\twindow_rule {fullscreen=true,match={class=^(steam_app_(\\d+|default))$,"
                      "title=negative:^(|Setup.*|.*InstallShield.*)$},monitor=desc:Centre Mon,suppress_event=fullscreen}", self.lines)

    def test_a_native_steam_game_and_the_block_of_drift_workspaces(self):
        store = {"driftWorkspaces": {"monitors": [{"desc": "Left Mon"}, {"desc": "Centre Mon"}]}}
        got = self.act([("native", self.open("d1"))], '{ id = 121, monitor = "DP-2", windows = 1 }, { id = 122, monitor = "DP-2", windows = 1 }',
                       [{"address": "d1", "class": "dota2", "title": "Dota 2", "pid": 100, "workspace": 1}], store=store)
        self.assertTrue(got["native"].startswith("lua[window.move({follow=false,window=address:d1,workspace=123}); "
                                                 "workspace.move({monitor=DP-2,workspace=123}); focus({workspace=123})"), got)

    def test_a_second_window_of_the_game_joins_it_without_focus(self):
        steps = [("first", self.open("g1")),
                 # The first window is on 32 now.
                 ("second", 'mock.state{ monitors = ' + MONITORS + ', focused = "DP-2", workspaces = { { id = 32, monitor = "DP-2", windows = 1 } }, '
                  'windows = { { address = "g1", class = "steam_app_1", title = "Game", pid = 106, workspace = 32 }, '
                  '{ address = "g2", class = "steam_app_1", title = "Game", pid = 106, workspace = 1 } } } or ' + self.open("g2"))]
        got = self.act(steps, self.WS, [{"address": "g1", "class": "steam_app_1", "title": "Game", "pid": 106, "workspace": 1}])
        self.assertEqual(got["second"], "lua[window.move({follow=false,window=address:g2,workspace=32})]")

    def test_another_game_gets_its_own(self):
        ws = self.WS + ', { id = 32, monitor = "DP-2", windows = 1 }'
        got = self.act([("first", self.open("g1")), ("second", self.open("n1"))], ws,
                       [{"address": "g1", "class": "steam_app_1", "title": "Game", "pid": 106, "workspace": 1},
                        {"address": "n1", "class": "dota2", "title": "Dota 2", "pid": 100, "workspace": 1}])
        self.assertIn("workspace=34", got["first"])
        # Nothing tracks 34 as used in the mock, but the pid differs: a fresh one, not g1's.
        self.assertIn("focus({workspace=34})", got["second"])
        self.assertNotIn("address:g1", got["second"])

    def test_launchers_share_one_workspace_and_stay_windowed(self):
        got = self.act([("first", self.open("l1")), ("menu", self.open("m1"))], self.WS,
                       [{"address": "l1", "class": "steam_app_default", "title": "Battle.net", "pid": 103, "workspace": 1, "floating": False},
                        {"address": "m1", "class": "steam_app_default", "title": "", "pid": 103, "workspace": 1, "floating": True}])
        self.assertEqual(got["first"], "lua[window.fullscreen({action=unset,window=address:l1}); window.move({follow=false,window=address:l1,workspace=32}); "
                         "workspace.move({monitor=DP-2,workspace=32}); focus({workspace=32})]")
        # A floating launcher window (its tray menu) stays where it opens.
        self.assertEqual(got["menu"], "lua[window.fullscreen({action=unset,window=address:m1})]")
        got = self.act([("second", self.open("l2"))], self.WS + ', { id = 32, monitor = "DP-2", windows = 1 }',
                       [{"address": "l1", "class": "steam_app_default", "title": "Battle.net", "pid": 103, "workspace": 32, "floating": False},
                        {"address": "l2", "class": "steam_app_default", "title": "Battle.net Login", "pid": 103, "workspace": 1, "floating": False}])
        self.assertEqual(got["second"], "lua[window.fullscreen({action=unset,window=address:l2}); window.move({follow=false,window=address:l2,workspace=32})]")

    def test_a_wine_helper_hands_fullscreen_back_to_the_game(self):
        got = self.act([("helper", self.open("h1"))], self.WS + ', { id = 32, monitor = "DP-2", windows = 2 }',
                       [{"address": "g1", "class": "steam_app_2357570", "title": "Game", "pid": 106, "workspace": 32},
                        {"address": "h1", "class": "steam_app_2357570", "title": "", "pid": 104, "workspace": 32}])
        self.assertEqual(got["helper"], "lua[window.fullscreen({action=unset,window=address:h1}); "
                         "window.fullscreen({action=set,mode=fullscreen,window=address:g1})]")

    def test_the_focused_monitor_when_none_is_chosen_or_it_is_not_connected(self):
        for monitor in ("", "Gone Mon"):
            got = self.act([("game", self.open("g1"))], self.WS,
                           [{"address": "g1", "class": "steam_app_1", "title": "Game", "pid": 106, "workspace": 1}],
                           games={"enabled": True, "monitor": monitor})
            # DP-1 has 1 and 33: 34.
            self.assertIn("workspace.move({monitor=DP-1,workspace=34})", got["game"], monitor)
            rule = [l for l in self.lines if "fullscreen=true" in l and "steam_app_(" in l]
            self.assertEqual(len(rule), 1)
            self.assertEqual("monitor=" in rule[0], monitor != "", rule)
        self.assertIn("monitor = \"Gone Mon\"", self.generated)

    def test_ordinary_windows_and_switched_off_parts(self):
        win = [{"address": "f1", "class": "firefox", "title": "Firefox", "pid": 101, "workspace": 1},
               {"address": "g1", "class": "steam_app_1", "title": "Game", "pid": 106, "workspace": 1},
               {"address": "s1", "class": "steam", "title": "Steam", "pid": 101, "workspace": 1}]
        got = self.act([("browser", self.open("f1"))], self.WS, win)
        self.assertEqual(got["browser"], "lua[]")
        got = self.act([("game", self.open("g1")), ("steam", self.open("s1"))], self.WS, win,
                       games={**ON, "ownWorkspace": False, "steamWorkspace": False, "wineTray": False})
        self.assertEqual(got, {"game": "lua[]", "steam": "lua[]"})
        self.assertFalse([l for l in self.lines if "xembedsniproxy" in l or "mouse:27" in l or "class=^(steam)$" in l or "steam_app_(" in l])

    def test_steam_client_on_its_own_workspace_dialogs_join_it(self):
        win = [{"address": "s1", "class": "steam", "title": "Steam", "pid": 101, "workspace": 1},
               {"address": "t1", "class": "steam", "title": "notificationtoasts_12_desktop", "pid": 101, "workspace": 1}]
        got = self.act([("main", self.open("s1")), ("toast", self.open("t1"))], self.WS, win)
        self.assertEqual(got["main"], "lua[window.move({follow=false,window=address:s1,workspace=32}); "
                         "workspace.move({monitor=DP-2,workspace=32}); focus({workspace=32})]")
        self.assertEqual(got["toast"], "lua[]")
        got = self.act([("friends", self.open("s2"))], self.WS + ', { id = 32, monitor = "DP-2", windows = 1 }',
                       [{"address": "s1", "class": "steam", "title": "Steam", "pid": 101, "workspace": 32},
                        {"address": "s2", "class": "steam", "title": "Friends List", "pid": 101, "workspace": 1}])
        self.assertEqual(got["friends"], "lua[window.move({follow=false,window=address:s2,workspace=32})]")
        self.assertIn("rule\twindow_rule {float=true,match={class=^(steam)$,title=negative:^(Steam|Steam Big Picture Mode|notificationtoasts_\\d+_desktop)$}}", self.lines)
        self.assertIn("rule\twindow_rule {match={class=^(steam)$,title=negative:^(notificationtoasts_\\d+_desktop)$},monitor=desc:Centre Mon}", self.lines)

    def test_a_game_started_from_steam_gets_another_workspace(self):
        got = self.act([("game", self.open("g1"))], self.WS + ', { id = 32, monitor = "DP-2", windows = 1 }',
                       [{"address": "s1", "class": "steam", "title": "Steam", "pid": 101, "workspace": 32},
                        {"address": "g1", "class": "steam_app_1", "title": "Game", "pid": 106, "workspace": 32}])
        self.assertIn("focus({workspace=34})", got["game"])

    def test_wine_tray_windows_stay_hidden(self):
        tray = {"address": "x1", "class": "xembedsniproxy", "title": "", "pid": 101, "workspace": 1, "floating": True}
        got = self.act([("moved", 'mock.emit("window.move_to_workspace", mock.window("x1"))'), ("later", "mock.timers()")], self.WS, [tray])
        self.assertEqual(got["moved"], "lua[]")
        # The 2 s sweep and the 500 ms look after the move: both put it back.
        self.assertEqual(got["later"], "lua[window.move({follow=false,window=address:x1,workspace=special:tray}); "
                         "window.move({follow=false,window=address:x1,workspace=special:tray})]")
        # The proxy itself is drift-xembedsniproxy.service, which `drift apply` starts: Hyprland starts nothing.
        starts = [l for l in self.lines if l.startswith("start\t") and "xembedsniproxy" in l]
        self.assertEqual(starts, [])
        self.assertTrue(any("match={class=^(xembedsniproxy)$}" in l and "workspace=special:tray silent" in l and "no_focus=true" in l for l in self.lines))
        # An xembedsniproxy window is not a game, whatever its process.
        self.assertEqual(self.act([("open", self.open("x1"))], self.WS, [tray])["open"], "lua[]")

    def test_wine_menus_wait_and_close_on_a_click_outside(self):
        tray = {"address": "x1", "class": "xembedsniproxy", "title": "", "pid": 101, "workspace": 1, "floating": True}
        menu = {"address": "m1", "class": "steam_app_default", "title": "", "pid": 106, "workspace": 1, "floating": True, "at": [100, 100], "size": [200, 300]}
        titled = {**menu, "address": "m2", "title": "Game Window"}
        got = self.act([("sweep", "mock.timers()"), ("inside", 'mock.press("mouse:272")')], self.WS, [tray, menu, titled], cursor=(150, 150))
        self.assertEqual(got["sweep"], "lua[]")  # a menu is open: the container stays for now
        self.assertEqual(got["inside"], "lua[]")
        got = self.act([("outside", 'mock.press("mouse:273")')], self.WS, [tray, menu, titled], cursor=(900, 150))
        self.assertEqual(got["outside"], "lua[window.close({window=address:m1})]")

    def test_apply_writes_every_key(self):
        self.run_config("", games={"enabled": True, "monitor": "desc:Centre Mon", "wineTray": False})
        self.assertIn('monitor = "Centre Mon",', self.generated)
        self.assertIn("wineTray = false,", self.generated)
        self.assertIn("focusedGameFirst = false,", self.generated)
        self.assertIn("ownWorkspace = true,", self.generated)
        self.assertIn("steamWorkspace = true,", self.generated)
        self.run_config("", games={"enabled": True, "monitor": 'bad "quote'})
        self.assertIn('monitor = "",', self.generated)


APPS = "0::/user.slice/user-1000.slice/user@1000.service/app.slice/"


@unittest.skipUnless(LUA, "no lua here")
class FocusedGameFirst(unittest.TestCase):
    """The focused game's units go to drift-games-want, and drift-game-share runs once per change."""
    RUN = 'lua[exec_cmd("$HOME/.local/bin/drift-game-share")]'
    FIRST = {**ON, "focusedGameFirst": True}
    WIN = [{"address": "g1", "class": "steam_app_1", "title": "Game", "pid": 106, "workspace": 1},
           {"address": "g2", "class": "steam_app_1", "title": "Second window", "pid": 106, "workspace": 1},
           {"address": "n1", "class": "dota2", "title": "Dota 2", "pid": 100, "workspace": 1},
           {"address": "l1", "class": "steam_app_default", "title": "Battle.net", "pid": 103, "workspace": 1},
           {"address": "f1", "class": "firefox", "title": "Firefox", "pid": 101, "workspace": 1}]
    CGROUPS = {106: APPS + "app-a.scope", 100: APPS + "app-steam.slice/app-steam-7.scope/inner", 103: APPS + "app-l.scope", 101: APPS + "app-f.scope"}

    def act(self, steps, cgroups=CGROUPS, games=FIRST, left=None):
        """Handling's act; the config itself writes the fake /proc's cgroup files."""
        pre = "local function put(p, t) local f = assert(io.open(p, 'w')) f:write(t) f:close() end\n"
        pre += "".join(f"put('/proc/{p}/cgroup', {json.dumps(c)} .. '\\n')\n" for p, c in cgroups.items())
        pre += ("function wants() local f = io.open(os.getenv('XDG_RUNTIME_DIR') .. '/drift-games-want') if not f then return 'no file' end "
                "local t = f:read('a') f:close() return (t:gsub('\\n', ' ')) end\n")
        h = Handling("test_classes")
        got = h.act(steps, Handling.WS, self.WIN, games=games, pre=pre, left=left)
        self.lines = h.lines
        return got

    def focus(self, address):
        return f'mock.focus({json.dumps(address) if address else "nil"}) .. " " .. wants()'

    def test_the_share_follows_the_focus(self):
        got = self.act([("game", self.focus("g1")), ("its second window", self.focus("g2")), ("nested", self.focus("n1")), ("browser", self.focus("f1")),
                        ("launcher", self.focus("l1")), ("game again", self.focus("g1")), ("nothing", self.focus(None))])
        self.assertEqual(got, {"game": self.RUN + " app-a.scope ", "its second window": "lua[] app-a.scope ",
                               # Every level below app.slice, nothing inside the scope.
                               "nested": self.RUN + " app-steam.slice app-steam-7.scope ", "browser": self.RUN + " ",
                               "launcher": "lua[] ", "game again": self.RUN + " app-a.scope ", "nothing": self.RUN + " "})

    def test_a_game_without_a_unit_of_its_own_is_left_alone(self):
        for cgroup in ("0::/user.slice/user-1000.slice/session-2.scope", APPS.replace("app.slice", "session.slice") + "x.service",
                       APPS + "app-x.slice", APPS + "odd/app-x.scope", "0::/"):
            got = self.act([("game", self.focus("g1"))], cgroups={106: cgroup})
            self.assertEqual(got["game"], "lua[] no file", cgroup)

    def test_a_reload_and_what_an_earlier_config_left(self):
        # No game has the focus (or the switch went off): given back at the load itself.
        for games in (self.FIRST, ON, {"enabled": False}):
            got = self.act([("now", "wants()"), ("game", self.focus("g1"))], games=games, left="app-a.scope\n")
            self.assertEqual(got, {"now": "", "game": (self.RUN + " app-a.scope ") if games is self.FIRST else "lua[] "}, games)

    def test_only_when_switched_on(self):
        for games in (ON, {**self.FIRST, "enabled": False}):
            got = self.act([("game", self.focus("g1"))], games=games)
            self.assertEqual(got["game"], "lua[] no file")
            self.assertFalse([l for l in self.lines if "drift-game-share" in l or "on window.active" in l])


class GameShare(unittest.TestCase):
    """drift-game-share with a systemctl that keeps the weights in a file."""
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix="drift-share-"))
        self.addCleanup(shutil.rmtree, self.dir)
        (self.dir / "bin").mkdir()
        fake = self.dir / "bin/systemctl"
        fake.write_text(f"""#!{sys.executable}
import json, sys
p = {str(self.dir / "weights.json")!r}
w = json.load(open(p))
a = sys.argv[1:]
unit = a[a.index("--") + 1]
if a[1] == "show":
    print(w.get(unit, "[not set]") or "[not set]")
elif unit not in w:
    sys.exit(1)
else:
    assert a[1:3] == ["set-property", "--runtime"], a
    w[unit] = a[-1].removeprefix("CPUWeight=")
    json.dump(w, open(p, "w"))
""")
        fake.chmod(0o755)

    def weights(self, new=None):
        p = self.dir / "weights.json"
        if new is not None:
            p.write_text(json.dumps(new))
        return json.loads(p.read_text())

    def share(self, *units):
        (self.dir / "drift-games-want").write_text("".join(u + "\n" for u in units))
        r = subprocess.run([str(REPO / "parts/games/drift-game-share")], capture_output=True, text=True, timeout=20,
                           env={"PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}", "XDG_RUNTIME_DIR": str(self.dir)})
        self.assertEqual((r.returncode, r.stdout, r.stderr), (0, "", ""))
        return self.weights()

    def raised(self):
        return (self.dir / "drift-games-raised").read_text()

    def test_raised_and_given_back(self):
        self.weights({"a.scope": "", "b.scope": "50", "other.scope": "70"})
        self.assertEqual(self.share("a.scope"), {"a.scope": "1000", "b.scope": "50", "other.scope": "70"})
        # The same again (a second run, a reload): the note keeps the first weight.
        self.assertEqual(self.share("a.scope")["a.scope"], "1000")
        self.assertEqual(self.share("b.scope"), {"a.scope": "", "b.scope": "1000", "other.scope": "70"})
        self.assertEqual(self.share(), {"a.scope": "", "b.scope": "50", "other.scope": "70"})
        self.assertEqual(self.raised(), "")

    def test_what_somebody_else_set_stays(self):
        self.weights({"big.scope": "5000", "idle.scope": "idle", "a.scope": ""})
        self.assertEqual(self.share("big.scope", "idle.scope", "a.scope"), {"big.scope": "5000", "idle.scope": "idle", "a.scope": "1000"})
        self.weights({"big.scope": "5000", "idle.scope": "idle", "a.scope": "300"})
        self.assertEqual(self.share()["a.scope"], "300")

    def test_a_game_that_quit(self):
        self.weights({"a.scope": ""})
        self.share("a.scope")
        self.weights({})
        self.assertEqual(self.share(), {})
        self.assertEqual(self.raised(), "")
        self.assertEqual(self.share("gone.scope"), {})
        # A new unit of the same name is raised anew.
        self.weights({"gone.scope": ""})
        self.assertEqual(self.share("gone.scope"), {"gone.scope": "1000"})
        self.assertEqual(self.raised(), "gone.scope -\n")


class WineTrayUnit(unittest.TestCase):
    """drift-xembedsniproxy.service runs while ~/.config/drift/wine-tray is there, which apply
    writes while the module and its tray switch are on, and apply starts or stops the unit."""
    def test_the_file_and_the_unit_follow_the_switches(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location("games_apply", REPO / "parts/games/apply.py")
        g = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(g)
        on = {"enabled": True, "ownWorkspace": True, "steamWorkspace": True, "monitor": "", "wineTray": True, "focusedGameFirst": False}
        self.assertTrue(g.generate(on, repr)["wine-tray"])
        self.assertEqual(g.units(on), [("start", "drift-xembedsniproxy.service")])
        for off in ({**on, "wineTray": False}, {**on, "enabled": False}):
            self.assertIsNone(g.generate(off, repr)["wine-tray"])
            self.assertEqual(g.units(off), [("stop", "drift-xembedsniproxy.service")])
        unit = (REPO / "systemd/drift-xembedsniproxy.service").read_text()
        self.assertIn("ConditionPathExists=%h/.config/drift/wine-tray", unit)
        self.assertIn("ExecStart=%h/.local/bin/drift-wine-tray", unit)


class GonePart(unittest.TestCase):
    """The part Achievements is gone: an update takes its settings and its file along (the unit and the
    links go as stale links of `drift install`)."""
    def test_its_settings_go_whole(self):
        sys.path.insert(0, str(REPO / "bin"))
        from drift_lib.registry import registry
        from drift_lib.settings import declared_migrations, due_migrations, known_keys, run_migrations, unread_keys
        reg = registry()
        steps = declared_migrations(reg)
        old = {"enabled": True, "sound": "chime", "volume": 60, "rareBelow": 5, "size": "large", "monitors": "all", "monitor": ""}
        store = {"$version": 13, "driftAchievements": old, "driftGames": {"enabled": True}}
        run_migrations(store, due_migrations(steps, 13))
        self.assertEqual(store, {"$version": 13, "driftGames": {"enabled": True}})
        self.assertEqual(unread_keys(store, known_keys(reg, Path("/nonexistent")), steps), [])

    def test_its_file_is_removed(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location("games_apply", REPO / "parts/games/apply.py")
        g = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(g)
        self.assertIsNone(g.generate({"enabled": True, "ownWorkspace": True, "steamWorkspace": True, "monitor": "", "wineTray": True, "focusedGameFirst": False}, repr)["achievements-on"])


if __name__ == "__main__":
    unittest.main()
