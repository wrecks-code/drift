"""Drift's Hyprland module (hypr/drift.lua + hypr/drift/) loaded against a stand-in for `hl`: which
keys exist with which parts, that a user config can override them, what starts, and that the
hypr-settings.lua and input-settings.lua `drift apply` writes load and take effect. Needs a `lua`."""
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
LUA = shutil.which("lua5.4") or shutil.which("lua")
PARTS = [dict(json.loads(f.read_text()), id=f.parent.name) for f in sorted((REPO / "parts").glob("*/part.json"))]
SURFACES = [p["qs"] for p in PARTS if p.get("qs")]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import partlua  # noqa: E402


@unittest.skipUnless(LUA, "no lua here")
class Module(unittest.TestCase):
    def load(self, surfaces=SURFACES, off="", user="", env=None, settings=None, idle=None,
             monitors=None, lid=None, runtime=None, workspaces=None, input=None, store=None, generated=None, touchpads=(), tools=None, on_path=(), root=None, sockets=()):
        """(binds {key: line}, start commands, all lines) of a config that includes the module.
        settings: the driftHypr values in settings.json, input the driftInput ones, idle the driftIdle ones,
        workspaces the driftWorkspaces ones, then `drift apply` (all None: no apply). store: a whole
        settings.json instead, `drift migrate` before the apply, the result in self.store. generated:
        {file: text} in ~/.config/drift/ instead of an apply. monitors: names; lid: "open"/"closed" in /proc/acpi (None: no ACPI
        lid); runtime: {file: text} in $XDG_RUNTIME_DIR, read back into self.runtime afterwards;
        touchpads: kernel device names in /proc/bus/input/devices, next to a mouse. tools: {name: sh script}
        in ~/.local/bin; on_path: names of programs on the PATH the session has; root: {path: text} under the
        stand-in for / (/proc, /sys)."""
        with tempfile.TemporaryDirectory(prefix="drift-hypr-") as tmp:
            home = Path(tmp)
            hypr = home / ".config/hypr"
            hypr.mkdir(parents=True)
            shutil.copy(REPO / "hypr/drift.lua", hypr / "drift.lua")
            shutil.copytree(REPO / "hypr/drift", hypr / "drift")
            (hypr / "hyprland.lua").write_text('require("drift")\n' + user)
            for s in surfaces:
                (home / ".config/quickshell" / s).mkdir(parents=True)
                (home / ".config/quickshell" / s / "shell.qml").touch()
            (home / ".local/bin").mkdir(parents=True)
            (home / ".local/bin/drift-autostart").touch()
            for name, script in (tools or {}).items():
                (home / ".local/bin" / name).write_text(f"#!/bin/sh\n{script}\n")
                (home / ".local/bin" / name).chmod(0o755)
            (home / "usr/bin").mkdir(parents=True)
            for name in on_path:
                (home / "usr/bin" / name).write_text("#!/bin/sh\n")
                (home / "usr/bin" / name).chmod(0o755)
            (home / ".config/drift").mkdir()
            (home / ".config/drift/off").write_text(off)
            # The parts' keys and layers (part.json), as `drift apply` and `drift install` write them.
            generated = {"parts.lua": partlua.text(), **(generated or {})}
            for name, text in generated.items():
                (home / ".config/drift" / name).write_text(text)
            # The system's keyboard layout is this one, whatever the machine's is.
            (home / "system").mkdir()
            (home / "system/localectl").write_text("#!/bin/sh\necho '    X11 Layout: de'\n")
            (home / "system/localectl").chmod(0o755)
            drift = {"PATH": f"{home}/system:{os.environ['PATH']}", "HOME": str(home), "DRIFT_HOME": str(home)}
            if store is not None:
                (home / ".config/drift/settings.json").write_text(json.dumps(store))
                m = subprocess.run([sys.executable, str(REPO / "bin/drift"), "migrate"], capture_output=True, text=True, timeout=60, env=drift)
                self.assertEqual(m.returncode, 0, m.stdout + m.stderr)
                self.store = json.loads((home / ".config/drift/settings.json").read_text())
            elif settings is not None or idle is not None or workspaces is not None or input is not None:
                (home / ".config/drift/settings.json").write_text(json.dumps({"$version": 1, "driftHypr": settings or {}, "driftIdle": idle or {},
                                                                             "driftWorkspaces": workspaces or {}, "driftInput": input or {}}))
            if store is not None or settings is not None or idle is not None or workspaces is not None or input is not None:
                a = subprocess.run([sys.executable, str(REPO / "bin/drift"), "apply"], capture_output=True, text=True, timeout=60, env=drift)
                self.assertEqual(a.returncode, 0, a.stdout + a.stderr)
            path = home / "usr/local/bin"
            path.mkdir(parents=True)
            run = home / "run"
            run.mkdir()
            for name, text in (runtime or {}).items():
                (run / name).parent.mkdir(parents=True, exist_ok=True)
                (run / name).write_text(text)
            # sockets: paths in $XDG_RUNTIME_DIR that listen (an SSH agent's).
            listening = []
            for name in sockets:
                (run / name).parent.mkdir(parents=True, exist_ok=True)
                sock = socket.socket(socket.AF_UNIX)
                sock.bind(str(run / name))
                listening.append(sock)
            if lid:
                (home / "proc/acpi/button/lid/LID0").mkdir(parents=True)
                (home / "proc/acpi/button/lid/LID0/state").write_text(f"state:      {lid}\n")
            (home / "proc/bus/input").mkdir(parents=True)
            (home / "proc/bus/input/devices").write_text("".join(f'I: Bus=0018\nN: Name="{n}"\nH: Handlers=mouse0 event5\n\n'
                                                                 for n in ("Acme Vertical Mouse", *touchpads)))
            for name, text in (root or {}).items():
                (home / name.lstrip("/")).parent.mkdir(parents=True, exist_ok=True)
                (home / name.lstrip("/")).write_text(text)
            (home / "sys/class/drm/card1-eDP-1").mkdir(parents=True)
            (home / "sys/class/drm/card1-eDP-1/status").write_text("connected\n")
            r = subprocess.run([LUA, str(REPO / "tests/unit/hypr_mock.lua"), str(hypr)], capture_output=True, text=True, timeout=20,
                               env={"PATH": f"{home / 'usr/bin'}:{path}", "HOME": str(home), "DRIFT_MOCK_ROOT": str(home), "XDG_RUNTIME_DIR": str(run),
                                    "DRIFT_MOCK_MONITORS": ",".join(monitors or ["MON-1"]), **(env or {})})
            self.assertEqual(r.returncode, 0, r.stderr)
            # env.lua's note of what it set, apart: most tests look at the lid's and autostart's files.
            for sock in listening:
                sock.close()
            self.runtime = {f.name: f.read_text() for f in run.iterdir() if f.is_file() and not f.name.startswith("drift-env-")}
            self.env_state = {f.name: f.read_text() for f in run.iterdir() if f.is_file() and f.name.startswith("drift-env-")}
        lines = r.stdout.splitlines()
        binds = {l.split("\t")[1]: l for l in lines if l.startswith("bind\t")}
        self.assertEqual(len(binds), len([l for l in lines if l.startswith("bind\t")]), "a key bound twice")
        self.assertNotIn("!error", r.stdout)
        # drift.bind_free's list of binds, asked at the start (core.lua): not one of the module's own starts.
        start = [l.split("\t", 1)[1] for l in lines if l.startswith("start\t") and "drift.free_keys" not in l]
        return binds, start, lines

    def test_every_key_shortcut_is_bound(self):
        binds, _, lines = self.load()
        text = "\n".join(binds.values())
        for p in PARTS:
            for s in p.get("shortcuts", []):
                # Signals parts send each other, the mouse button's (Solaar), and a key of the user's.
                if s.startswith("driftdock:") or s.startswith("driftosd:awake") or s in ("driftlauncher:close", "driftlauncher:toggle-", "driftswitcher:release") \
                        or ":dock-up-" in s or ":dock-down-" in s or s.endswith(":click-"):
                    continue
                self.assertIn(f"global({s}", text, s)

    def test_a_plain_click_tells_the_panels_and_goes_on(self):
        # A left click without a modifier, passed through, so the app under it still gets it
        # and Super+drag stays the window drag (a modifier: not this bind).
        binds, _, _ = self.load()
        click = binds.get("mouse:272", "")
        self.assertIn("non_consuming", click)
        self.assertNotIn("ignore_mods", click)
        self.assertIn("global(driftlauncher:click-MON-1)", click)

    def test_no_drift_layer_gets_hyprlands_animation(self):
        # Every layer a Drift surface opens moves itself (Appear); Hyprland's layer animation stays off
        # for each, a new surface's (`drift new surface`: drift-<name>) too.
        rules = [re.search(r"namespace=([^}]*)\}", l).group(1) for l in self.load()[2] if l.startswith("rule\tlayer_rule ") and "no_anim=true" in l]
        found = set()
        for f in list(REPO.glob("**/*.qml")):
            if {".claude", "node_modules"} & set(f.relative_to(REPO).parts):
                continue
            found |= set(re.findall(r'namespace:\s*"([^"$]+)"', f.read_text()))
        self.assertIn("drift-bar-wifi", found)
        self.assertGreaterEqual(len(found), 16)
        for namespace in sorted(found | {"drift-mysurface", "selection", "hyprpicker"}):
            self.assertTrue(any(re.fullmatch(r, namespace) for r in rules), namespace)
        self.assertFalse(any(re.fullmatch(r, "waybar") for r in rules), "another program's layer keeps Hyprland's")

    def test_part_json_keys_and_layers(self):
        # A part's keys and layers come from its part.json through parts.lua: a shortcut while
        # the part is on, a command while it is installed; a layer name is matched whole, dots literal.
        parts = ('return { keys = {\n'
                 '{ part = "clipboard", qs = "clipboard", key = "SUPER + V", description = "clipboard history", section = "Panels", shortcut = "toggle" },\n'
                 '{ part = "bar", qs = "bar", key = "SUPER + ALT + L", description = "lock screen", section = "Session", run = "lock", locked = true },\n'
                 '}, layers = { "a.b" } }\n')
        binds, _, lines = self.load(generated={"parts.lua": parts})
        self.assertIn("global(driftclipboard:toggle-MON-1)", binds["SUPER + V"])
        self.assertIn("\tlocked\t", binds["SUPER + ALT + L"])
        rules = [l for l in lines if l.startswith("rule\tlayer_rule ")]
        self.assertTrue(any("namespace=^a\\.b$}" in l for l in rules), rules)
        binds = self.load(generated={"parts.lua": parts}, off="clipboard\nbar\n")[0]
        self.assertNotIn("SUPER + V", binds)
        self.assertIn("SUPER + ALT + L", binds, "a command key stays while its part is installed")
        binds = self.load(surfaces=[s for s in SURFACES if s != "bar"], generated={"parts.lua": parts})[0]
        self.assertNotIn("SUPER + ALT + L", binds)

    def test_without_parts_lua_the_rest_loads(self):
        # Before the first apply, or a broken file: no part.json keys, every other key still there.
        for text in ("return nil\n", "return {\n"):
            binds = self.load(generated={"parts.lua": text})[0]
            self.assertNotIn("SUPER + V", binds)
            self.assertIn("ALT + TAB", binds)

    def test_a_stuck_password_dialog_has_a_way_out(self):
        # Hyprland itself runs it, so it works while the dialog's process does not answer.
        # It ends a screenshot's selection and frozen screen first, then restarts the dialog.
        rescue = self.load()[0]["CTRL + ALT + Delete"]
        self.assertIn("systemctl --user restart drift-polkit", rescue)
        self.assertLess(rescue.index("drift-screenshot stop"), rescue.index("restart drift-polkit"))

    def test_the_rescue_key_frees_the_keyboard_from_a_hung_surface(self):
        # drift-rescue ends the surfaces that hold the keyboard, before the dialog's slower restart.
        rescue = self.load()[0]["CTRL + ALT + Delete"]
        self.assertIn("$HOME/.local/bin/drift-rescue", rescue)
        self.assertLess(rescue.index("drift-screenshot stop"), rescue.index("drift-rescue"))
        self.assertLess(rescue.index("drift-rescue"), rescue.index("restart drift-polkit"))

    def test_the_rescue_key_without_the_password_dialog_still_ends_a_selection(self):
        rescue = self.load(off="polkit\n")[0]["CTRL + ALT + Delete"]
        self.assertIn("drift-screenshot stop", rescue)
        self.assertNotIn("drift-polkit", rescue)
        self.assertIn("drift-rescue", rescue)

    def window_rules(self, cls, title, **load):
        """The keys of every window rule that matches a window with this class and title."""
        found = {}
        for line in self.load(**load)[2]:
            if not line.startswith("rule\twindow_rule "):
                continue
            body = line.split(" ", 1)[1][1:-1]
            match = re.search(r"match=\{(.*?)\}(,|$)", body)
            fields = dict(f.split("=", 1) for f in match.group(1).split(","))
            # The centring rule (match={float=true}) is on a window's state, not its class: left out.
            if "float" not in fields and all(re.search(fields[k], v) for k, v in (("class", cls), ("title", title)) if k in fields):
                rest = body[:match.start()] + body[match.end():]
                found.update(f.split("=", 1) for f in re.findall(r"[a-z_]+=[^,]*", rest))
        return found

    def test_basic_window_rules(self):
        for picker in ("xdg-desktop-portal-gtk", "xdg-desktop-portal-gnome", "xdg-desktop-portal-kde"):
            self.assertEqual(self.window_rules(picker, "Open File"), {"float": "true", "center": "true"}, picker)
        for dialog in ("nm-openconnect-auth-dialog", "nm-openvpn-auth-dialog", "nm-pptp-auth-dialog", "Nm-openconnect-auth-dialog"):
            self.assertEqual(self.window_rules(dialog, "Connect to VPN"), {"float": "true", "center": "true"}, dialog)
        self.assertEqual(self.window_rules("nm-connection-editor", "Network Connections"), {})
        for calc in ("qalculate-gtk", "org.gnome.Calculator", "galculator"):
            self.assertEqual(self.window_rules(calc, "Calculator"), {"float": "true"}, calc)
        # Checked in a nested Hyprland 0.56: `move` reckons with the size the window asked for, so the
        # corner is written out for 640x360.
        pip = {"float": "true", "pin": "true", "keep_aspect_ratio": "true", "size": "640 360", "move": "monitor_w-664 monitor_h-384"}
        for cls, title in (("firefox", "Picture-in-Picture"), ("brave-browser", "Picture in picture"), ("chromium", "Picture in Picture"),
                           ("brave-browser", "Bild im Bild"), ("firefox", "Incrustation vidéo"), ("chromium", "Imagen en imagen"),
                           ("brave-browser", "Obraz w obrazie"), ("chromium", "Beeld-in-beeld"), ("firefox", "Image dans l'image"),
                           ("chromium", "画中画")):
            self.assertEqual(self.window_rules(cls, title), pip, title)
        self.assertEqual(self.window_rules("steam", "notificationtoasts_12_desktop"),
                         {"float": "true", "no_initial_focus": "true", "move": "monitor_w-window_w-24 monitor_h-window_h-24"})
        self.assertEqual(self.window_rules("brave-browser", "Picture-in-Picture - a blog post"), {})
        self.assertEqual(self.window_rules("chromium", "Imagen en imagen: cómo"), {})
        self.assertEqual(self.window_rules("steam", "Steam"), {})

    def test_floating_windows_open_centred_unless_placed(self):
        centre = "rule\twindow_rule {center=true,match={float=true}}"
        lines = self.load(settings={})[2]
        rules = [l for l in lines if l.startswith("rule\twindow_rule ")]
        self.assertIn(centre, rules, "on by default")
        # Checked in a nested Hyprland 0.56: a later `move` wins over `center`, an earlier one does not.
        for placed in ("pin=true", "notificationtoasts"):
            self.assertLess(rules.index(centre), next(i for i, l in enumerate(rules) if placed in l), placed)
        for off in (False, "false"):
            self.assertNotIn(centre, self.load(settings={"centerFloating": off})[2], off)

    def test_the_power_key_opens_the_power_menu(self):
        # drift · Power Menu holds logind's power key inhibitor; the key opens it under the pointer,
        # like Super+X. Not at the lock screen: the menu can't show above hyprlock.
        line = self.load(monitors=["MON-1"])[0]["XF86PowerOff"]
        self.assertIn("global(driftpower:toggle-MON-1", line)
        self.assertNotIn("locked", line.split("\t")[2])

    def test_lock_key_runs_drift_lock_also_when_locked(self):
        # drift-lock locks with Screen & Sleep off too; at the lock screen it brings back a
        # lock screen that crashed, so the key is bound with `locked`.
        line = self.load()[0]["SUPER + ALT + L"]
        self.assertIn("exec_cmd($HOME/.local/bin/drift-lock)", line)
        self.assertIn("locked", line.split("\t")[2])
        self.assertNotIn("lock-session", line)

    def test_a_crashed_lock_screen_may_come_back(self):
        # Without it Hyprland refuses a new lock screen after a crash: the way out was a TTY.
        self.assertEqual(self.config(self.load()[2])["misc.allow_session_lock_restore"], "true")

    def test_media_keys(self):
        binds = self.load()[0]
        self.assertIn("playerctl pause", binds["XF86AudioPause"])
        self.assertNotIn("play-pause", binds["XF86AudioPause"])
        # xkb names three keycodes XF86AudioPlay: a keysym bind would toggle on a headset's play too.
        self.assertNotIn("XF86AudioPlay", binds)
        # The keyboard's single play/pause key (KEY_PLAYPAUSE) toggles.
        self.assertIn("playerctl play-pause", binds["code:172"])
        # A Bluetooth headset's play (BlueZ: KEY_PLAYCD, also sent to the player by mpris-proxy) and a
        # remote's KEY_PLAY only play, so the second copy changes nothing.
        for code in ("code:208", "code:215"):
            self.assertIn("playerctl play", binds[code])
            self.assertNotIn("play-pause", binds[code])

    def test_media_keycodes_are_the_ones_xkb_calls_play(self):
        # The codes above are xkb keycodes (evdev + 8); pin them against the system's xkb data when it is there.
        inet = Path("/usr/share/X11/xkb/symbols/inet")
        if not inet.exists():
            self.skipTest("no xkb data here")
        # The "evdev" section is what every evdev keyboard gets; the others are vendor models.
        evdev = re.search(r'xkb_symbols "evdev" \{(.*?)\n\};', inet.read_text(), re.S).group(1)
        play = {int(c) for c, syms in re.findall(r"key <I(\d+)>\s*\{\s*\[\s*([^\]]*)\]", evdev)
                if syms.split(",")[0].strip() == "XF86AudioPlay"}
        self.assertEqual(play, {172, 208, 215})

    FREE = """
local function got(label, v) print("got\t" .. label .. "\t" .. tostring(v)) end
-- What Hyprland does after loading: config.reloaded runs the command, which writes `hyprctl binds -j`
-- to a file and calls drift.free_keys(file).
local function free(dump)
    local cmd
    local real = hl.exec_cmd
    hl.exec_cmd = function(c) if c:find("drift.free_keys", 1, true) then cmd = c end end
    mock.emit("config.reloaded", nil)
    hl.exec_cmd = real
    got("cmd", cmd)
    local file = cmd and cmd:match([[drift%.free_keys%("(.-)"%)]])
    if file and dump then
        local f = io.open(file, "w")
        f:write(dump)
        f:close()
    end
    if drift then drift.free_keys(file) end
end
local function bind_json(mask, key, submap)
    return string.format('{"locked": false, "modmask": %d, "submap": "%s", "key": "%s", "keycode": 0, "description": "x", "dispatcher": "exec", "arg": "x"},', mask, submap or "", key)
end
"""
    BASIC = {"SUPER + Q": "window.close()", "SUPER + F": "window.fullscreen({action=toggle,mode=maximized})",
             "SUPER + SHIFT + F": "window.fullscreen({action=toggle,mode=fullscreen})", "SUPER + SHIFT + T": "window.float({action=toggle})",
             "SUPER + left": "focus({direction=l})", "SUPER + J": "focus({direction=d})", "SUPER + SHIFT + K": "window.move({direction=u})",
             "SUPER + CTRL + right": "focus({monitor=r})", "SUPER + SHIFT + CTRL + H": "window.move({monitor=l})",
             "SUPER + mouse:272": "window.drag()", "SUPER + mouse:273": "window.resize()", "SUPER + T": "exec_cmd(xdg-terminal-exec)",
             "SUPER + E": "drift-default-apps\" file-manager"}

    def test_basic_window_keys(self):
        # On by default; bound only once the config has loaded and the list of binds is read.
        lines = self.load(settings={}, user=self.FREE + 'got("before", mock.press("SUPER + Q"))\nfree("[\\n]")\nfree("[\\n]")\n')[2]
        binds = {l.split("\t")[1]: l for l in lines if l.startswith("bind\t")}
        self.assertIn("got\tbefore\tunbound", lines)
        for key, action in self.BASIC.items():
            self.assertIn(action, binds[key], key)
        self.assertIn("mouse", binds["SUPER + mouse:272"].split("\t")[2])
        directions = re.compile(r"\t(focus the window|move window|focus the monitor|move window to the monitor) (left|right|up|down)$")
        self.assertEqual(len([l for l in binds.values() if directions.search(l)]), 32, "arrows and hjkl, 4 kinds each")
        self.assertIn("gtk-launch", binds["SUPER + E"])

    def test_basic_window_keys_you_have_win(self):
        # A laptop's own keys (before the include, other spellings, a submap): Drift leaves
        # exactly those alone; load() fails on a key bound twice.
        user = self.FREE + """
hl.bind("SUPER+Q", hl.dsp.window.kill())
hl.unbind("SUPER + E")
hl.unbind("SUPER + T")
hl.bind("SUPER + T", hl.dsp.exec_cmd("ghostty"))
free("[" .. bind_json(64, "q") .. bind_json(65, "H") .. bind_json(64, "mouse:272") .. bind_json(64, "T") .. bind_json(64, "F", "resize") .. "\\n]")
"""
        binds = self.load(settings={}, user=user)[0]
        self.assertIn("window.kill()", binds["SUPER+Q"])
        self.assertNotIn("SUPER + Q", binds)
        self.assertNotIn("SUPER + SHIFT + H", binds)
        self.assertNotIn("SUPER + mouse:272", binds)
        self.assertIn("ghostty", binds["SUPER + T"])
        self.assertNotIn("SUPER + E", binds, "unbound after the include: stays free")
        self.assertIn("maximized", binds["SUPER + F"], "bound only in a submap: Drift's")
        self.assertIn("window.resize()", binds["SUPER + mouse:273"])
        # hl.unbind("all") after the include: none of them.
        binds = self.load(settings={}, user=self.FREE + 'hl.unbind("all")\nfree("[\\n]")\n')[0]
        self.assertNotIn("SUPER + Q", binds)
        # A list that can't be read (hyprctl not up, cut off) or one from before a reload: nothing bound.
        for dump in ('nil', '""', '"[ {\\"modmask\\": 64, \\"key\\": \\"Q\\""'):
            self.assertNotIn("SUPER + Q", self.load(settings={}, user=self.FREE + f"free({dump})\n")[0], dump)
        self.assertNotIn("SUPER + Q", self.load(settings={}, user=self.FREE + 'drift_free_keys("/old")\n')[0])

    def test_basic_window_keys_switched_off(self):
        for settings in ({"basicKeys": False, "moreKeys": False}, {"basicKeys": "false", "moreKeys": False}):
            # The workspace keys off as well: only the zoom keys are left for drift.bind_free.
            lines = self.load(settings=settings, workspaces={"keys": False, "scroll": False}, user=self.FREE + 'free("[\\n]")\n')[2]
            free = [l.split("\t")[1] for l in lines if l.startswith("bind\tSUPER + ") and "zoom" not in l and "launcher" not in l
                    and "\tlua[global(" not in l and "exec_cmd($HOME/.local/bin/" not in l]
            self.assertEqual(free, [], settings)
            self.assertFalse([l for l in lines if l.startswith("bind\tSUPER + Q")], settings)

    MORE = {"SUPER + ALT + left": "window.resize({relative=true,x=-50,y=0})", "SUPER + ALT + down": "window.resize({relative=true,x=0,y=50})",
            "SUPER + R": "layout(togglesplit)", "SUPER + W": "window.swap({next=true})", "SUPER + G": "group.toggle()",
            "SUPER + SHIFT + G": "window.move({out_of_group=true})", "SUPER + CTRL + TAB": "group.next()",
            "SUPER + CTRL + SHIFT + TAB": "group.prev()", "SUPER + P": "window.pin({action=toggle})", "SUPER + C": "window.center()",
            "SUPER + SHIFT + Escape": "dpms({action=off})",
            # The scratchpad.
            "SUPER + Z": "workspace.toggle_special(scratchpad)",
            "SUPER + SHIFT + Z": "window.move({follow=false,workspace=special:scratchpad})"}

    def test_the_layout_is_a_setting(self):
        """Settings → Windows → Layout, dwindle by default; an unknown name is never written."""
        self.assertEqual(self.config(self.load(settings={})[2]).get("general.layout"), "dwindle")
        self.assertEqual(self.config(self.load(settings={"layout": "scrolling"})[2]).get("general.layout"), "scrolling")
        self.assertEqual(self.config(self.load(settings={"layout": "bogus"})[2]).get("general.layout"), "dwindle")

    def test_more_window_keys(self):
        # On by default, bound like the basic ones; a key you have stays yours.
        user = self.FREE + 'free("[" .. bind_json(64, "C") .. "\\n]")\n'
        binds = self.load(settings={}, user=user)[0]
        for key, action in self.MORE.items():
            if key != "SUPER + C":
                self.assertIn(action, binds[key], key)
        self.assertNotIn("SUPER + C", binds, "the user's Super+C wins")
        self.assertIn("repeating", binds["SUPER + ALT + up"])
        # Off: none of them, the basic keys stay.
        binds = self.load(settings={"moreKeys": False}, user=self.FREE + 'free("[\\n]")\n')[0]
        self.assertFalse([k for k in self.MORE if k in binds], "switched off")
        self.assertIn("window.close()", binds["SUPER + Q"])

    def test_group_bar_and_dpms_wake_from_the_palette_and_appearance(self):
        # A group's tabs in the palette's colours, Appearance's font and rounding; any key wakes
        # the screens after "screens off", with or without the file.
        palette = json.loads((REPO / "theming/colors.json").read_text())
        roles = palette["colors"][palette["mode"]]
        c = self.config(self.load(settings={}, store={"driftStyle": {"font": "Inter", "cornerRounding": 50}})[2])
        self.assertEqual(c["group.groupbar.col.active"], f'rgb({roles["primary_container"].lstrip("#").lower()})')
        self.assertEqual(c["group.groupbar.text_color"], f'rgb({roles["on_primary_container"].lstrip("#").lower()})')
        self.assertEqual(c["group.col.border_active"], f'rgb({roles["primary"].lstrip("#").lower()})')
        self.assertEqual((c["group.groupbar.font_family"], c["group.groupbar.rounding"]), ("Inter", "4"))
        for generated in (None, {"hypr-settings.lua": 'error("broken")'}):
            c = self.config(self.load(generated=generated)[2])
            self.assertEqual((c["misc.key_press_enables_dpms"], c["misc.mouse_move_enables_dpms"]), ("true", "true"), generated)
            self.assertEqual(c["group.groupbar.gradients"], "true", generated)

    def test_basic_window_keys_without_the_settings_file(self):
        # No hypr-settings.lua (before the first `drift apply`), a broken one or one that returns
        # nothing: defaults.lua's switch, on as in defaults.js.
        for generated in (None, {"hypr-settings.lua": "hl.config({ general = { gaps_in = \n"}, {"hypr-settings.lua": "hl.config({})\n"}):
            binds = self.load(generated=generated, user=self.FREE + 'free("[\\n]")\n')[0]
            self.assertIn("window.close()", binds["SUPER + Q"], generated)

    def test_parts_switched_off_leave_their_keys_free(self):
        keys = {"launcher": ["SUPER_L", "SUPER + SUPER_L"], "overview": ["SUPER + TAB", "SUPER + O"],
                "switcher": ["ALT + TAB", "ALT + SHIFT + TAB", "ALT + ALT_L", "ALT_L + TAB", "TAB"], "clipboard": ["SUPER + V"],
                "power": ["SUPER + X", "XF86PowerOff"], "polkit": [], "osd": ["Caps_Lock", "Num_Lock"]}
        every = self.load()[0]
        for part, own in keys.items():
            binds = self.load(off=f"# comment\n{part}  # why\n")[0]
            self.assertEqual(set(every) - set(binds), set(own), part)
        self.assertIn("XF86AudioMute", self.load(off="osd\n")[0])

    def test_brightness_keys_work_without_the_osd(self):
        # The OSD steps the focused monitor's brightness itself; switched off, brightnessctl does the
        # laptop's panel and the keyboard light, with the same step.
        on = self.load()[0]
        self.assertIn("global(driftosd:brightness-up)", on["XF86MonBrightnessUp"])
        self.assertIn("global(driftosd:keyboard-light-down)", on["XF86KbdBrightnessDown"])
        off = self.load(off="osd\n")[0]
        self.assertIn("brightnessctl -q -c backlight set 5%+", off["XF86MonBrightnessUp"])
        self.assertIn("--min-value=1 set 5%-", off["XF86MonBrightnessDown"])
        self.assertIn("kbd_backlight' set +1", off["XF86KbdBrightnessUp"])
        for key in ("XF86MonBrightnessUp", "XF86KbdBrightnessDown"):
            self.assertIn("locked", off[key].split("\t")[2])
        self.assertNotIn("XF86MonBrightnessUp", self.load(surfaces=["dock"])[0], "no OSD installed: none")

    def test_volume_keys_tell_the_osd_before_their_step(self):
        # at 100 % or 0 % nothing changes, so the OSD only knows from the key. The step itself
        # is the command's, with the OSD on or off.
        on, off = self.load()[0], self.load(off="osd\n")[0]
        for key, signal, cmd in (("XF86AudioRaiseVolume", "volume-up", "wpctl set-volume -l 1.0"), ("XF86AudioLowerVolume", "volume-down", "wpctl set-volume"),
                                 ("CTRL + XF86AudioRaiseVolume", "player-volume-up", "playerctl volume 0.03+"),
                                 ("CTRL + XF86AudioLowerVolume", "player-volume-down", "playerctl volume 0.03-")):
            for binds in (on, off):
                self.assertIn(f"global(driftosd:{signal})", binds[key])
                self.assertLess(binds[key].index("global("), binds[key].index(cmd), key)
                self.assertIn("locked,repeating", binds[key], key)

    def test_one_step_for_the_volume_and_brightness_keys(self):
        # drift · OSD → Keys: osd-settings.lua; without it, defaults.js's values.
        sys.path.insert(0, str(REPO / "bin"))
        from drift_lib.registry import read_defaults
        d = read_defaults(REPO / "parts/osd/defaults.js")[0]
        binds = self.load(off="osd\n")[0]
        self.assertIn(f"{d['volumeStep']}%+", binds["XF86AudioRaiseVolume"])
        self.assertIn(f"set {d['brightnessStep']}%+", binds["XF86MonBrightnessUp"])
        lua = (REPO / "hypr/drift/binds.lua").read_text()
        self.assertIn(f"volume_step = {d['volumeStep']}, brightness_step = {d['brightnessStep']}", lua, "binds.lua's fallback is defaults.js")
        store = {"$version": 1, "driftOsd": {"volumeStep": 10, "brightnessStep": "1"}}
        binds = self.load(off="osd\n", store=store)[0]
        self.assertIn("10%+", binds["XF86AudioRaiseVolume"])
        self.assertIn("set 1%-", binds["XF86MonBrightnessDown"])
        binds = self.load(off="osd\n", generated={"osd-settings.lua": "return {"})[0]
        self.assertIn("3%-", binds["XF86AudioLowerVolume"], "a broken file: the defaults")

    def test_nothing_installed_binds_nothing(self):
        binds, start, _ = self.load(surfaces=["dock"])
        self.assertEqual(binds, {})
        self.assertEqual(start[1:2], ["$HOME/.local/bin/drift-autostart run"])

    def test_a_user_config_overrides(self):
        binds, _, lines = self.load(user='hl.unbind("SUPER + V")\nhl.bind("SUPER + C", require("drift").toggle("clipboard"))\n'
                                         'drift_launch_workspace = function() return "mine" end\n'
                                         'print("got\\t" .. drift.launch_workspace("DP-1") .. "\\t" .. tostring(require("drift") == drift))\n')
        self.assertNotIn("SUPER + V", binds)
        self.assertIn("global(driftclipboard:toggle-MON-1)", binds["SUPER + C"])
        self.assertIn("function\tdrift_launch_workspace", lines)
        # A config from before that defines the old name is still what the launcher calls.
        self.assertIn("got\tmine\ttrue", lines)

    def test_only_a_super_tap_opens_the_launcher(self):
        # One default key; Super+Space and Alt+Space are free for the user's own binds.
        binds = self.load()[0]
        # A release bind: only the release arrives, which `toggle-` leaves out.
        self.assertIn("global(driftlauncher:tap-MON-1)", binds["SUPER + SUPER_L"])
        self.assertIn("release", binds["SUPER + SUPER_L"].split("\t")[2].split(","))
        for key in ("SUPER + space", "ALT + space"):
            self.assertNotIn(key, binds)
        text = "\n".join(binds.values()).lower()
        self.assertIsNone(re.search(r"(quick|app) launcher", text), "one name: launcher")

    def test_a_cancelled_super_tap_opens_nothing(self):
        binds = self.load(user='require("drift").cancel_super_tap()\nhl.unbind("SUPER_L")\n')[0]
        self.assertIn("lua[]", binds["SUPER + SUPER_L"])

    def test_start(self):
        start, lines = self.load()[1:]
        self.assertIn("drift-session", start[0])
        # Its fallback starts the session target the repo ships, not a hand-made one.
        self.assertIn("systemctl --user start drift-session.target", start[0])
        self.assertNotIn("hyprland-session", (REPO / "hypr/drift/autostart.lua").read_text())
        # playerctld is drift-playerctld.service: Hyprland starts the session and the autostart list only.
        self.assertEqual(start[1:], ["$HOME/.local/bin/drift-autostart run"])
        # No input method daemon: nothing sets the IM variables, the Compose key comes from XKB.
        self.assertEqual(len(start), 2)
        self.assertIn("rule\ton hyprland.shutdown", lines)

    BROKEN = ("hypr-settings.lua", "input-settings.lua", "lid-settings.lua", "workspaces-settings.lua", "games-settings.lua", "../hypr/monitors.lua")

    def test_a_broken_generated_file_leaves_the_rest_running(self):
        # A syntax error in one file `drift apply` or nwg-displays writes: the module goes on with its
        # defaults for that file, its keys and autostart (drift-session, so the bar) still come.
        whole = self.load()
        for name in self.BROKEN:
            binds, start, lines = self.load(generated={name: "hl.config({ general = { gaps_in = \n"})
            self.assertEqual(binds.keys(), whole[0].keys(), name)
            self.assertEqual(start, whole[1], name)
            logged = [l for l in lines if l.startswith("drift: ")]
            self.assertEqual(len(logged), 1, name)
            self.assertIn(name.split("/")[-1][:-4], logged[0])
            self.assertIn(" not loaded, its defaults stay", logged[0])
        # One that fails while it runs is skipped the same way.
        binds = self.load(generated={"hypr-settings.lua": 'error("broken")'})[0]
        self.assertEqual(binds.keys(), whole[0].keys())


    ZOOM = """
local function zoomed() local f = io.open(os.getenv("XDG_RUNTIME_DIR") .. "/drift/zoom") local v = f and f:read("l") if f then f:close() end return v end
got("in", mock.press("SUPER + equal") .. " " .. tostring(zoomed()))
got("in again", mock.press("SUPER + equal") .. " " .. tostring(zoomed()))
got("out", mock.press("SUPER + minus") .. " " .. tostring(zoomed()))
for _ = 1, 20 do mock.press("SUPER + equal") end
got("most", zoomed())
got("off", mock.press("SUPER + 0") .. " " .. tostring(zoomed()))
for _ = 1, 3 do mock.press("SUPER + minus") end
got("below one", zoomed())
"""

    def test_zoom_keys_step_the_zoom_and_a_reload_keeps_it(self):
        # Super + = / - / 0, kept in $XDG_RUNTIME_DIR/drift/zoom so a reload sets it again.
        # $XDG_RUNTIME_DIR/drift is there (the mock's PATH has no mkdir).
        lines = self.load(user=self.FREE + 'free("[\\n]")\n' + self.ZOOM, runtime={"drift/displays/.keep": ""})[2]
        got = {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}
        self.assertTrue(got["in"].endswith(" 1.2500"), got["in"])
        self.assertTrue(got["in again"].endswith(" 1.5625"), got["in again"])
        self.assertTrue(got["out"].endswith(" 1.2500"), got["out"])
        self.assertEqual(got["most"], "10.0000")
        self.assertTrue(got["off"].endswith(" 1.0000"))
        self.assertEqual(got["below one"], "1.0000")
        self.assertNotIn("cursor.zoom_factor", self.config(self.load()[2]), "a new login starts at 1: nothing set")
        conf = self.config(self.load(runtime={"drift/zoom": "1.5625\n"})[2])
        self.assertEqual(conf.get("cursor.zoom_factor"), "1.5625", "a reload sets the kept factor again")
        # Your own Super+0 wins.
        binds = self.load(user=self.FREE + 'hl.bind("SUPER + 0", hl.dsp.exec_cmd("mine"))\nfree("[" .. bind_json(64, "0") .. "\\n]")\n')[0]
        self.assertIn("exec_cmd(mine)", binds["SUPER + 0"])
        self.assertNotIn("zoom", binds["SUPER + 0"])

    def config(self, lines):
        return dict(l.split("\t", 1)[1].split(" = ", 1) for l in lines if l.startswith(("config\t", "env\t")))

    def devices(self, lines):
        return [l.split(" ", 1)[1] for l in lines if l.startswith("rule\tdevice ")]

    def test_without_hypr_settings_drifts_defaults(self):
        # Missing or broken: the values of parts/hypr/defaults.js, not Hyprland's.
        fresh = self.config(self.load(settings={})[2])
        keys = ("general.gaps_in", "general.gaps_out", "general.border_size", "decoration.rounding", "decoration.blur.enabled",
                "decoration.blur.passes", "animations.enabled")
        for generated in (None, {"hypr-settings.lua": 'error("broken")'}):
            c = self.config(self.load(generated=generated)[2])
            self.assertEqual(c["dwindle.preserve_split"], "true")
            self.assertEqual({k: c.get(k) for k in keys}, {k: fresh[k] for k in keys}, generated)
            self.assertNotIn("general.col.active_border", c, "the palette's colours come only with the file")
        # The file's values win over them.
        c = self.config(self.load(settings={"gapsIn": 3, "blur": 0})[2])
        self.assertEqual((c["general.gaps_in"], c["decoration.blur.enabled"]), ("3", "false"))

    def test_the_fallback_file_is_defaults_js(self):
        sys.path.insert(0, str(REPO / "bin"))
        from drift_lib.apply import load as load_module, lua
        from drift_lib.registry import read_defaults
        mod = load_module("drift_apply_hypr_test", REPO / "parts/hypr/apply.py")
        want = mod.fallback(read_defaults(REPO / "parts/hypr/defaults.js")[0], lua)
        self.assertEqual((REPO / mod.FALLBACK).read_text(), want, "run `python3 parts/hypr/apply.py`: it writes hypr/drift/defaults.lua")

    def leaves(self, lines, *names):
        return {n: [l for l in lines if l.startswith("animation\t") and re.search(f"leaf={n}[,}}]", l)] for n in names}

    def test_the_workspace_switch_is_drifts_parallax_by_default(self):
        # Drift's own: the workspace left goes far, the one coming in settles, on one spring.
        # With the wheel binds off nothing else sets the leaves, so the look's own animation shows.
        lines = self.load(settings={}, workspaces={"scroll": False})[2]
        self.assertIn("rule\tcurve driftWorkspace {dampening=33,mass=1,stiffness=300,type=spring}", lines)
        got = self.leaves(lines, "workspaces", "workspacesIn", "workspacesOut")
        self.assertTrue(all(len(v) == 1 for v in got.values()), got)
        self.assertIn("style=slidefadevert 12%", got["workspacesIn"][0])
        self.assertIn("style=slidefadevert 45%", got["workspacesOut"][0])
        self.assertTrue(all("spring=driftWorkspace" in v[0] and "bezier" not in v[0] for v in got.values()), got)

    def test_the_workspace_switch_follows_the_setting(self):
        # One leaf on its spring: Classic (the switch before) and Hyprland's own styles.
        for value, style, spring in (("classic", "style=slidefadevert 20%}", "driftWorkspaceClassic"),
                                     ("sideways", "style=slide}", "driftWorkspace"), ("upDown", "style=slidevert}", "driftWorkspace"),
                                     ("slideFade", "style=slidefade}", "driftWorkspace"), ("fade", "style=fade}", "driftWorkspace")):
            lines = self.load(settings={"workspaceSwitch": value}, workspaces={"scroll": False})[2]
            got = self.leaves(lines, "workspaces", "workspacesIn", "workspacesOut")
            self.assertEqual((len(got["workspaces"]), got["workspacesIn"], got["workspacesOut"]), (1, [], []), value)
            self.assertIn(style, got["workspaces"][0], value)
            self.assertIn(f"spring={spring},", got["workspaces"][0], value)
        self.assertIn("rule\tcurve driftWorkspaceClassic {dampening=34,mass=1,stiffness=320,type=spring}", lines)
        # Rise and Glide set the two sides apart, each on its own spring.
        for value, into, out, spring in (("rise", "slidefadevert 30%", "fade", "driftWorkspaceRise"),
                                         ("glide", "slidefade 10%", "slidefade 35%", "driftWorkspaceGlide")):
            lines = self.load(settings={"workspaceSwitch": value}, workspaces={"scroll": False})[2]
            got = self.leaves(lines, "workspacesIn", "workspacesOut")
            self.assertIn(f"style={into}}}", got["workspacesIn"][0], value)
            self.assertIn(f"style={out}}}", got["workspacesOut"][0], value)
            self.assertTrue(all(f"spring={spring}," in v[0] for v in got.values()), got)
        self.assertIn("rule\tcurve driftWorkspaceRise {dampening=22,mass=1,stiffness=260,type=spring}", lines)
        self.assertIn("rule\tcurve driftWorkspaceGlide {dampening=27,mass=1,stiffness=200,type=spring}", lines)
        lines = self.load(settings={"workspaceSwitch": "off"}, workspaces={"scroll": False})[2]
        got = self.leaves(lines, "workspaces")["workspaces"]
        self.assertEqual(len(got), 1)
        self.assertIn("enabled=false", got[0])
        # A value it does not know is Drift's.
        lines = self.load(settings={"workspaceSwitch": "wobble"}, workspaces={"scroll": False})[2]
        self.assertIn("style=slidefadevert 45%", self.leaves(lines, "workspacesOut")["workspacesOut"][0])

    def window_curves(self, lines):
        """{curve name: {stiffness, dampening}} of the windows' springs and the leaves' lines."""
        curves = {m[1]: {"stiffness": int(m[3]), "dampening": int(m[2])}
                  for m in (re.match(r"rule\tcurve (driftWindow\w*) \{dampening=(\d+),mass=1,stiffness=(\d+),type=spring\}", l) for l in lines) if m}
        return curves, self.leaves(lines, "windowsIn", "windowsOut", "windowsMove")

    def test_windows_move_on_drifts_spring(self):
        # moving, resizing and opening on one spring, closing on a quicker one; never past the
        # end (critically damped), and landing with the bar's slide (the motion style's micro token).
        curves, got = self.window_curves(self.load(settings={})[2])
        self.assertEqual(set(curves), {"driftWindow", "driftWindowOut"})
        for c in curves.values():
            self.assertGreaterEqual(c["dampening"], 2 * c["stiffness"] ** 0.5, "a window would bounce past its size")
        self.assertGreater(curves["driftWindowOut"]["stiffness"], curves["driftWindow"]["stiffness"], "closing is quicker than opening")
        self.assertIn("spring=driftWindow}", got["windowsMove"][0])
        self.assertIn("spring=driftWindow}", got["windowsIn"][0])
        self.assertIn("spring=driftWindowOut}", got["windowsOut"][0])
        self.assertTrue(all("bezier" not in v[0] for v in got.values()), got)
        # Without the file the same: defaults.lua holds the springs of Appearance's default motion.
        self.assertEqual(self.window_curves(self.load()[2])[0], curves)

    def test_the_window_spring_follows_the_motion_style(self):
        base = self.window_curves(self.load(store={"$version": 1, "driftStyle": {"style": "pop", "speed": 100}, "driftHypr": {}})[2])[0]
        fast = self.window_curves(self.load(store={"$version": 1, "driftStyle": {"style": "pop", "speed": 200}, "driftHypr": {}})[2])[0]
        snappy = self.window_curves(self.load(store={"$version": 1, "driftStyle": {"style": "snappy"}, "driftHypr": {}})[2])[0]
        glide = self.window_curves(self.load(store={"$version": 1, "driftStyle": {"style": "glide"}, "driftHypr": {}})[2])[0]
        k = base["driftWindow"]["stiffness"]
        self.assertAlmostEqual(fast["driftWindow"]["stiffness"] / k, 4, delta=0.05, msg="twice the speed, half the time")
        self.assertGreater(snappy["driftWindow"]["stiffness"], k)
        self.assertLess(glide["driftWindow"]["stiffness"], k)
        # Fade keeps Hyprland's curve, Reduce motion switches it off with the rest.
        curves, got = self.window_curves(self.load(store={"$version": 1, "driftStyle": {"style": "fade"}, "driftHypr": {}})[2])
        self.assertEqual(curves, {})
        self.assertTrue(all("bezier=default" in v[0] for v in got.values()), got)

    def test_the_window_spring_times_every_motion_style(self):
        from drift_lib.apply import load as load_module
        mod = load_module("drift_apply_hypr_test", REPO / "parts/hypr/apply.py")
        js = (REPO / "kit/motion/motion.js").read_text()
        styles = re.findall(r"^    (\w+): \{ in:", js, re.M)
        self.assertEqual(set(mod.micro()), set(styles), "every style of motion.js has its micro time")
        for style in styles:
            got = mod.window_spring({"driftStyle.style": style, "driftStyle.speed": 100})
            self.assertEqual(got is False, style == "fade", style)

    TERMINAL = {"drift-default-apps": 'test "$1" = terminal-command && echo ghostty'}

    def session_env(self, **kw):
        return {l.split("\t", 1)[1].split(" = ")[0]: l.split(" = ", 1)[1] for l in self.load(**kw)[2] if l.startswith("env\t")}

    def test_the_session_environment_for_apps(self):
        e = self.session_env(tools=self.TERMINAL, on_path=["qt6ct"])
        self.assertEqual({k: e.get(k) for k in ("ELECTRON_OZONE_PLATFORM_HINT", "QT_QPA_PLATFORMTHEME", "TERMINAL")},
                         {"ELECTRON_OZONE_PLATFORM_HINT": "auto", "QT_QPA_PLATFORMTHEME": "qt6ct", "TERMINAL": "ghostty"})

    def test_the_ssh_agent_that_listens(self):
        # The keyring's agent before OpenSSH's; none listening: none set; one set before Hyprland stays.
        self.assertTrue(self.session_env(sockets=["openssh_agent", "gcr/ssh"])["SSH_AUTH_SOCK"].endswith("/run/gcr/ssh"))
        self.assertTrue(self.session_env(sockets=["gnupg/S.gpg-agent.ssh"])["SSH_AUTH_SOCK"].endswith("/run/gnupg/S.gpg-agent.ssh"))
        self.assertNotIn("SSH_AUTH_SOCK", self.session_env())
        self.assertNotIn("SSH_AUTH_SOCK", self.session_env(sockets=["gcr/ssh"], env={"SSH_AUTH_SOCK": "/run/mine"}))

    def test_the_session_environment_leaves_out_what_is_missing(self):
        e = self.session_env(tools={"drift-default-apps": "exit 0"})
        self.assertEqual(e.get("ELECTRON_OZONE_PLATFORM_HINT"), "auto")
        self.assertNotIn("QT_QPA_PLATFORMTHEME", e, "no qt6ct installed")
        self.assertNotIn("TERMINAL", e, "no terminal chosen")
        self.assertNotIn("TERMINAL", self.session_env(), "no drift-default-apps")

    def test_the_session_environment_follows_default_apps_after_a_reload(self):
        # hl.env outlives a reload in Hyprland's environment: a value Drift set before is Drift's to
        # change (a new terminal in Default Apps), one set by anyone else stays.
        sig = {"HYPRLAND_INSTANCE_SIGNATURE": "sig1"}
        self.session_env(tools=self.TERMINAL, env=sig)
        self.assertIn("TERMINAL=ghostty\n", self.env_state["drift-env-sig1"])
        e = self.session_env(tools=self.TERMINAL, env={**sig, "TERMINAL": "foot"}, runtime={"drift-env-sig1": "TERMINAL=foot\n"})
        self.assertEqual(e.get("TERMINAL"), "ghostty", "Drift's own value of before: the new choice")
        self.assertIn("TERMINAL=ghostty\n", self.env_state["drift-env-sig1"])
        e = self.session_env(tools=self.TERMINAL, env={**sig, "TERMINAL": "foot"}, runtime={"drift-env-sig1": "TERMINAL=kitty\n"})
        self.assertNotIn("TERMINAL", e, "someone else's value: left")
        self.assertNotIn("TERMINAL", self.env_state["drift-env-sig1"], "and no longer Drift's")
        # No terminal chosen now: Drift's old value stays Drift's for the next choice.
        self.session_env(tools={"drift-default-apps": "exit 0"}, env={**sig, "TERMINAL": "foot"}, runtime={"drift-env-sig1": "TERMINAL=foot\n"})
        self.assertIn("TERMINAL=foot\n", self.env_state["drift-env-sig1"])

    def test_the_session_environment_keeps_what_is_set(self):
        e = self.session_env(tools=self.TERMINAL, on_path=["qt6ct"],
                             env={"ELECTRON_OZONE_PLATFORM_HINT": "x11", "QT_QPA_PLATFORMTHEME": "gtk3", "TERMINAL": "foot"})
        for key in ("ELECTRON_OZONE_PLATFORM_HINT", "QT_QPA_PLATFORMTHEME", "TERMINAL"):
            self.assertNotIn(key, e, "already set: Drift leaves it")

    def test_a_fresh_store_gives_the_defaults(self):
        c = self.config(self.load(settings={})[2])
        want = {"general.gaps_in": "12", "general.gaps_out": "12", "general.border_size": "0", "decoration.rounding": "14",
                "decoration.blur.enabled": "true", "decoration.blur.passes": "2", "animations.enabled": "true",
                "input.kb_layout": "de", "input.touchpad.natural_scroll": "true",
                "input.touchpad.tap_to_click": "true", "XCURSOR_THEME": "Bibata-Modern-Ice", "XCURSOR_SIZE": "28",
                "HYPRCURSOR_THEME": "Bibata-Modern-Ice", "HYPRCURSOR_SIZE": "28"}
        self.assertEqual({k: c.get(k) for k in want}, want)
        for key in ("input.kb_model", "input.kb_variant", "input.kb_options", "input.repeat_delay", "input.repeat_rate", "input.sensitivity", "input.follow_mouse", "input.accel_profile", "cursor.no_warps",
                    "input.left_handed", "input.scroll_factor", "input.touchpad.scroll_factor", "input.touchpad.disable_while_typing",
                    "input.touchpad.clickfinger_behavior", "input.touchpad.middle_button_emulation"):
            self.assertNotIn(key, c, "at Hyprland's own value: left out")
        lines = self.load(settings={}, touchpads=["ACME0AB1:00 12AB:34CD Touchpad"])[2]
        self.assertEqual(self.devices(lines), [], "both speeds at 0: the touchpad left alone")

    def test_settings_take_effect_and_bad_values_fall_back(self):
        c = self.config(self.load(settings={"gapsIn": "4", "blur": 0, "animations": "false"},
                                  input={"kbLayout": 'us,de', "kbModel": "pc105", "cursorTheme": 'x" os.exit(1) --', "cursorSize": 500,
                                         "compose": "bogus", "repeatRate": 0})[2])
        self.assertEqual(c["general.gaps_in"], "4")
        self.assertEqual(c["decoration.blur.enabled"], "false")
        self.assertEqual(c["animations.enabled"], "false")
        self.assertEqual((c["input.kb_layout"], c["input.kb_model"]), ("us,de", "pc105"))
        self.assertEqual((c["XCURSOR_THEME"], c["XCURSOR_SIZE"], c["decoration.rounding"]), ("Bibata-Modern-Ice", "28", "14"))
        self.assertEqual(c["input.kb_options"], "grp:alt_shift_toggle", "a bad Compose choice is off, two layouts get the default switch key")
        self.assertNotIn("input.repeat_rate", c)

    def test_reduce_motion_turns_the_window_animations_off(self):
        for on in (True, "true"):
            c = self.config(self.load(store={"$version": 1, "driftStyle": {"reduceMotion": on}, "driftHypr": {"animations": True}})[2])
            self.assertEqual(c["animations.enabled"], "false", f"Reduce motion {on!r}: Hyprland's animations off")
        c = self.config(self.load(store={"$version": 1, "driftStyle": {"reduceMotion": False}, "driftHypr": {}})[2])
        self.assertEqual(c["animations.enabled"], "true", "Reduce motion off: drift · Windows decides")

    def test_window_corners_follow_the_corner_rounding(self):
        for corner, want in ((100, "14"), (50, "7"), ("25", "4"), (0, "0"), (500, "14"), ("x", "14"), (None, "14")):
            style = {} if corner is None else {"cornerRounding": corner}
            c = self.config(self.load(store={"$version": 1, "driftStyle": style, "driftHypr": {"rounding": 30}})[2])
            self.assertEqual(c["decoration.rounding"], want, f"Corner rounding {corner!r}; driftHypr.rounding is gone")

    def test_the_window_radius_is_the_scales_radius_m(self):
        repo = Path(__file__).parents[2]
        m = re.search(r"var radius = \{[^}]*\bm: (\d+)", (repo / "kit/qs/scale.js").read_text())
        w = re.search(r"^WINDOW_RADIUS = (\d+)$", (repo / "parts/hypr/apply.py").read_text(), re.M)
        self.assertEqual(m.group(1), w.group(1))

    def test_every_input_option_takes_effect(self):
        lines = self.load(input={"kbLayout": "de,us(intl)", "kbModel": "pc105", "layoutSwitch": "ctrlShift", "compose": "menu",
                                 "repeatDelayMs": 300, "repeatRate": 40, "followMouse": 2, "accelProfile": "flat", "noWarps": True, "mouseSpeed": -3, "touchpadSpeed": 5,
                                 "naturalScroll": False, "tapToClick": False, "cursorTheme": "Adwaita", "cursorSize": 32},
                          touchpads=["ACME0AB1:00 12AB:34CD Touchpad", "Apple Inc. Magic Trackpad"])[2]
        c = self.config(lines)
        want = {"input.kb_layout": "de,us", "input.kb_variant": ",intl", "input.kb_model": "pc105",
                "input.kb_options": "grp:ctrl_shift_toggle,compose:menu", "input.repeat_delay": "300", "input.repeat_rate": "40",
                "input.follow_mouse": "2", "input.accel_profile": "flat", "cursor.no_warps": "true", "input.sensitivity": "-0.3", "input.touchpad.natural_scroll": "false",
                "input.touchpad.tap_to_click": "false", "XCURSOR_THEME": "Adwaita", "XCURSOR_SIZE": "32",
                "HYPRCURSOR_THEME": "Adwaita", "HYPRCURSOR_SIZE": "32"}
        self.assertEqual({k: c.get(k) for k in want}, want)
        self.assertEqual(self.devices(lines), ["{name=acme0ab1:00-12ab:34cd-touchpad,sensitivity=0.5}",
                                               "{name=apple-inc.-magic-trackpad,sensitivity=0.5}"], "every touchpad, not the mouse")

    def test_each_mouse_and_touchpad_option_reaches_hyprland(self):
        # One test per option, each against Hyprland's own default.
        for key, value, option, want in (("leftHanded", True, "input.left_handed", "true"),
                                         ("mouseScrollPercent", 150, "input.scroll_factor", "1.5"),
                                         ("touchpadScrollPercent", 50, "input.touchpad.scroll_factor", "0.5"),
                                         ("disableWhileTyping", False, "input.touchpad.disable_while_typing", "false"),
                                         ("twoFingerRightClick", True, "input.touchpad.clickfinger_behavior", "true"),
                                         ("middleClickEmulation", True, "input.touchpad.middle_button_emulation", "true")):
            c = self.config(self.load(input={key: value})[2])
            self.assertEqual(c.get(option), want, key)

    def test_caps_lock_as_ctrl_or_escape(self):
        self.assertEqual(self.config(self.load(input={"kbLayout": "de", "capsLock": "ctrl"})[2])["input.kb_options"], "ctrl:nocaps")
        self.assertEqual(self.config(self.load(input={"kbLayout": "de", "capsLock": "escape", "compose": "ralt"})[2])["input.kb_options"],
                         "compose:ralt,caps:escape")
        self.assertEqual(self.config(self.load(input={"kbLayout": "de", "capsLock": "escape", "compose": "caps"})[2])["input.kb_options"],
                         "compose:caps", "Compose has Caps Lock: its own option is left out")
        self.assertNotIn("input.kb_options", self.config(self.load(input={"kbLayout": "de", "capsLock": "bogus"})[2]))

    def test_pointer_options_are_written_only_when_changed(self):
        c = self.config(self.load(input={"accelProfile": "adaptive", "followMouse": 0})[2])
        self.assertEqual((c["input.accel_profile"], c["input.follow_mouse"]), ("adaptive", "0"))
        self.assertNotIn("cursor.no_warps", c)
        c = self.config(self.load(input={"accelProfile": "bogus", "noWarps": False})[2])
        for key in ("input.accel_profile", "cursor.no_warps", "input.follow_mouse"):
            self.assertNotIn(key, c)

    def test_one_layout_has_no_switch_key(self):
        c = self.config(self.load(input={"kbLayout": "fr", "layoutSwitch": "shifts"})[2])
        self.assertNotIn("input.kb_options", c)
        c = self.config(self.load(input={"kbLayout": "fr", "compose": "ralt"})[2])
        self.assertEqual(c["input.kb_options"], "compose:ralt")
        c = self.config(self.load(input={"kbLayout": "fr,de", "layoutSwitch": "shifts"})[2])
        self.assertEqual(c["input.kb_options"], "grp:shifts_toggle")

    def test_the_mouse_speed_leaves_the_touchpad_alone(self):
        lines = self.load(input={"mouseSpeed": 4}, touchpads=["ACME02CD:00 12AB:0002 Touchpad"])[2]
        self.assertEqual(self.config(lines)["input.sensitivity"], "0.4")
        self.assertEqual(self.devices(lines), ["{name=acme02cd:00-12ab:0002-touchpad,sensitivity=0}"])

    def test_a_touchscreen_goes_to_its_monitor(self):
        # By description; a broken or doubled entry is left out, the rest stays.
        lines = self.load(input={"touchOutputs": [
            {"device": "acme0003:00-12ab:0003", "monitor": "Sample Display Corp. 0x0001"},
            {"device": "acme0003:00-12ab:0003", "monitor": "SMP 0x0001"},
            {"device": "bad name", "monitor": "SMP 0x0001"},
            {"device": "wacom-intuos-pt-m-pen", "monitor": "Acme Inc. ACME U2700Q 1234"}]})[2]
        self.assertEqual(self.devices(lines), ["{name=acme0003:00-12ab:0003,output=desc:Sample Display Corp. 0x0001}",
                                               "{name=wacom-intuos-pt-m-pen,output=desc:Acme Inc. ACME U2700Q 1234}"])
        self.assertEqual(self.devices(self.load(input={"touchOutputs": []})[2]), [])

    # What `drift apply` wrote before Keyboard & Mouse had its own store, for
    # a laptop's store (natural scrolling, tap to click, model pc105) and for one
    # with every old key changed.
    BEFORE = {
        "laptop": ({"kbModel": "pc105"}, """-- generated by drift apply, do not edit: Settings → Windows (~/.config/drift/settings.json)

hl.config({
	general = {
		gaps_in = 12,
		gaps_out = 12,
		border_size = 0,
	},
	decoration = {
		rounding = 12,
		blur = {
			enabled = true,
			passes = 2,
		},
	},
	input = {
		kb_layout = "de",
		kb_model = "pc105",
		follow_mouse = 0,
		touchpad = {
			natural_scroll = true,
			tap_to_click = true,
		},
	},
	animations = {
		enabled = true,
	},
})

hl.env("XCURSOR_THEME", "Bibata-Modern-Ice", true)
hl.env("XCURSOR_SIZE", "28", true)
hl.env("HYPRCURSOR_THEME", "Bibata-Modern-Ice", true)
hl.env("HYPRCURSOR_SIZE", "28", true)
"""),
        "every key": ({"kbLayout": "us,de", "kbModel": "pc105", "followMouse": 1, "naturalScroll": False, "tapToClick": False, "cursorTheme": "Adwaita",
                       "cursorSize": 32, "gapsIn": 4, "border": 2, "rounding": 0, "blur": 0, "animations": False}, """-- generated by drift apply, do not edit: Settings → Windows (~/.config/drift/settings.json)

hl.config({
	general = {
		gaps_in = 4,
		gaps_out = 12,
		border_size = 2,
	},
	decoration = {
		rounding = 0,
		blur = {
			enabled = false,
			passes = 1,
		},
	},
	input = {
		kb_layout = "us,de",
		kb_model = "pc105",
		follow_mouse = 1,
		touchpad = {
			natural_scroll = false,
			tap_to_click = false,
		},
	},
	animations = {
		enabled = false,
	},
})

hl.env("XCURSOR_THEME", "Adwaita", true)
hl.env("XCURSOR_SIZE", "32", true)
hl.env("HYPRCURSOR_THEME", "Adwaita", true)
hl.env("HYPRCURSOR_SIZE", "32", true)
"""),
    }

    def test_a_migrated_store_gives_hyprland_what_it_had(self):
        for name, (old, text) in self.BEFORE.items():
            touchpad = ["ACME0AB1:00 12AB:34CD Touchpad"]
            before = self.load(generated={"hypr-settings.lua": text}, touchpads=touchpad)[2]
            after = self.load(store={"$version": 1, "driftHypr": old}, touchpads=touchpad)[2]
            moved = {k: v for k, v in old.items() if k not in ("gapsIn", "border", "rounding", "blur", "animations")}
            # A store from before keeps the old default; the layouts are an array.
            moved["kbLayout"] = [x for x in str(moved.get("kbLayout", "de")).split(",") if x]
            self.assertEqual(self.store.get("driftInput"), moved, name)
            self.assertEqual(set(self.store.get("driftHypr", {})) & set(moved), set(), name)
            want = self.config(before)
            # follow_mouse: Hyprland's own 1 is now left out. The laptop never stored it, so it gets 1 instead of the 0 it had.
            self.assertIn(want.pop("input.follow_mouse"), ("0" if "followMouse" not in old else "1",), name)
            # Window corners follow Appearance's "Corner rounding": 14 at its 100%.
            want["decoration.rounding"] = "14"
            # The border and shadow colours come from the palette (test_theme.py checks them).
            colours = ("general.col.active_border", "general.col.inactive_border", "decoration.shadow.color")
            want.update({k: v for k, v in self.config(after).items() if k in colours})
            # A window group's tabs take the palette's colours and Appearance's font.
            want.update({k: v for k, v in self.config(after).items() if k.startswith("group.") and ("col" in k or "color" in k or "font_family" in k)})
            if name == "every key":
                # Two layouts now come with a key to switch them: the one thing that is new.
                want["input.kb_options"] = "grp:alt_shift_toggle"
            self.assertEqual(self.config(after), want, name)
            self.assertEqual(self.devices(after), self.devices(before), name)
        self.assertEqual(self.load(store={"$version": 1, "driftHypr": {"kbModel": "pc105"}}) and self.store["driftInput"], {"kbModel": "pc105", "kbLayout": ["de"]},
                         "the keyboard model carries over")

    def test_blur_becomes_off_light_or_strong(self):
        for old, new in ((0, "false"), (1, "2"), (2, "2"), (3, "4"), (4, "4"), (8, "4")):
            c = self.config(self.load(store={"$version": 1, "driftHypr": {"blur": old}})[2])
            self.assertEqual(c["decoration.blur.passes"] if old else c["decoration.blur.enabled"], new, old)

    LID = ["SWITCH:ON:LID SWITCH", "SWITCH:OFF:LID SWITCH"]

    def lid_binds(self, binds):
        return {k: v for k, v in binds.items() if k.upper() in self.LID}

    def monitors(self, lines):
        return [l.split(" ", 1)[1] for l in lines if l.startswith("rule\tmonitor ")]

    def test_lid_hibernate_is_ours_not_loginds(self):
        # logind's lid action is suspend, so a lid that hibernates is bound by lid.lua.
        for idle in ({"lidUndocked": "hibernate"}, {"lidClosed": "hibernate"}, {"lidClosed": "hibernate", "lidUndocked": "hibernate"}):
            self.assertNotEqual(self.lid_binds(self.load(idle=idle, monitors=["eDP-1"])[0]), {}, idle)

    def test_lid_suspend_leaves_it_to_logind(self):
        self.assertEqual(self.lid_binds(self.load()[0]), {}, "no lid-settings.lua: logind's own handling")
        self.assertEqual(self.lid_binds(self.load(idle={})[0]), {}, "default: suspend")
        self.assertEqual(self.lid_binds(self.load(idle={"lidClosed": "nothing", "lidUndocked": "nothing"})[0]), {}, "nothing either way")
        self.assertEqual(self.lid_binds(self.load(idle={"lidClosed": "bogus"})[0]), {}, "a bad value falls back to suspend")

    def test_lid_screen_off_turns_the_internal_screen_off_and_back(self):
        binds, _, lines = self.load(idle={"lidClosed": "screenOff"}, monitors=["eDP-1", "DP-3"])
        lid = self.lid_binds(binds)
        self.assertEqual(len(lid), 2)
        for line in lid.values():
            self.assertIn("\tlocked\t", line)
            self.assertNotIn("drift-lock", line)
        # Pressed in order: close (eDP-1 off, DP-3 left alone), open (back with the mode it had).
        # hl.monitor merges into closing's rule for eDP-1, so opening says outright that it is on
        # (without disabled=false the merged rule kept it off).
        self.assertEqual(self.monitors(lines), ["{disabled=true,output=eDP-1}",
                                                "{disabled=false,mirror=,mode=2880x1800@60.000,output=eDP-1,position=0x0,scale=2}"])
        self.assertEqual(self.runtime, {}, "the saved state is gone after opening")

    def test_lid_open_applies_the_display_profile(self):
        # Opening turns the internal screen on as it was, then drift-displays applies the
        # profile of the screens there are now (the same way as a monitor that comes).
        user = self.GOT + """
got("close", mock.press("switch:on:Lid Switch") .. mock.timers())
got("open", mock.press("switch:off:Lid Switch") .. mock.timers())
"""
        got = self.got(self.load(idle={"lidClosed": "screenOff"}, monitors=["eDP-1", "DP-3"], tools={"drift-displays": ""}, user=user)[2])
        self.assertNotIn("drift-displays apply", got["close"])
        self.assertRegex(got["open"], r"lua\[\].*exec_cmd\(\S+/\.local/bin/drift-displays apply\)")
        # Without drift-displays: as before, nothing to apply.
        got = self.got(self.load(idle={"lidClosed": "screenOff"}, monitors=["eDP-1", "DP-3"], user=user)[2])
        self.assertNotIn("drift-displays", got["open"])

    def test_lid_lock_also_locks(self):
        binds = self.load(idle={"lidClosed": "lock"}, monitors=["eDP-1", "DP-3"])[0]
        self.assertIn("exec_cmd($HOME/.local/bin/drift-lock)", binds["switch:on:Lid Switch"])

    def test_lid_opened_without_saved_state_uses_the_preferred_mode(self):
        lines = self.load(idle={"lidClosed": "screenOff"}, monitors=["DP-3"])[2]
        self.assertEqual(self.monitors(lines), ["{disabled=false,mirror=,mode=preferred,output=eDP-1,position=auto,scale=auto}"])

    def test_lid_closed_survives_a_reload(self):
        saved = {"drift-lid.lua": 'return {\n\t{ output = "eDP-1", mode = "3000x1876@60.000", position = "5120x1440", scale = 2 },\n}\n'}
        # monitors.lua turned it on again: off once more, while another screen is there.
        lines = self.load(idle={"lidClosed": "screenOff"}, monitors=["eDP-1", "DP-3"], lid="closed", runtime=saved)[2]
        self.assertEqual(self.monitors(lines)[0], "{disabled=true,output=eDP-1}")
        # The firmware says open (a stale file from before a crash): left on, file dropped.
        lines = self.load(idle={"lidClosed": "screenOff"}, monitors=["DP-3"], lid="open", runtime=saved)[2]
        self.assertNotIn("{disabled=true,output=eDP-1}", self.monitors(lines))
        # The only screen: never turned off at load, nor by pressing close (then open) after it.
        lines = self.load(idle={"lidClosed": "screenOff"}, monitors=["eDP-1"], runtime=saved)[2]
        self.assertEqual(self.monitors(lines), [])

    def test_lid_closed_on_the_only_screen_only_darkens_it(self):
        # No other screen: Hyprland must keep an output, so eDP stays enabled and only goes dark.
        binds, _, lines = self.load(idle={"lidClosed": "lock", "lidUndocked": "lock"}, monitors=["eDP-1"])
        self.assertEqual(self.monitors(lines), [], "no monitor rule: eDP is never disabled")
        close, opened = binds["switch:on:Lid Switch"], binds["switch:off:Lid Switch"]
        self.assertIn("dpms({action=disable,monitor=eDP-1})", close)
        self.assertIn("exec_cmd($HOME/.local/bin/drift-lock)", close)
        self.assertIn("dpms({action=enable,monitor=eDP-1})", opened)
        self.assertNotIn("!error", close + opened)
        self.assertEqual(self.runtime, {}, "the saved state is gone after opening")
        # With another screen there, the same close disables eDP and leaves DPMS alone.
        binds, _, lines = self.load(idle={"lidClosed": "lock"}, monitors=["eDP-1", "DP-3"])
        self.assertNotIn("dpms(", binds["switch:on:Lid Switch"])
        self.assertIn("{disabled=true,output=eDP-1}", self.monitors(lines))

    SUSPEND = "exec_cmd(out=$(systemctl suspend 2>&1) ||"
    LOCK = "exec_cmd($HOME/.local/bin/drift-lock)"
    DARK = "dpms({action=disable"

    def lid_close(self, idle, monitors):
        """(what closing the lid does, the monitor rules it set) with these driftIdle values."""
        binds, _, lines = self.load(idle=idle, monitors=monitors)
        return binds["switch:on:Lid Switch"], self.monitors(lines)

    def test_lid_closed_without_external_monitors_has_its_own_setting(self):
        # With another screen on, lidClosed acts; with the internal one alone, lidUndocked.
        docked, undocked = ["eDP-1", "DP-3"], ["eDP-1"]
        for idle, alone, other in (
            # lidClosed screen off, the new default for a laptop in a bag: suspend.
            ({"lidClosed": "screenOff"}, {self.SUSPEND}, {"disabled"}),
            ({"lidClosed": "screenOff", "lidUndocked": "lock"}, {self.LOCK, "dpms"}, {"disabled"}),
            ({"lidClosed": "screenOff", "lidUndocked": "nothing"}, set(), {"disabled"}),
            ({"lidClosed": "lock", "lidUndocked": "suspend"}, {self.SUSPEND}, {"disabled", self.LOCK}),
            # Docked suspend: a docked laptop keeps running; alone it follows lidUndocked.
            ({"lidClosed": "suspend", "lidUndocked": "lock"}, {self.LOCK, "dpms"}, set()),
            ({"lidClosed": "nothing", "lidUndocked": "suspend"}, {self.SUSPEND}, set()),
        ):
            for monitors, want in ((undocked, alone), (docked, other)):
                close, rules = self.lid_close(idle, monitors)
                did = {k for k in (self.SUSPEND, self.LOCK) if k in close} | ({"dpms"} if self.DARK in close else set()) | ({"disabled"} if rules else set())
                self.assertEqual(did, want, f"{idle} with {monitors}")
                self.assertNotIn("!error", close)

    def test_an_old_lid_settings_file_never_suspends(self):
        # lid-settings.lua from an older version (only lidClosed): read as the migration will seed it.
        old = {"lid-settings.lua": 'return {\n\tlidClosed = "screenOff",\n}\n'}
        close = self.load(generated=old, monitors=["eDP-1"])[0]["switch:on:Lid Switch"]
        self.assertNotIn(self.SUSPEND, close)
        self.assertIn(self.LOCK, close)

    def test_lid_open_after_nothing_or_suspend_leaves_the_screen_alone(self):
        # The empty saved list: no fallback to the preferred mode, which would reset the panel.
        binds, _, lines = self.load(idle={"lidClosed": "nothing", "lidUndocked": "lock"}, monitors=["eDP-1", "DP-3"])
        self.assertEqual(self.monitors(lines), [])
        self.assertIn("\tlua[]\t", binds["switch:off:Lid Switch"])
        self.assertEqual(self.runtime, {})

    def test_a_lid_set_before_keeps_its_behaviour_without_external_monitors(self):
        # A laptop: lid "screen off" because suspend kills its Wi-Fi. drift migrate seeds
        # lidUndocked from it, so the update never makes the laptop suspend in a bag.
        laptop = {"$version": 1, "driftIdle": {"screenOffMinutes": 15, "lockMinutes": 0, "suspendMinutes": 0,
                                                "lockBeforeSuspend": False, "lidClosed": "screenOff"}}
        binds, _, _ = self.load(store=laptop, monitors=["eDP-1"])
        self.assertEqual(self.store["driftIdle"]["lidClosed"], "screenOff")
        self.assertEqual(self.store["driftIdle"]["lidUndocked"], "lock")
        self.assertNotIn(self.SUSPEND, binds["switch:on:Lid Switch"])
        self.assertIn(self.LOCK, binds["switch:on:Lid Switch"])
        for old, new in (("nothing", "nothing"), ("lock", "lock"), ("suspend", "suspend")):
            self.load(store={"$version": 1, "driftIdle": {"lidClosed": old}})
            self.assertEqual(self.store["driftIdle"]["lidUndocked"], new, old)
        # Set by hand already: left alone; no lid set: nothing seeded (the default, suspend).
        self.load(store={"$version": 1, "driftIdle": {"lidClosed": "screenOff", "lidUndocked": "nothing"}})
        self.assertEqual(self.store["driftIdle"]["lidUndocked"], "nothing")
        self.load(store={"$version": 1, "driftIdle": {"screenOffMinutes": 10}})
        self.assertNotIn("lidUndocked", self.store["driftIdle"])

    GOT = 'local function got(label, v) print("got\t" .. label .. "\t" .. tostring(v)) end\n'

    def got(self, lines):
        return {l.split("\t")[1]: l.split("\t", 2)[2] for l in lines if l.startswith("got\t")}

    def test_lid_open_turns_the_screen_on_whatever_closing_left_in_the_rule(self):
        # (1): Hyprland merges hl.monitor into the rule closing left (disabled = true); the
        # mock merges the same way, so the rule in effect after opening is the test.
        lines = self.load(idle={"lidClosed": "lock"}, monitors=["eDP-1", "DP-3"], user=self.GOT + """
got("closed", mock.monitor("eDP-1"))
mock.press("switch:on:Lid Switch")
got("off", mock.monitor("eDP-1"))
mock.press("switch:off:Lid Switch")
got("open", mock.monitor("eDP-1"))
""")[2]
        got = self.got(lines)
        self.assertEqual(got["closed"], "none")
        self.assertEqual(got["off"], "{disabled=true,output=eDP-1}")
        self.assertEqual(got["open"], "{disabled=false,mirror=,mode=2880x1800@60.000,output=eDP-1,position=0x0,scale=2}")

    UNPLUG = """
mock.state({ monitors = { { name = "eDP-1" }, { name = "DP-3" } } })
got("close", mock.press("switch:on:Lid Switch"))
got("off", mock.monitor("eDP-1"))
-- Hyprland drops the disabled eDP-1 from its list; DP-3 went dark and dropped off (a dock's MST
-- monitor): not unplugged, nothing happens, not even later.
mock.state({ monitors = {} })
got("dark", mock.emit("monitor.removed", { name = "DP-3", dpms_status = false }) .. mock.timers())
got("dark_rule", mock.monitor("eDP-1"))
-- Unplugged while lit: nothing at once (a dock that only blinks), then eDP-1 comes back.
got("unplug", mock.emit("monitor.removed", { name = "DP-3", dpms_status = true }))
got("unplug_rule", mock.monitor("eDP-1"))
got("later", mock.timers())
got("later_rule", mock.monitor("eDP-1"))
-- Hyprland added it: what lidUndocked says, once.
mock.state({ monitors = { { name = "eDP-1" } } })
got("added", mock.emit("monitor.added", { name = "eDP-1" }))
got("again", mock.emit("monitor.added", { name = "eDP-1" }))
got("opened", mock.press("switch:off:Lid Switch"))
"""

    def test_unplugging_the_dock_with_the_lid_closed_does_what_the_undocked_setting_says(self):
        # (2): docked and closed (eDP-1 off), the dock goes: Hyprland would have no output.
        idle = {"lidClosed": "screenOff", "lidUndocked": "lock"}
        got = self.got(self.load(idle=idle, monitors=["eDP-1", "DP-3"], lid="closed", user=self.GOT + self.UNPLUG)[2])
        self.assertEqual(got["close"], "lua[]")
        self.assertEqual(got["off"], "{disabled=true,output=eDP-1}")
        self.assertEqual(got["dark"], "lua[]lua[]")
        self.assertEqual(got["dark_rule"], "{disabled=true,output=eDP-1}")
        self.assertEqual(got["unplug"], "lua[]")
        self.assertEqual(got["unplug_rule"], "{disabled=true,output=eDP-1}")
        self.assertEqual(got["later_rule"], "{disabled=false,mirror=,mode=2560x1440@60.000,output=eDP-1,position=0x0,scale=1}")
        self.assertEqual(got["added"], "lua[dpms({action=disable,monitor=eDP-1}); exec_cmd($HOME/.local/bin/drift-lock)]")
        self.assertEqual(got["again"], "lua[]")
        self.assertEqual(got["opened"], "lua[dpms({action=enable,monitor=eDP-1})]")
        # Undocked suspend: the laptop in the bag suspends.
        got = self.got(self.load(idle={"lidClosed": "screenOff", "lidUndocked": "suspend"}, monitors=["eDP-1", "DP-3"], lid="closed",
                                 user=self.GOT + self.UNPLUG)[2])
        self.assertIn(self.SUSPEND, got["added"])
        self.assertEqual(got["again"], "lua[]")
        # Docked "nothing": eDP-1 stayed on, the dock goes, lidUndocked acts on it straight away.
        got = self.got(self.load(idle={"lidClosed": "nothing", "lidUndocked": "lock"}, monitors=["eDP-1", "DP-3"], lid="closed", user=self.GOT + """
got("close", mock.press("switch:on:Lid Switch"))
mock.state({ monitors = { { name = "eDP-1" } } })
got("unplug", mock.emit("monitor.removed", { name = "DP-3", dpms_status = true }) .. mock.timers())
""")[2])
        self.assertEqual(got["close"], "lua[]")
        self.assertEqual(got["unplug"], "lua[]lua[dpms({action=disable,monitor=eDP-1}); exec_cmd($HOME/.local/bin/drift-lock)]")
        # With the lid open, screens that come and go are none of the lid's business.
        got = self.got(self.load(idle=idle, monitors=["eDP-1", "DP-3"], lid="open", user=self.GOT + """
mock.state({ monitors = { { name = "eDP-1" } } })
got("unplug", mock.emit("monitor.removed", { name = "DP-3" }) .. mock.timers())
""")[2])
        self.assertEqual(got["unplug"], "lua[]lua[]")

    def test_docking_with_the_lid_closed_turns_the_internal_screen_off(self):
        # (2), the other way round: closed in the bag (eDP-1 dark), then docked: eDP-1 must not
        # stay an enabled dark output that holds workspaces.
        got = self.got(self.load(idle={"lidClosed": "screenOff", "lidUndocked": "lock"}, monitors=["eDP-1"], lid="closed", user=self.GOT + """
got("close", mock.press("switch:on:Lid Switch"))
mock.state({ monitors = { { name = "eDP-1" }, { name = "DP-3" } } })
got("dock", mock.emit("monitor.added", { name = "DP-3" }))
got("rule", mock.monitor("eDP-1"))
got("opened", mock.press("switch:off:Lid Switch"))
got("open_rule", mock.monitor("eDP-1"))
""")[2])
        self.assertEqual(got["close"], "lua[dpms({action=disable,monitor=eDP-1}); exec_cmd($HOME/.local/bin/drift-lock)]")
        # Lit before it goes off: Hyprland keeps DPMS through disabling, it would come back dark.
        self.assertEqual(got["dock"], "lua[dpms({action=enable,monitor=eDP-1})]")
        self.assertEqual(got["rule"], "{disabled=true,output=eDP-1}")
        self.assertEqual(got["opened"], "lua[]")
        self.assertEqual(got["open_rule"], "{disabled=false,mirror=,mode=2560x1440@60.000,output=eDP-1,position=0x0,scale=1}")
        # "lock" docked locks again (hyprlock runs once: lock_cmd is `pidof hyprlock || hyprlock`).
        got = self.got(self.load(idle={"lidClosed": "lock", "lidUndocked": "lock"}, monitors=["eDP-1"], lid="closed", user=self.GOT + """
mock.press("switch:on:Lid Switch")
mock.state({ monitors = { { name = "eDP-1" }, { name = "DP-3" } } })
got("dock", mock.emit("monitor.added", { name = "DP-3" }))
got("more", mock.emit("monitor.added", { name = "DP-4" }))
""")[2])
        self.assertEqual(got["dock"], "lua[dpms({action=enable,monitor=eDP-1}); exec_cmd($HOME/.local/bin/drift-lock)]")
        self.assertEqual(got["more"], "lua[exec_cmd($HOME/.local/bin/drift-lock)]")

    def test_a_refused_suspend_locks_and_darkens_and_says_so(self):
        # (3): the lid's suspend, run the way Hyprland runs it (sh -c), with logind refusing.
        close = self.load(idle={"lidClosed": "screenOff", "lidUndocked": "suspend"}, monitors=["eDP-1"])[0]["switch:on:Lid Switch"]
        effect = close.split("\t")[3]
        self.assertTrue(effect.startswith("lua[exec_cmd(") and effect.endswith(")]"), effect)
        cmd = effect[len("lua[exec_cmd("):-2]
        for refused in (True, False):
            with tempfile.TemporaryDirectory(prefix="drift-suspend-") as tmp:
                stubs, log = Path(tmp), Path(tmp) / "calls"
                # drift-lock as `drift install` links it: ~/.local/bin, not on the session's PATH.
                (stubs / ".local/bin").mkdir(parents=True)
                for name, where in (("drift-lock", stubs / ".local/bin"), ("hyprctl", stubs), ("notify-send", stubs)):
                    (where / name).write_text(f'#!/bin/sh\necho "{name} $*" >>"{log}"\n')
                    (where / name).chmod(0o755)
                no = 'echo \'Call to Suspend failed: Operation inhibited by "Steam" (PID 1), reason is "game".\' >&2; exit 1'
                (stubs / "systemctl").write_text(f'#!/bin/sh\necho "systemctl $*" >>"{log}"\n' + (no if refused else "exit 0") + "\n")
                (stubs / "systemctl").chmod(0o755)
                subprocess.run(["sh", "-c", cmd], env={"PATH": f"{stubs}:/usr/bin:/bin", "HOME": tmp}, timeout=20, check=True)
                calls = log.read_text().splitlines()
            self.assertEqual(calls[0], "systemctl suspend")
            if not refused:
                self.assertEqual(calls, ["systemctl suspend"])
                continue
            self.assertEqual(calls[1], "drift-lock ")
            self.assertEqual(calls[2], 'hyprctl dispatch hl.dsp.dpms({ action = "disable" })')
            self.assertTrue(calls[3].startswith("notify-send -a Drift -i system-suspend Could not suspend The lid is closed: locked"), calls[3])
            self.assertIn('inhibited by "Steam"', calls[3])

    RESUME = r"""
local conf = io.open(os.getenv("HOME") .. "/.config/drift/hypridle.conf"):read("a")
local code = conf:match("on%-resume = hyprctl eval '(.-)'\n")
hl.on("test.resume", function() load(code)() end)
got("after_sleep", conf:find("after_sleep_cmd = hyprctl eval '" .. code .. "'\n", 1, true) ~= nil)
got("before", mock.emit("test.resume"))
mock.press("switch:on:Lid Switch")
mock.state({ monitors = { { name = "eDP-1" }, { name = "DP-3" } } })
got("closed", mock.emit("test.resume"))
local real = drift.screens_on
drift.screens_on = nil
got("without", mock.emit("test.resume"))
drift.screens_on = real
"""

    def test_screens_back_on_leave_a_closed_lids_panel_dark(self):
        # (4): hypridle's on-resume (and after_sleep_cmd) turned every screen on, the dark
        # internal one of a closed lid too.
        idle = {"screenOffMinutes": 10, "lidClosed": "screenOff", "lidUndocked": "lock"}
        got = self.got(self.load(idle=idle, monitors=["eDP-1"], lid="closed", user=self.GOT + self.RESUME)[2])
        self.assertEqual(got["before"], "lua[dpms({action=enable,monitor=eDP-1})]")
        self.assertEqual(got["closed"], "lua[dpms({action=enable,monitor=DP-3})]")
        # Hyprland without the module (a broken config): every screen, as before.
        self.assertEqual(got["without"], "lua[dpms({action=enable})]")
        # The lid open again (a stale saved state): every screen.
        got = self.got(self.load(idle=idle, monitors=["eDP-1"], lid="open", user=self.GOT + self.RESUME)[2])
        self.assertEqual(got["closed"], "lua[dpms({action=enable,monitor=eDP-1}); dpms({action=enable,monitor=DP-3})]")
        # Both suspend (logind keeps the lid, nothing bound): defined all the same.
        got = self.got(self.load(idle={"screenOffMinutes": 10}, monitors=["eDP-1"], lid="closed", user=self.GOT + self.RESUME)[2])
        self.assertEqual(got["closed"], "lua[dpms({action=enable,monitor=eDP-1}); dpms({action=enable,monitor=DP-3})]")
        # Waking from sleep the same way.
        self.assertEqual(got["after_sleep"], "true")

    def test_a_lid_settings_file_that_did_not_load_still_locks_while_logind_is_held(self):
        # (5): drift-lid holds logind's lid switch while lid-inhibit is there; a broken
        # lid-settings.lua read as suspend/suspend bound nothing, so the lid did nothing at all.
        inhibit = {"lid-inhibit": "# generated by drift apply\nscreenOff lock\n"}
        for name, text in (("broken", "return {\n\tlidClosed = \n"), ("empty", "return {}\n")):
            binds, _, lines = self.load(generated={**inhibit, "lid-settings.lua": text}, monitors=["eDP-1", "DP-3"])
            self.assertIn(self.LOCK, binds["switch:on:Lid Switch"], name)
            self.assertIn("{disabled=true,output=eDP-1}", self.monitors(lines), name)
            binds = self.load(generated={**inhibit, "lid-settings.lua": text}, monitors=["eDP-1"])[0]
            self.assertIn(self.LOCK, binds["switch:on:Lid Switch"], name)
            self.assertIn(self.DARK, binds["switch:on:Lid Switch"], name)
            # Without lid-inhibit logind keeps the lid: nothing bound, as before.
            self.assertEqual(self.lid_binds(self.load(generated={"lid-settings.lua": text})[0]), {}, name)
        # A file that loads is what counts, lid-inhibit or not.
        binds = self.load(generated={**inhibit, "lid-settings.lua": 'return { lidClosed = "screenOff", lidUndocked = "nothing" }\n'},
                          monitors=["eDP-1", "DP-3"])[0]
        self.assertNotIn(self.LOCK, binds["switch:on:Lid Switch"])

    # drift · Workspaces: three monitors, left to right, a laptop's panel last.
    DESKS = [
        {"desc": "Zenit Communications Inc ZEN PZ270Q EXMPLE000002", "names": ["chat"]},
        {"desc": "desc:MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003", "names": ["web", "ide"]},
        {"desc": "Larkin Group Limited L27q-35 EXMPL001", "names": ["mail", "term"]},
        {"desc": "SMP 0x0002"},
    ]

    def ws_rules(self, lines):
        return {l.split("workspace=")[1].split(",")[0].rstrip("}"): l for l in lines if l.startswith("rule\tworkspace_rule ")}

    def acts(self, user):
        """{label: what was dispatched} for the `print("got", label, value)` lines of `user`, run with
        these workspace settings."""
        lines = self.load(workspaces={"monitors": self.DESKS}, user=self.FREE + 'free("[\\n]")\n' + user)[2]
        return {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}

    STATE = """
local function state(active, ws, focused)
    mock.state({ monitors = {
        { name = "DP-4", description = "Zenit Communications Inc ZEN PZ270Q EXMPLE000002 (DP-4)", active = active[1] },
        { name = "DP-10", description = "MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003", active = active[2] },
        { name = "eDP-1", description = "SMP 0x0002 0x00000000", active = active[3] },
        { name = "HDMI-A-1", description = "Some TV", active = active[4] },
    }, workspaces = ws, focused = focused })
end
local function got(label, v) print("got\t" .. label .. "\t" .. tostring(v)) end
"""

    PLACED = """
local count = {}
hl.get_windows = function(f) local n = count[f.class] or 0 return setmetatable({}, { __len = function() return n end }) end
local function open(class, n) count[class] = n return mock.emit("window.open", { class = class }) end
local function got(label, v) print("got\t" .. label .. "\t" .. tostring(v)) end
got("first", open("brave-browser", 1))
got("second", open("brave-browser", 2))
got("by id", open("mail-client", 1))
got("off", open("code", 1))
got("not listed", open("ghostty", 1))
got("unknown name", open("chat-app", 1))
"""

    def test_autostart_places_the_first_window_of_a_class(self):
        listing = ("# comment | x | place code on web | y\n"
                   "on | Brave | notifications, place brave-browser on web | brave\n"
                   "on | Mail | place mail-client on 221 | mail-client\n"
                   "off | Code | place code on ide | code\n"
                   "on | Chat | place chat-app on nowhere | chat\n")
        lines = self.load(workspaces={"monitors": self.DESKS}, generated={"autostart": listing}, user=self.PLACED)[2]
        got = {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}
        self.assertEqual(got["first"], "lua[window.move({follow=false,window={class=brave-browser},workspace=121})]")
        self.assertEqual(got["second"], "lua[]", "a second window of the class stays where it opens")
        self.assertEqual(got["by id"], "lua[window.move({follow=false,window={class=mail-client},workspace=221})]")
        for label in ("off", "not listed", "unknown name"):
            self.assertEqual(got[label], "lua[]", label)

    SCREENS = STATE + """
local count = {}
hl.get_windows = function(f) local n = count[f.class] or 0 return setmetatable({}, { __len = function() return n end }) end
local function open(class, n) count[class] = n return mock.emit("window.open", { class = class }) end
state({ 121, 221, 1 }, { { id = 121, monitor = "DP-10", windows = 2 }, { id = 1, monitor = "eDP-1", windows = 1 } }, "eDP-1")
got("block", open("brave-browser", 1))
got("second", open("brave-browser", 2))
state({ 121, 221, 1 }, { { id = 121, monitor = "DP-10", windows = 2 }, { id = 122, monitor = "DP-10", windows = 1 }, { id = 1, monitor = "eDP-1", windows = 1 } }, "eDP-1")
got("next app", open("mail-client", 1))
got("no block", open("tv-app", 1))
got("not connected", open("chat-app", 1))
got("by connector", open("panel-app", 1))
"""

    def test_autostart_puts_the_first_window_on_a_workspace_of_its_own_on_its_screen(self):
        # The page offers a screen, not a workspace. A listed monitor: its block's first free
        # id; one without a block: the lowest id no workspace has. Each moved to the screen, silently.
        listing = ("on | Brave | network, screen brave-browser on MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G | brave\n"
                   "on | Mail | screen mail-client on MEGA-VIEW | mail-client\n"
                   "on | TV | screen tv-app on Some TV | tv\n"
                   "on | Chat | screen chat-app on Not There | chat\n"
                   "on | Panel | screen panel-app on eDP-1 | panel\n")
        lines = self.load(workspaces={"monitors": self.DESKS}, generated={"autostart": listing}, user=self.SCREENS)[2]
        got = {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}
        move = "lua[window.move({follow=false,window={class=%s},workspace=%s}); workspace.move({monitor=%s,workspace=%s})]"
        self.assertEqual(got["block"], move % ("brave-browser", 122, "DP-10", 122))
        self.assertEqual(got["second"], "lua[]", "a second window of the class stays where it opens")
        self.assertEqual(got["next app"], move % ("mail-client", 123, "DP-10", 123))
        self.assertEqual(got["no block"], move % ("tv-app", 2, "HDMI-A-1", 2))
        self.assertEqual(got["not connected"], "lua[]")
        self.assertEqual(got["by connector"], move % ("panel-app", 321, "eDP-1", 321), "a connector name too (a monitor without a description)")

    def test_autostart_places_only_right_after_the_login(self):
        # The login's time is a stamp per Hyprland instance, written once: a reload keeps it, and a
        # first window started by hand later opens where you are.
        listing = "on | Brave | place brave-browser on 121 | brave\n"
        env = {"HYPRLAND_INSTANCE_SIGNATURE": "sig1"}
        lines = self.load(generated={"autostart": listing}, user=self.PLACED, env=env)[2]
        got = {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}
        self.assertEqual(got["first"], "lua[window.move({follow=false,window={class=brave-browser},workspace=121})]")
        stamp = int(self.runtime["drift-autostart-sig1"])
        self.assertLessEqual(abs(stamp - time.time()), 5)
        # A reload two minutes in: the stamp stays, still placed.
        two = str(int(time.time()) - 120) + "\n"
        lines = self.load(generated={"autostart": listing}, user=self.PLACED, env=env, runtime={"drift-autostart-sig1": two})[2]
        self.assertIn("got\tfirst\tlua[window.move(", "\n".join(lines))
        self.assertEqual(self.runtime["drift-autostart-sig1"], two)
        # Hours later: nothing moves; another instance's stamp does not count.
        old = {"drift-autostart-sig1": str(int(time.time()) - 4 * 3600) + "\n"}
        lines = self.load(generated={"autostart": listing}, user=self.PLACED, env=env, runtime=old)[2]
        got = {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}
        self.assertEqual(got["first"], "lua[]")
        lines = self.load(generated={"autostart": listing}, user=self.PLACED, env={"HYPRLAND_INSTANCE_SIGNATURE": "sig2"}, runtime=old)[2]
        self.assertIn("got\tfirst\tlua[window.move(", "\n".join(lines))

    def test_autostart_without_places_watches_nothing(self):
        for listing in (None, "on | Brave | network | brave\n"):
            lines = self.load(generated={"autostart": listing} if listing else None)[2]
            self.assertNotIn("rule\ton window.open", lines)

    PICKUP = """
local function got(label, v) print("got\\t" .. label .. "\\t" .. tostring(v)) end
local function win(address, class, pid, ws, floating) return { address = address, class = class, pid = pid, workspace = ws, floating = floating or false,
    title = "Private", monitor = { description = "Panel A 1", name = "DP-1" }, at = { x = 0, y = 0 } } end
local function state(windows, monitors, ws) mock.state({ monitors = monitors or {
        { name = "DP-1", description = "Panel A 1", active = 1 }, { name = "DP-2", description = "Panel B 2", active = 2 } },
    workspaces = ws or { { id = 1, monitor = "DP-1" }, { id = 2, monitor = "DP-2" } }, focused = "DP-2", windows = windows }) end
"""

    def pickup(self, user, mode="always", age=600, runtime=None, root=None):
        env = {"HYPRLAND_INSTANCE_SIGNATURE": "sig1"}
        lines = self.load(generated={"autostart-settings.lua": f'return {{ pickUp = "{mode}" }}\n'}, user=self.PICKUP + user, env=env, root=root,
                          runtime={"drift-autostart-sig1": f"{int(time.time()) - age}\n", **(runtime or {})})
        return lines, {l.split("\t")[1]: l.split("\t", 2)[2] for l in lines[2] if l.startswith("got\t")}

    def test_pickup_off_does_nothing(self):
        (_, start, lines), _ = self.pickup("", mode="off")
        self.assertNotIn("rule\ton window.open", lines)
        self.assertNotIn("$HOME/.local/bin/drift-autostart pick-up", start)
        self.assertNotIn("drift-windows-sig1", self.runtime)

    def test_pickup_records_the_windows_without_titles_and_games(self):
        user = """
state({ win("0x1", "files", 11, 1), win("0x2", "steam_app_42", 12, 1), win("0x3", "notes", 13, "special:pad"), win("0x4", "web", 14, 2) })
mock.timers()
"""
        (_, start, _), _ = self.pickup(user)
        self.assertEqual(self.runtime["drift-windows-sig1"], "window\tfiles\t11\t0\t1\tPanel A 1\tDP-1\nwindow\tweb\t14\t0\t2\tPanel A 1\tDP-1\n"
                                                             "shown\t1\tPanel A 1\tDP-1\nshown\t2\tPanel B 2\tDP-2\n")
        self.assertTrue(any(" pick-up" in s for s in start) and any(" record " in s for s in start), start)

    def test_pickup_records_nothing_before_the_login_settled_or_while_logging_out(self):
        shot = 'state({ win("0x1", "files", 11, 1) })\n'
        self.pickup(shot + "mock.timers()\n", age=5)
        self.assertNotIn("drift-windows-sig1", self.runtime, "a freeze in the first minutes keeps the list from before")
        self.pickup(shot + "drift.pick_up_done({}) mock.timers()\n", age=5)
        self.assertIn("drift-windows-sig1", self.runtime, "settled once every app is back")
        self.pickup(shot + "drift.pick_up_hold() mock.timers()\n")
        self.assertNotIn("drift-windows-sig1", self.runtime, "Log out closes the windows")

    def test_pickup_puts_windows_back(self):
        user = """
local function open(w) return mock.emit("window.open", w) end
local plain = { class = "notes", with = {}, without = { { "--profile=work" } }, monitor = "Panel A 1", name = "DP-9", workspace = 21, floating = false }
local work = { class = "notes", with = { "--profile=work" }, without = {}, monitor = "Panel B 2", name = "DP-9", workspace = 1, floating = false }
local gone = { class = "web", with = {}, without = {}, monitor = "Panel C 3", name = "DP-3", workspace = 40, floating = false }
state({})
drift.pick_up_expect({ plain, work, gone })
got("work", open(win("0x1", "notes", 71, 2)))
got("splash", open(win("0x2", "notes", 72, 2, true)))
got("plain", open(win("0x3", "notes", 72, 2)))
got("third", open(win("0x4", "notes", 72, 2)))
got("gone", open(win("0x5", "web", 73, 2)))
got("other", open(win("0x6", "files", 74, 2)))
"""
        root = {"/proc/71/cmdline": "notes\0--profile=work\0", "/proc/72/cmdline": "notes\0"}
        _, got = self.pickup(user, root=root)

        def moved(label):
            return re.findall(r"workspace=(\d+)\}\)|monitor=([\w-]+)", got[label])[:2]
        self.assertEqual(moved("plain"), [("21", ""), ("", "DP-1")])
        self.assertEqual(moved("splash"), moved("plain"), "a splash goes along and does not use the place up")
        self.assertEqual(moved("work"), [("3", ""), ("", "DP-2")], "id 1 is another monitor's now: a free one")
        self.assertEqual(moved("gone"), [("3", ""), ("", "DP-2")], "its monitor is not connected: the focused one's")
        self.assertEqual((got["third"], got["other"]), ("lua[]", "lua[]"))
        self.assertIn("follow=false", got["plain"])

    def test_workspaces_without_monitors_make_no_blocks(self):
        for ws in (None, {}, {"monitors": [{"names": ["x"]}, "bogus", {"desc": 'a"b'}]}):
            binds, _, lines = self.load(workspaces=ws, user=self.FREE + 'free("[\\n]")\n')
            self.assertEqual(self.ws_rules(lines), {}, ws)
            self.assertNotIn("SUPER + A", binds, "swapping needs listed monitors")
            self.assertNotIn("slidevert", "\n".join(lines))
            self.assertIn("function\tdrift_launch_workspace", lines, "the module's hooks that do nothing")

    def test_workspace_keys_without_monitors_use_hyprlands_own(self):
        # A fresh install (driftWorkspaces.monitors empty) has the README's keys: Super+1…9 on
        # the plain ids, the wheel and Page through r+1 / r-1 (the focused monitor's, no wrapping).
        user = self.FREE + """
got("before", mock.press("SUPER + 2"))
free("[\\n]")
for _, k in ipairs({ "SUPER + 2", "SUPER + SHIFT + 2", "SUPER + 9", "SUPER + mouse_down", "SUPER + mouse_up", "SUPER + CTRL + mouse_down",
                     "SUPER + Page_Down", "SUPER + CTRL + Page_Up" }) do
    got(k, mock.press(k))
end
"""
        for ws in (None, {}):
            binds, _, lines = self.load(workspaces=ws, user=user)
            got = {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}
            self.assertEqual(got["before"], "unbound", "yours first: bound once the config has loaded")
            self.assertEqual(got["SUPER + 2"], "lua[focus({workspace=2})]", ws)
            self.assertEqual(got["SUPER + SHIFT + 2"], "lua[window.move({workspace=2})]")
            self.assertEqual(got["SUPER + 9"], "lua[focus({workspace=9})]")
            self.assertEqual(got["SUPER + mouse_down"], "lua[focus({workspace=r+1})]")
            self.assertEqual(got["SUPER + mouse_up"], "lua[focus({workspace=r-1})]")
            self.assertEqual(got["SUPER + CTRL + mouse_down"], "lua[window.move({workspace=r+1})]")
            self.assertEqual(got["SUPER + Page_Down"], "lua[focus({workspace=r+1})]")
            self.assertEqual(got["SUPER + CTRL + Page_Up"], "lua[window.move({workspace=r-1})]")
            self.assertTrue(binds["SUPER + 2"].endswith("\tworkspace 2"), "no 'of the monitor' without blocks")
        # The page's switches hold without blocks too; your own key wins.
        lines = self.load(workspaces={"keys": False, "scroll": False}, user=self.FREE + 'free("[\\n]")\n')[2]
        self.assertFalse([l for l in lines if l.startswith(("bind\tSUPER + 2", "bind\tSUPER + mouse_down", "bind\tSUPER + Page_Up"))])
        binds = self.load(user=self.FREE + 'hl.bind("SUPER + 2", hl.dsp.exec_cmd("mine"))\nfree("[" .. bind_json(64, "2") .. "\\n]")\n')[0]
        self.assertIn("exec_cmd(mine)", binds["SUPER + 2"])

    def test_workspace_blocks_per_monitor(self):
        binds, _, lines = self.load(workspaces={"monitors": self.DESKS}, user=self.FREE + self.ALL_DESKS + 'free("[\\n]")\n')
        rules = self.ws_rules(lines)
        self.assertEqual(len(rules), 200)
        self.assertEqual(sorted(rules, key=int)[::50], ["1", "101", "201", "301"])
        self.assertNotIn("51", rules)
        self.assertEqual(rules["21"], "rule\tworkspace_rule {default=true,default_name=chat,monitor=desc:Zenit Communications Inc ZEN PZ270Q EXMPLE000002,workspace=21}")
        self.assertIn("default_name=ide,monitor=desc:MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003,", rules["122"])
        self.assertIn("default=true,default_name=mail,", rules["221"])
        self.assertEqual(rules["20"], "rule\tworkspace_rule {monitor=desc:Zenit Communications Inc ZEN PZ270Q EXMPLE000002,workspace=20}")
        self.assertIn("default=true,monitor=desc:SMP 0x0002,", rules["321"])
        self.assertNotIn("persistent", "\n".join(rules.values()))
        for key in ("SUPER + mouse_down", "SUPER + mouse_up", "SUPER + CTRL + mouse_down", "SUPER + CTRL + mouse_up",
                    "SUPER + A", "SUPER + S", "SUPER + D"):
            self.assertIn(key, binds)

    # The three desks of DESKS connected (a swap key needs both its monitors).
    ALL_DESKS = """mock.state({ monitors = {
    { name = "DP-4", description = "Zenit Communications Inc ZEN PZ270Q EXMPLE000002" },
    { name = "DP-10", description = "MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003" },
    { name = "DP-11", description = "Larkin Group Limited L27q-35 EXMPL001" } } })
"""

    def test_workspace_settings_change_the_blocks(self):
        two = [{"desc": "A", "default": 5, "names": ["web", "web", "x y", "bad\\"], "persistent": True}, {"desc": "B", "default": 99}]
        ab = 'mock.state({ monitors = { { name = "DP-1", description = "A" }, { name = "DP-2", description = "B" } } })\n'
        binds, _, lines = self.load(workspaces={"monitors": two, "scroll": False, "swapKeys": True}, user=self.FREE + ab + 'free("[\\n]")\n')
        rules = self.ws_rules(lines)
        self.assertEqual(rules["5"], "rule\tworkspace_rule {default=true,default_name=web,monitor=desc:A,persistent=true,workspace=5}")
        self.assertIn("default_name=x y,", rules["6"], "a name twice: the second left out")
        self.assertNotIn("default_name", rules["7"])
        self.assertIn("default=true,", rules["121"], "a default outside the block falls back to 21")
        self.assertNotIn("SUPER + mouse_down", binds)
        self.assertIn("SUPER + A", binds)
        self.assertNotIn("SUPER + S", binds, "two monitors: only A")
        binds = self.load(workspaces={"monitors": two, "swapKeys": False}, user=self.FREE + ab + 'free("[\\n]")\n')[0]
        self.assertNotIn("SUPER + A", binds)

    def test_swap_keys_follow_the_connected_monitors(self):
        # Listed but not connected, no key; one monitor, none; a monitor that comes binds its
        # pair, one that goes unbinds it.
        two = [{"desc": "A"}, {"desc": "B"}]
        one = 'mock.state({ monitors = { { name = "DP-1", description = "A" } } })\n'
        binds = self.load(workspaces={"monitors": two}, user=self.FREE + one + 'free("[\\n]")\n')[0]
        self.assertNotIn("SUPER + A", binds)
        both = 'mock.state({ monitors = { { name = "DP-1", description = "A" }, { name = "DP-2", description = "B" } } })\n'
        lines = self.load(workspaces={"monitors": two}, user=self.FREE + one + 'free("[\\n]")\n' + both
                          + 'mock.emit("monitor.added", { name = "DP-2" })\nmock.timers()\n')[2]
        self.assertIn("SUPER + A", "\n".join(l for l in lines if l.startswith("bind\t")))
        binds = self.load(workspaces={"monitors": two}, user=self.FREE + both + 'free("[\\n]")\n' + one
                          + 'mock.emit("monitor.removed", { name = "DP-2" })\nmock.timers()\n')[0]
        self.assertNotIn("SUPER + A", binds)
        # A swap key of your own stays yours when the monitor comes.
        binds = self.load(workspaces={"monitors": two}, user=self.FREE + one + 'hl.bind("SUPER + A", hl.dsp.exec_cmd("mine"))\n'
                          'free("[" .. bind_json(64, "a") .. "\\n]")\n' + both + 'mock.emit("monitor.added", { name = "DP-2" })\nmock.timers()\n')[0]
        self.assertIn("exec_cmd(mine)", binds["SUPER + A"])
        self.assertNotIn("swap", binds["SUPER + A"])
        self.assertIn("SUPER + mouse_up", binds)

    # A name right below the default (one Super+wheel-up away), both kept.
    KEPT = [{"desc": "Zenit Communications Inc ZEN PZ270Q EXMPLE000002", "default": 10, "names": ["ide", "web"],
               "namesBefore": ["old", "notes"], "keep": ["notes", "nowhere"], "persistent": True},
              {"desc": "MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003", "default": 2, "namesBefore": ["a", "b", "c"]}]

    def test_workspace_names_before_the_default_and_kept(self):
        rules = self.ws_rules(self.load(workspaces={"monitors": self.KEPT})[2])
        desc = "monitor=desc:Zenit Communications Inc ZEN PZ270Q EXMPLE000002,"
        self.assertEqual(rules["10"], f"rule\tworkspace_rule {{default=true,default_name=ide,{desc}persistent=true,workspace=10}}")
        self.assertEqual(rules["9"], f"rule\tworkspace_rule {{default_name=notes,{desc}persistent=true,workspace=9}}")
        self.assertEqual(rules["8"], f"rule\tworkspace_rule {{default_name=old,{desc}workspace=8}}")
        self.assertEqual(rules["11"], f"rule\tworkspace_rule {{default_name=web,{desc}workspace=11}}")
        self.assertNotIn("default_name", rules["7"])
        self.assertIn("default_name=c,", rules["101"], "only one id below a default of 2: the last name fits")
        self.assertNotIn("default_name=b,", "\n".join(rules.values()))
        listing = "on | Notes | place notes-app on notes, place code on web, place x on old | brave\n"
        got = self.acts_with(self.KEPT, self.PLACED_KEPT, generated={"autostart": listing})
        self.assertEqual(got["notes"], "lua[window.move({follow=false,window={class=notes-app},workspace=9})]")
        self.assertEqual(got["web"], "lua[window.move({follow=false,window={class=code},workspace=11})]")
        self.assertEqual(got["old"], "lua[window.move({follow=false,window={class=x},workspace=8})]")
        got = self.acts_with(self.KEPT, self.STATE + """
local ws = require("drift.workspaces")
local function close(id) mock.emit("window.close", { workspace = { id = id } }) return mock.timers() end
-- notes (9) went empty: kept, even before Hyprland marks it persistent. old (8) is not kept.
state({ 9, 101 }, { { id = 9, monitor = "DP-4" } })
got("close notes", close(9))
state({ 8, 101 }, { { id = 8, monitor = "DP-4" } })
got("close old", close(8))
-- first_free: 10 and 9 are kept, 11 has a window, 12 is free; with 12-50 taken, 8 is next below.
state({ 11, 101 }, { { id = 11, monitor = "DP-4", windows = 1 } })
got("free", ws.first_free("DP-4"))
local full = {}
for id = 11, 50 do full[#full + 1] = { id = id, monitor = "DP-4", windows = 1 } end
state({ 11, 101 }, full)
got("free below", ws.first_free("DP-4"))
""")
        self.assertEqual(got["close notes"], "lua[]")
        self.assertEqual(got["close old"], "lua[focus({workspace=10})]")
        self.assertEqual((got["free"], got["free below"]), ("12", "8"))
        start = self.acts_with(self.KEPT, self.STATE + 'state({ 10, 101 }, {})\ngot("start", mock.start())\n', startWorkspace="notes")
        self.assertEqual(start["start"], "lua[focus({workspace=9})]")

    def test_workspaces_come_home_with_their_monitor(self):
        # The dock's monitor is back under another connector name (DP-6 was DP-10): Hyprland
        # leaves its workspaces where they went; the block's come back, the others stay.
        got = self.acts(self.STATE + """
state({ 21, 121, 321 }, { { id = 121, monitor = "eDP-1", windows = 1 }, { id = 122, monitor = "eDP-1", windows = 2 },
    { id = 21, monitor = "eDP-1", windows = 1 }, { id = 123, monitor = "DP-10", windows = 1 } })
got("back", mock.emit("monitor.added", { name = "DP-10", description = "MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003" }))
got("other", mock.emit("monitor.added", { name = "HDMI-A-1", description = "Some TV" }))
""")
        self.assertEqual(got["back"], "lua[workspace.move({monitor=DP-10,workspace=121}); workspace.move({monitor=DP-10,workspace=122})]")
        self.assertEqual(got["other"], "lua[]")

    CURRENT = 'return {\n\t{ output = "desc:Maker Left 1", mode = "2560x1440@60.000", position = "0x0", scale = 1, disabled = false, mirror = "" },\n' \
        '\t{ output = "desc:Maker Right 3", disabled = true, mirror = "" },\n}\n'

    def test_a_reload_keeps_the_display_profile_in_use(self):
        # drift-displays' current.lua goes on top of monitors.lua; not while nwg-displays is open.
        user = self.GOT + 'got("left", mock.monitor("desc:Maker Left 1"))\ngot("right", mock.monitor("desc:Maker Right 3"))\n'
        got = self.got(self.load(tools={"drift-displays": ""}, runtime={"drift/displays/current.lua": self.CURRENT}, user=user)[2])
        self.assertEqual(got["left"], "{disabled=false,mirror=,mode=2560x1440@60.000,output=desc:Maker Left 1,position=0x0,scale=1}")
        self.assertEqual(got["right"], "{disabled=true,mirror=,output=desc:Maker Right 3}")
        arranging = {"drift/displays/current.lua": self.CURRENT, "drift/displays/arranging": "4242"}
        got = self.got(self.load(tools={"drift-displays": ""}, user=user, runtime=arranging, root={"/proc/4242/stat": "4242 (drift-displays)"})[2])
        self.assertEqual(got["left"], "none")
        got = self.got(self.load(tools={"drift-displays": ""}, user=user, runtime=arranging)[2])
        self.assertNotEqual(got["left"], "none", "nwg-displays ended without a word: the profile again")
        broken = self.got(self.load(runtime={"drift/displays/current.lua": "return {"}, user=user)[2])
        self.assertEqual(broken["left"], "none")

    def test_a_monitor_that_comes_or_goes_applies_the_profile(self):
        # one `drift-displays apply` per burst; a dark monitor that drops off (MST) and the
        # internal screen (the lid's) ask for nothing.
        user = self.GOT + """
got("start", mock.start() .. mock.timers())
got("dock", mock.emit("monitor.added", { name = "DP-4" }) .. mock.emit("monitor.added", { name = "DP-5" }) .. mock.timers())
got("dark", mock.emit("monitor.removed", { name = "DP-4", dpms_status = false }) .. mock.timers())
got("lid", mock.emit("monitor.removed", { name = "eDP-1", dpms_status = true }) .. mock.timers())
got("unplug", mock.emit("monitor.removed", { name = "DP-4", dpms_status = true }) .. mock.timers())
"""
        lines = self.load(tools={"drift-displays": ""}, user=user)[2]
        got = self.got(lines)
        for label in ("start", "dock", "unplug"):
            self.assertRegex(got[label], r"^(lua\[\])*lua\[exec_cmd\(\S+/\.local/bin/drift-displays apply\)\]$", label)
        self.assertEqual(got["dock"].count("exec_cmd"), 1)
        self.assertEqual((got["dark"], got["lid"]), ("lua[]lua[]", "lua[]lua[]"))
        self.assertIn("rule\ttimer {timeout=3000,type=oneshot}", lines)
        # Without drift-displays (the part not installed): no handlers.
        self.assertEqual(self.got(self.load(user=user)[2])["dock"], "lua[]lua[]lua[]")

    def test_super_shift_p_switches_the_display_profile(self):
        # Bound once the config has loaded, where the key is free (drift.bind_free).
        free = self.FREE + 'free("[\\n]")\n'
        binds = self.load(tools={"drift-displays": ""}, user=free)[0]
        self.assertRegex(binds["SUPER + SHIFT + P"], r"exec_cmd\(\S+/\.local/bin/drift-displays next\)")
        self.assertNotIn("SUPER + SHIFT + P", self.load(user=free)[0], "the part not installed: the key is free")
        mine = self.FREE + 'hl.bind("SUPER + SHIFT + P", hl.dsp.exec_cmd("mine"))\nfree("[" .. bind_json(65, "P") .. "\\n]")\n'
        self.assertIn("exec_cmd(mine)", self.load(tools={"drift-displays": ""}, user=mine)[0]["SUPER + SHIFT + P"], "yours wins")

    PLACED_KEPT = """
hl.get_windows = function(f) return {} end
local function got(label, v) print("got\t" .. label .. "\t" .. tostring(v)) end
got("notes", mock.emit("window.open", { class = "notes-app" }))
got("web", mock.emit("window.open", { class = "code" }))
got("old", mock.emit("window.open", { class = "x" }))
"""

    def acts_with(self, monitors, user, generated=None, **ws):
        lines = self.load(workspaces=dict(monitors=monitors, **ws), user=user, generated=generated)[2]
        return {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}

    def test_workspace_scroll_stops_at_the_block_edges(self):
        got = self.acts(self.STATE + """
local down, up = "SUPER + mouse_down", "SUPER + mouse_up"
-- Between existing workspaces: m~N, no wrapping.
state({ 21, 121, 321 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 22, monitor = "DP-4", windows = 2 } })
got("21 down", mock.press(down))
got("21 up", mock.press(up))
state({ 22, 121, 321 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 22, monitor = "DP-4", windows = 2 } })
got("22 down", mock.press(down))
got("22 up", mock.press(up))
got("22 ctrl down", mock.press("SUPER + CTRL + mouse_down"))
-- At the block's edges: nothing.
state({ 1 }, { { id = 1, monitor = "DP-4", windows = 1 } })
got("1 up", mock.press(up))
got("1 down", mock.press(down))
state({ 50 }, { { id = 49, monitor = "DP-4", windows = 1 }, { id = 50, monitor = "DP-4", windows = 1 } })
got("50 down", mock.press(down))
got("50 up", mock.press(up))
-- Another monitor's block; an id outside its block; a monitor without a block.
state({ 21, 121 }, { { id = 121, monitor = "DP-10", windows = 1 } }, "DP-10")
got("121 down", mock.press(down))
state({ 21, 7 }, { { id = 7, monitor = "DP-10", windows = 1 } }, "DP-10")
got("stray", mock.press(down))
state({ 21, 121, 321, 900 }, { { id = 900, monitor = "HDMI-A-1", windows = 1 } }, "HDMI-A-1")
got("no block", mock.press(down))
""")
        focus = "lua[focus({{workspace={}}})]"
        self.assertEqual(got["21 down"], focus.format("m~2"))
        self.assertEqual(got["21 up"], focus.format("20"), "grows below the first")
        self.assertEqual(got["22 down"], focus.format("23"), "grows above the last")
        self.assertEqual(got["22 up"], focus.format("m~1"))
        self.assertEqual(got["22 ctrl down"], "lua[window.move({workspace=23})]")
        self.assertEqual((got["1 up"], got["1 down"]), ("lua[]", focus.format("2")))
        self.assertEqual((got["50 down"], got["50 up"]), ("lua[]", focus.format("m~1")))
        self.assertEqual(got["121 down"], focus.format("122"))
        self.assertEqual(got["stray"], focus.format("121"), "back to the block's default first")
        self.assertEqual(got["no block"], "lua[]")

    def test_workspace_step_from_the_bar_goes_per_monitor(self):
        got = self.acts(self.STATE + """
-- DP-10 is not the focused monitor: its own workspaces count.
state({ 21, 121, 321 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 121, monitor = "DP-10", windows = 1 }, { id = 122, monitor = "DP-10", windows = 1 } })
got("down", drift.workspace_step("DP-10", 1))
got("up", drift.workspace_step("DP-10", -1))
""")
        self.assertEqual(got["down"], "focus({workspace=122})", "DP-10's next, though DP-4 has the focus")
        self.assertEqual(got["up"], "focus({workspace=120})", "grows below the first, like Super+wheel")

    def test_workspace_launch_goes_to_an_empty_one_and_back(self):
        got = self.acts(self.STATE + """
local busy = { { id = 21, monitor = "DP-4", windows = 1 }, { id = 24, monitor = "DP-4", windows = 1 }, { id = 121, monitor = "DP-10", windows = 1 } }
state({ 21, 121 }, busy)
got("busy", drift.launch_workspace("DP-4"))
-- The monitor went there and no window came within the timeout: back.
state({ 25, 121 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 25, monitor = "DP-4" } })
got("timeout", mock.timers())
-- A window that lands elsewhere also sends it back; one that lands there keeps it.
state({ 21, 121 }, busy)
drift.launch_workspace("DP-4")
state({ 25, 121 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 25, monitor = "DP-4" } })
got("elsewhere", mock.emit("window.open", { workspace = { id = 121 } }))
state({ 21, 121 }, busy)
drift.launch_workspace("DP-4")
got("landed", mock.emit("window.open", { workspace = { id = 25 } }))
got("landed timeout", mock.timers())
-- Already empty, the block full, no block, unknown monitor: stay.
state({ 22, 121 }, { { id = 22, monitor = "DP-4" } })
got("empty", drift.launch_workspace("DP-4"))
state({ 50, 121 }, { { id = 50, monitor = "DP-4", windows = 1 } })
got("full", drift.launch_workspace("DP-4"))
state({ 21, 121, 321, 900 }, { { id = 900, monitor = "HDMI-A-1", windows = 1 }, { id = 21, monitor = "DP-4" } })
got("no block", drift.launch_workspace("HDMI-A-1"))
got("unknown", drift.launch_workspace("DP-99"))
-- The switcher with a lone window: the next empty one; on an empty one: back.
state({ 121, 121 }, { { id = 121, monitor = "DP-10", windows = 1 } }, "DP-10")
got("switcher", drift.switcher_empty("DP-10"))
state({ 21, 122 }, { { id = 122, monitor = "DP-10" } }, "DP-10")
got("switcher empty", drift.switcher_empty("DP-10"))
""")
        self.assertEqual(got["busy"], "focus({workspace=25})", "above the highest of the block")
        self.assertEqual(got["timeout"], "lua[focus({workspace=21})]")
        self.assertEqual(got["elsewhere"], "lua[focus({workspace=21})]")
        self.assertEqual((got["landed"], got["landed timeout"]), ("lua[]", "lua[]"))
        self.assertEqual(got["empty"], "focus({workspace=22})")
        self.assertEqual(got["full"], "focus({workspace=50})")
        self.assertEqual(got["no block"], "focus({workspace=900})")
        self.assertEqual(got["unknown"], "focus({workspace=21})", "the focused monitor's workspace: nothing happens")
        self.assertEqual(got["switcher"], "focus({workspace=122})")
        self.assertEqual(got["switcher empty"], "focus({workspace=previous})")

    def test_workspace_launch_without_monitors_listed(self):
        # The launcher's "Open apps on an empty workspace" is on by default; with no monitors
        # listed (every fresh install) it goes to the first free id above the current one.
        got = self.acts_with([], self.STATE + """
state({ 2 }, { { id = 1, monitor = "DP-4", windows = 1 }, { id = 2, monitor = "DP-4", windows = 1 }, { id = 3, monitor = "DP-10", windows = 1 }, { id = 5, monitor = "DP-4", windows = 1 } })
got("busy", drift.launch_workspace("DP-4"))
state({ 4 }, { { id = 2, monitor = "DP-4", windows = 1 }, { id = 4, monitor = "DP-4" } })
got("timeout", mock.timers())
state({ 6 }, { { id = 6, monitor = "DP-4" } })
got("empty", drift.launch_workspace("DP-4"))
got("unknown", drift.launch_workspace("DP-99"))
""")
        self.assertEqual(got["busy"], "focus({workspace=4})", "skips 3, which another monitor has")
        self.assertEqual(got["timeout"], "lua[focus({workspace=2})]", "no window came: back")
        self.assertEqual(got["empty"], "focus({workspace=6})", "already empty: stays")
        self.assertEqual(got["unknown"], "focus({workspace=6})")

    def test_workspace_swap_keys_move_the_windows(self):
        got = self.acts(self.STATE + """
state({ 21, 122, 321 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 122, monitor = "DP-10", windows = 2 }, { id = 321, monitor = "eDP-1" } })
drift.recheck_keys()
got("A", mock.press("SUPER + A"))
got("S", mock.press("SUPER + S"))
""")
        self.assertEqual(got["A"].count("window.move("), 3)
        self.assertIn("window.move({follow=false,window={address=0x2101},workspace={id=122,", got["A"])
        self.assertIn("window.move({follow=false,window={address=0x12202},workspace={id=21,", got["A"])
        self.assertEqual(got["S"], "unbound", "monitor 3 (L27q-35) is not connected: no key")

    BACK = """
local function close(id) mock.emit("window.close", { workspace = { id = id } }) return mock.timers() end
-- The last window of 24 closed (it still counted at close time): the default, once the timer ran.
state({ 24, 121 }, { { id = 24, monitor = "DP-4" }, { id = 121, monitor = "DP-10", windows = 1 } })
got("last", close(24))
-- Windows left, the default itself, a kept one, already gone elsewhere, a monitor without a block: stay.
state({ 24, 121 }, { { id = 24, monitor = "DP-4", windows = 1 } })
got("windows left", close(24))
state({ 21, 121 }, { { id = 21, monitor = "DP-4" } })
got("default", close(21))
state({ 24, 121 }, { { id = 24, monitor = "DP-4" } })
hl.get_monitors()[1].active_workspace.is_persistent = true
got("persistent", close(24))
state({ 21, 121 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 24, monitor = "DP-4" } })
got("moved on", close(24))
state({ 21, 121, 321, 900 }, { { id = 900, monitor = "HDMI-A-1" } })
got("no block", close(900))
-- Another monitor than the focused one: its default, the focus stays where it was.
state({ 21, 123 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 123, monitor = "DP-10" } }, "DP-4")
got("other monitor", close(123))
"""

    def test_workspace_back_to_the_default_when_the_last_window_closes(self):
        got = self.acts(self.STATE + self.BACK)
        self.assertEqual(got["last"], "lua[focus({workspace=21})]")
        for label in ("windows left", "default", "persistent", "moved on", "no block"):
            self.assertEqual(got[label], "lua[]", label)
        self.assertEqual(got["other monitor"], "lua[focus({monitor=DP-10}); focus({workspace=121}); focus({monitor=DP-4})]")
        lines = self.load(workspaces={"monitors": self.DESKS}, user=self.STATE + self.BACK)[2]
        self.assertIn("rule\ttimer {timeout=300,type=oneshot}", lines, "looked at after the window is gone, within half a second")
        lines = self.load(workspaces={"monitors": self.DESKS, "backToDefault": False, "toWindows": False}, user=self.STATE + self.BACK)[2]
        self.assertNotIn("rule\ton window.close", lines, "both off: nothing watches closing windows")
        self.assertIn("got\tlast\tlua[]", lines)

    TO_WINDOWS = """
local function close(id) mock.emit("window.close", { workspace = { id = id } }) return mock.timers() end
local function at(active, ws, wins, focused)
    mock.state({ monitors = {
        { name = "DP-4", description = "Zenit Communications Inc ZEN PZ270Q EXMPLE000002 (DP-4)", active = active[1] },
        { name = "DP-10", description = "MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003", active = active[2] },
    }, workspaces = ws, windows = wins, focused = focused })
end
local ws = { { id = 21, monitor = "DP-4", windows = 1 }, { id = 24, monitor = "DP-4" }, { id = 26, monitor = "DP-4", windows = 1 },
    { id = 121, monitor = "DP-10", windows = 1 } }
local wins = { { address = "0xa", workspace = 21, focus_history_id = 3 }, { address = "0xb", workspace = 26, focus_history_id = 1 },
    { address = "0xc", workspace = 121, focus_history_id = 0 }, { address = "0xd", workspace = "special:tray", focus_history_id = 2 } }
-- 24 lost its last window: the monitor's workspace with the window used last (26), not the default.
at({ 24, 121 }, ws, wins)
got("last used", close(24))
-- The default itself emptied: to the windows too.
at({ 21, 121 }, { { id = 21, monitor = "DP-4" }, { id = 26, monitor = "DP-4", windows = 1 }, { id = 121, monitor = "DP-10", windows = 1 } },
    { { address = "0xb", workspace = 26, focus_history_id = 1 }, { address = "0xc", workspace = 121, focus_history_id = 0 } })
got("default emptied", close(21))
-- No other windows in the block (only another monitor's): the default, as before.
at({ 24, 121 }, { { id = 24, monitor = "DP-4" }, { id = 121, monitor = "DP-10", windows = 1 } }, { { address = "0xc", workspace = 121, focus_history_id = 0 } })
got("none left", close(24))
-- Another monitor than the focused one: its windows, the focus goes back.
at({ 21, 123 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 122, monitor = "DP-10", windows = 1 }, { id = 123, monitor = "DP-10" } },
    { { address = "0xa", workspace = 21, focus_history_id = 0 }, { address = "0xe", workspace = 122, focus_history_id = 4 } }, "DP-4")
got("other monitor", close(123))
"""

    def test_workspace_goes_to_its_other_windows_when_the_last_one_closes(self):
        got = self.acts(self.TO_WINDOWS)
        self.assertEqual(got["last used"], "lua[focus({workspace=26})]", "the window used last, its own block only, no special workspace")
        self.assertEqual(got["default emptied"], "lua[focus({workspace=26})]")
        self.assertEqual(got["none left"], "lua[focus({workspace=21})]", "back to the default")
        self.assertEqual(got["other monitor"], "lua[focus({monitor=DP-10}); focus({workspace=122}); focus({monitor=DP-4})]")
        off = self.acts_with(self.DESKS, self.FREE + 'free("[\\n]")\n' + self.STATE + self.TO_WINDOWS, toWindows=False)
        self.assertEqual(off["last used"], "lua[focus({workspace=21})]", "off: back to the default, as before")
        self.assertEqual(off["default emptied"], "lua[]", "off: the default stays empty")
        both = self.load(workspaces={"monitors": self.DESKS, "toWindows": False, "backToDefault": False}, user=self.STATE + self.TO_WINDOWS)[2]
        self.assertNotIn("rule\ton window.close", both, "both off: nothing watches closing windows")

    def test_workspace_functions_for_your_own_config(self):
        got = self.acts(self.STATE + """
local ws = require("drift.workspaces")
local function b(x) local r = ws.block(x) return r and (r.first .. "/" .. r.default .. "/" .. r.last .. "/" .. r.desc) or "nil" end
state({ 21, 121, 321 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 22, monitor = "DP-4", windows = 2 }, { id = 23, monitor = "DP-4" },
    { id = 121, monitor = "DP-10" }, { id = 321, monitor = "eDP-1", windows = 1 } }, "DP-10")
got("block by name", b("DP-4"))
got("block by desc", b("desc:MEGA-VIEW TECHNOLOGY"))
got("block not connected", b("desc:Larkin Group Limited L27q-35 EXMPL001"))
got("block of the focused", b(nil))
got("block of an object", b(hl.get_monitors()[3]))
got("no block", b("HDMI-A-1"))
got("unknown", b("DP-99"))
-- 21 and 22 have windows, 23 is empty: free.
got("free DP-4", ws.first_free("DP-4"))
-- The visible default without windows is free.
got("free DP-10", ws.first_free("DP-10"))
got("free no block", ws.first_free("HDMI-A-1"))
-- Everything from the default up taken: below the default.
local full = {}
for id = 21, 50 do full[#full + 1] = { id = id, monitor = "DP-4", windows = 1 } end
state({ 21, 121 }, full)
got("free below", ws.first_free("DP-4"))
for id = 1, 20 do full[#full + 1] = { id = id, monitor = "DP-4", windows = 1 } end
state({ 21, 121 }, full)
got("free none", ws.first_free("DP-4"))
-- A persistent workspace is taken, windows or not.
state({ 24, 121 }, { { id = 24, monitor = "DP-4" }, { id = 21, monitor = "DP-4" } })
hl.get_workspaces()[2].is_persistent = true
got("free persistent", ws.first_free("DP-4"))
-- step: what the wheel does, as an id.
state({ 22, 121 }, { { id = 21, monitor = "DP-4" }, { id = 22, monitor = "DP-4" }, { id = 25, monitor = "DP-4" } })
got("step next", ws.step(1))
got("step previous", ws.step(-1))
state({ 25, 121 }, { { id = 21, monitor = "DP-4" }, { id = 25, monitor = "DP-4" } })
got("step past the last", ws.step(1))
state({ 50, 121 }, { { id = 50, monitor = "DP-4" } })
got("step at the edge", ws.step(1))
""")
        self.assertEqual(got["block by name"], "1/21/50/Zenit Communications Inc ZEN PZ270Q EXMPLE000002")
        self.assertEqual(got["block by desc"], "101/121/150/MEGA-VIEW TECHNOLOGY CO. LTD. MV27Q28G EXMPLF000003")
        self.assertEqual(got["block not connected"], "201/221/250/Larkin Group Limited L27q-35 EXMPL001")
        self.assertEqual(got["block of the focused"], got["block by desc"])
        self.assertEqual(got["block of an object"], "301/321/350/SMP 0x0002")
        self.assertEqual((got["no block"], got["unknown"]), ("nil", "nil"))
        self.assertEqual(got["free DP-4"], "23")
        self.assertEqual(got["free DP-10"], "121")
        self.assertEqual(got["free no block"], "nil")
        self.assertEqual(got["free below"], "20")
        self.assertEqual(got["free none"], "nil")
        self.assertEqual(got["free persistent"], "22")
        self.assertEqual((got["step next"], got["step previous"]), ("25", "21"))
        self.assertEqual((got["step past the last"], got["step at the edge"]), ("26", "nil"))

    def test_workspace_functions_without_monitors(self):
        lines = self.load(workspaces={"monitors": []}, user="""
local ws = require("drift.workspaces")
print("got\\t" .. tostring(ws.block()) .. "\\t" .. tostring(ws.first_free("MON-1")) .. "\\t" .. tostring(ws.step(1)))
""")[2]
        self.assertIn("got\tnil\tnil\tnil", lines)

    def test_workspace_go_here_at_login(self):
        start = """
local function at_start(label)
    got(label, mock.start())
    got(label .. " added", mock.emit("monitor.added", {}))
end
"""
        def run(ws, user, monitors=None):
            lines = self.load(workspaces=dict(monitors=self.DESKS if monitors is None else monitors, **ws), user=self.STATE + start + user)[2]
            return {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}
        every = "state({ 21, 121, 321 }, {})\n"
        # Nothing set: nothing at start (a reload never sees hyprland.start, so it does nothing either).
        self.assertEqual(run({}, every + 'at_start("none")\n')["none"], "lua[]")
        # A name from the blocks, an id, the monitor too; another name goes to Hyprland as name:.
        got = run({"startWorkspace": "ide"}, every + 'at_start("name")\n')
        self.assertEqual(got["name"], "lua[focus({workspace=122})]")
        self.assertEqual(got["name added"], "lua[]", "once")
        got = run({"startMonitor": "desc:SMP 0x0002", "startWorkspace": "23"}, every + 'at_start("both")\n')
        self.assertEqual(got["both"], "lua[focus({monitor=desc:SMP 0x0002}); focus({workspace=23})]")
        self.assertEqual(run({"startWorkspace": "away"}, every + 'at_start("other")\n')["other"], "lua[focus({workspace=name:away})]")
        # Without blocks it still works.
        self.assertEqual(run({"startWorkspace": "7"}, 'at_start("plain")\n', monitors=[])["plain"], "lua[focus({workspace=7})]")
        # The workspace's monitor (L27q-35, third block) not connected yet: waits for it, not after 30 s.
        got = run({"startWorkspace": "mail"}, every + """
got("early", mock.start())
got("other monitor", mock.emit("monitor.added", {}))
mock.state({ monitors = { { name = "DP-5", description = "Larkin Group Limited L27q-35 EXMPL001", active = 221 } } })
got("its monitor", mock.emit("monitor.added", {}))
got("again", mock.emit("monitor.added", {}))
""")
        self.assertEqual((got["early"], got["other monitor"]), ("lua[]", "lua[]"))
        self.assertEqual(got["its monitor"], "lua[focus({workspace=221})]")
        self.assertEqual(got["again"], "lua[]")
        got = run({"startMonitor": "Nowhere"}, every + 'got("start", mock.start())\nmock.timers()\ngot("late", mock.emit("monitor.added", {}))\n')
        self.assertEqual((got["start"], got["late"]), ("lua[]", "lua[]"), "given up after 30 s")
        # A bad value keeps the default.
        self.assertEqual(run({"startWorkspace": "a\"b"}, every + 'at_start("bad")\n')["bad"], "lua[]")

    LOOK = """
-- What Hyprland does after loading: config.reloaded runs the command, which writes `hyprctl binds -j`
-- to a file and calls drift.free_keys(file).
local function look(dump)
    local cmd
    local real = hl.exec_cmd
    hl.exec_cmd = function(c) if c:find("drift.free_keys", 1, true) then cmd = c end end
    mock.emit("config.reloaded", nil)
    hl.exec_cmd = real
    got("cmd", cmd)
    local file = cmd and cmd:match([[drift%.free_keys%("(.-)"%)]])
    if file and dump then
        local f = io.open(file, "w")
        f:write(dump)
        f:close()
    end
    if drift then drift.free_keys(file) end
end
local function bind_json(mask, key, submap)
    return string.format('{"locked": false, "modmask": %d, "submap": "%s", "key": "%s", "keycode": 0, "description": "x {y}", "dispatcher": "__lua", "arg": "7"},', mask, submap or "", key)
end
"""

    def test_workspace_keys_like_the_wheel_and_per_monitor(self):
        lines = self.load(workspaces={"monitors": self.DESKS}, user=self.STATE + self.LOOK + """
-- Before the list is read nothing is bound; then everything nobody else has.
got("before", mock.press("SUPER + Page_Down"))
look("[" .. bind_json(64, "V") .. "\\n]")
look("[\\n]") -- a second look binds nothing twice
state({ 22, 121, 321 }, { { id = 21, monitor = "DP-4", windows = 1 }, { id = 22, monitor = "DP-4", windows = 2 } })
got("pgdown", mock.press("SUPER + Page_Down"))
got("pgup", mock.press("SUPER + Page_Up"))
got("ctrl pgdown", mock.press("SUPER + CTRL + Page_Down"))
got("1", mock.press("SUPER + 1"))
got("3", mock.press("SUPER + 3"))
state({ 21, 122, 321 }, { { id = 122, monitor = "DP-10", windows = 1 } }, "DP-10")
got("2 on DP-10", mock.press("SUPER + 2"))
got("shift 1 on DP-10", mock.press("SUPER + SHIFT + 1"))
state({ 21, 121, 321, 900 }, { { id = 900, monitor = "HDMI-A-1", windows = 1 } }, "HDMI-A-1")
got("no block", mock.press("SUPER + 4"))
""")[2]
        got = {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}
        self.assertEqual(got["before"], "unbound")
        self.assertIn("j=$(hyprctl binds -j) && printf", got["cmd"])
        self.assertEqual(got["pgdown"], "lua[focus({workspace=23})]")
        self.assertEqual(got["pgup"], "lua[focus({workspace=m~1})]")
        self.assertEqual(got["ctrl pgdown"], "lua[window.move({workspace=23})]")
        self.assertEqual((got["1"], got["3"]), ("lua[focus({workspace=21})]", "lua[focus({workspace=23})]"))
        self.assertEqual(got["2 on DP-10"], "lua[focus({workspace=122})]")
        self.assertEqual(got["shift 1 on DP-10"], "lua[window.move({workspace=121})]")
        self.assertEqual(got["no block"], "lua[]")
        self.assertEqual(len([l for l in lines if l.startswith("bind\tSUPER + ") and "of the monitor" in l]), 18)
        # Default 45: Super+6 would be 51, past the block.
        lines = self.load(workspaces={"monitors": [{"desc": "Zenit", "default": 45}]}, user=self.STATE + self.LOOK + """
look("[\\n]")
state({ 45 }, { { id = 45, monitor = "DP-4", windows = 1 } })
got("5", mock.press("SUPER + 5"))
got("7", mock.press("SUPER + 7"))
""")[2]
        got = {l.split("\t")[1]: l.split("\t")[2] for l in lines if l.startswith("got\t")}
        self.assertEqual((got["5"], got["7"]), ("lua[focus({workspace=49})]", "lua[]"))

    def test_workspace_keys_you_bind_yourself_win(self):
        # The user's own keys (as on a laptop, written with other spellings and in a submap):
        # Drift leaves exactly those alone, so no key runs twice (load() fails on a key bound twice).
        user = self.STATE + self.LOOK + """
hl.bind("SUPER + Page_Down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind("SUPER+SHIFT+1", hl.dsp.window.move({ workspace = "1" }))
for i = 1, 9 do hl.bind("SUPER + " .. i, hl.dsp.focus({ workspace = tostring(i) })) end
look("[" .. bind_json(64, "Page_Down") .. bind_json(65, "1") .. bind_json(64, "Prior", "resize")
     .. (function() local s = "" for i = 1, 9 do s = s .. bind_json(64, tostring(i)) end return s end)() .. "\\n]")
"""
        binds = self.load(workspaces={"monitors": self.DESKS}, user=user)[0]
        self.assertIn("focus({workspace=e+1})", binds["SUPER + Page_Down"], "the user's own")
        self.assertIn("focus({workspace=1})", binds["SUPER + 1"])
        self.assertIn("window.move({workspace=1})", binds["SUPER+SHIFT+1"])
        self.assertNotIn("SUPER + SHIFT + 1", binds)
        self.assertIn("previous workspace", binds["SUPER + Page_Up"], "bound only in a submap: Drift's")
        self.assertIn("window to workspace 2 of the monitor", binds["SUPER + SHIFT + 2"])
        # A list that can't be read (hyprctl not up, cut off) or one from before a reload: nothing bound.
        for dump in ('nil', '""', '"[ {\\"modmask\\": 64, \\"key\\": \\"1\\""'):
            binds = self.load(workspaces={"monitors": self.DESKS}, user=self.STATE + self.LOOK + f"look({dump})\n")[0]
            self.assertNotIn("SUPER + Page_Up", binds, dump)
        binds = self.load(workspaces={"monitors": self.DESKS}, user=self.STATE + self.LOOK + 'drift_free_keys("/old")\n')[0]
        self.assertNotIn("SUPER + Page_Up", binds)
        # Switched off: no workspace key bound.
        lines = self.load(workspaces={"monitors": self.DESKS, "keys": False}, user=self.STATE + self.LOOK + 'look("[\\n]")\n')[2]
        self.assertFalse([l for l in lines if l.startswith("bind\tSUPER + Page_Up")])

    def test_workspace_keys_you_unbind_stay_free(self):
        user = self.STATE + self.LOOK + """
hl.unbind("SUPER + 1")
look("[\\n]")
"""
        binds = self.load(workspaces={"monitors": self.DESKS}, user=user)[0]
        self.assertNotIn("SUPER + 1", binds)
        self.assertIn("previous workspace", binds["SUPER + Page_Up"])

    def test_your_config_after_the_include_wins(self):
        c = self.config(self.load(settings={}, user='hl.config({ general = { gaps_in = 3 } })\n')[2])
        self.assertEqual(c["general.gaps_in"], "3")



HYPRLAND = shutil.which("Hyprland")


def leftovers(folder):
    """Pids of processes started with `folder` in their environment (what Hyprland's exec_cmd left
    running), this one left out."""
    key = str(folder).encode()
    found = []
    for d in Path("/proc").iterdir():
        if not d.name.isdigit() or int(d.name) == os.getpid():
            continue
        try:
            if key in (d / "environ").read_bytes() and (d / "stat").read_text().rsplit(")", 1)[1].split()[0] != "Z":
                found.append(int(d.name))
        except (OSError, IndexError):
            pass
    return found


@unittest.skipUnless(HYPRLAND, "no Hyprland here")
class RealHyprland(unittest.TestCase):
    def wait_gone(self, folder):
        """Until no process of the run is left, before the folder goes: 20 s at most, then what is
        still there is ended (and named on stderr). It belongs to the run, not to what is tested."""
        end = time.monotonic() + 20
        while leftovers(folder) and time.monotonic() < end:
            time.sleep(0.05)
        for pid in leftovers(folder):
            try:
                what = Path(f"/proc/{pid}/cmdline").read_bytes().replace(b"\0", b" ").decode(errors="replace")[:200]
                os.kill(pid, 9)
                print(f"test_hypr: ended a process of the Hyprland run after 20 s: {what}", file=sys.stderr)
            except OSError:
                pass
        end = time.monotonic() + 5
        while leftovers(folder) and time.monotonic() < end:
            time.sleep(0.05)

    def test_hyprland_takes_the_module_and_the_generated_settings(self):
        """Hyprland's own --verify-config: every key the module and hypr-settings.lua set exists in
        this version, and the absolute require finds the file."""
        with tempfile.TemporaryDirectory(prefix="drift-hyprland-") as tmp:
            try:
                home = Path(tmp)
                hypr = home / ".config/hypr"
                hypr.mkdir(parents=True)
                shutil.copy(REPO / "hypr/drift.lua", hypr / "drift.lua")
                shutil.copytree(REPO / "hypr/drift", hypr / "drift")
                (hypr / "hyprland.lua").write_text('require("drift")\n')
                for s in SURFACES:
                    (home / ".config/quickshell" / s).mkdir(parents=True)
                    (home / ".config/quickshell" / s / "shell.qml").touch()
                # core.lua's look() runs `hyprctl binds -j` in the background, retrying for 10 s, and writes
                # into XDG_RUNTIME_DIR after --verify-config has ended: a hyprctl that answers at
                # once ends it, and the folder goes only once nothing of the run is left.
                stub = home / "stub"
                stub.mkdir()
                (stub / "hyprctl").write_text("#!/bin/sh\ncase \"$1\" in binds) echo '[]' ;; esac\n")
                (stub / "hyprctl").chmod(0o755)
                env = {"PATH": f"{stub}:{os.environ['PATH']}", "HOME": str(home), "XDG_CONFIG_HOME": str(home / ".config"), "XDG_RUNTIME_DIR": tmp}
                # The lid binds of hypr/drift/lid.lua are only there when the lid is not "suspend", the workspace
                # rules and keys only with monitors listed; every input key Drift can write, at once (the
                # touchpad's hl.device only where this machine has one).
                (home / ".config/drift").mkdir(parents=True)
                (home / ".config/drift/settings.json").write_text(json.dumps({"driftIdle": {"lidClosed": "lock"}, "driftWorkspaces": {"monitors": [
                    {"desc": "Mock Monitor A", "names": ["web"], "persistent": True}, {"desc": "Mock Monitor B"}, {"desc": "Mock Monitor C"}],
                    "startMonitor": "Mock Monitor B", "startWorkspace": "web"},
                    "driftInput": {"kbLayout": "de,us(intl)", "kbModel": "pc105", "compose": "menu", "repeatDelayMs": 300, "repeatRate": 40,
                                   "mouseSpeed": -3, "touchpadSpeed": 5},
                    # A window rule of every kind (Window Rules).
                    "driftRules": {"rules": [
                        {"app": "org.gnome.Calculator", "title": "Sum (1)", "place": "float", "size": "medium", "center": True, "pin": True, "opaque": True},
                        {"app": "foot", "place": "tile", "workspace": "web", "monitor": "Mock Monitor B"},
                        {"app": "foot", "workspace": "4"}]}}))
                a = subprocess.run([sys.executable, str(REPO / "bin/drift"), "apply"], capture_output=True, text=True, timeout=60, env={**env, "DRIFT_HOME": str(home)})
                self.assertEqual(a.returncode, 0, a.stdout + a.stderr)
                settings = home / ".config/drift/hypr-settings.lua"
                r = subprocess.run([HYPRLAND, "--verify-config", "-c", str(hypr / "hyprland.lua")], capture_output=True, text=True, timeout=60, env=env)
                self.assertIn("config ok", r.stdout + r.stderr, (r.stdout + r.stderr)[-1500:])
                settings.write_text(settings.read_text().replace("\nreturn {", "\nhl.config({ general = { not_a_key = 1 } })\nreturn {"))
                r = subprocess.run([HYPRLAND, "--verify-config", "-c", str(hypr / "hyprland.lua")], capture_output=True, text=True, timeout=60, env=env)
                self.assertIn("not_a_key", r.stdout + r.stderr, "hypr-settings.lua is not loaded")

            finally:
                self.wait_gone(tmp)

if __name__ == "__main__":
    unittest.main()
