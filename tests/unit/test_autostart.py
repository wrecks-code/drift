"""drift-autostart and drift-displays, in a temp config with stand-ins for every system command.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"

# `disable` removes a linked unit file too, as the real one does.
SYSTEMCTL = """#!/bin/sh
shift
echo "$*" >>"$XDG_CONFIG_HOME/systemctl.log"
case "$1" in
list-unit-files) cat "$XDG_CONFIG_HOME/units.json" ;;
disable) rm -f "$XDG_CONFIG_HOME/systemd/user/$2" ;;
esac
"""


class Sandbox(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-autostart-")
        self.addCleanup(tmp.cleanup)
        self.config = Path(tmp.name)
        self.stubs = self.config / "stubs"
        self.stubs.mkdir()
        self.stub("systemctl", SYSTEMCTL)
        self.env = {**os.environ, "XDG_CONFIG_HOME": str(self.config), "PATH": f"{self.stubs}:{os.environ['PATH']}",
                    "XDG_CONFIG_DIRS": str(self.config / "system"), "XDG_CURRENT_DESKTOP": "Hyprland"}

    def stub(self, name, text="#!/bin/sh\nexit 0\n"):
        path = self.stubs / name
        path.write_text(text)
        path.chmod(0o755)

    def write(self, name, text):
        path = self.config / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def tool(self, *args, name="drift-autostart", code=0):
        tool = BIN / name if (BIN / name).exists() else BIN.parent / "parts/autostart" / name
        r = subprocess.run([str(tool), *args], env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, code, r.stdout + r.stderr)
        return r.stdout


LIST = "# mine\non | Chat | network, tray | letschat --start-in-tray\n\n# why\noff|Lights|delay 5|openrgb | tee x\n"


# A file written by hand over the years: every shape of line the page has to leave alone.
BY_HAND = (
    "# Apps at login\n"
    "#   on | name | waits | command\n"
    "\n"
    "on  | Browser   | notifications, network, screen web-browser on Maker A Panel | gtk-launch web-browser\n"
    "off | Old chat  | notifications, network, tray, delay 2.5 | oldchat --start-in-tray\n"
    "# the notes need the browser first | not an entry\n"
    "on|Notes|window web-browser, monitor Panel B, delay 5, place notes on side|web-browser --app=https://notes.example --class=notes\n"
    "\n\n"
    "on | Volume fix |  | L=/tmp/fix.log; for i in 1 2 3; do set-volume --node \"$i\" 0.8 2>>\"$L\" || echo \"bad $i\" | tee -a \"$L\"; done; [ -s \"$L\" ] && notify 'Volume | fix' \"$(tail -n1 \"$L\")\" # why\n"
    "\ton | Lamps | tray | env LANG=C lamps  --profile 'day  time' | cat\n"
    "off | Backup | network | sh -c 'sleep 60; backup --quiet'"
)


class Entries(Sandbox):
    def test_a_file_written_by_hand_survives_every_action(self):
        f = self.write("drift/autostart", BY_HAND)
        self.write("units.json", "[]")
        lines = BY_HAND.split("\n")
        got = json.loads(self.tool("list"))
        self.assertEqual(f.read_text(), BY_HAND)
        self.assertEqual(got["errors"], [])
        self.assertEqual([(e["name"], e["on"]) for e in got["entries"]],
                         [("Browser", True), ("Old chat", False), ("Notes", True), ("Volume fix", True), ("Lamps", True), ("Backup", False)])
        for e in got["entries"]:
            at = next(i for i, l in enumerate(lines) if l.count("|") >= 3 and l.split("|")[1].strip() == e["name"])
            place = e["place"]
            where = [] if not place else [f"screen {place['class']} on {place['screen']}" if "screen" in place else f"place {place['class']} on {place['workspace']}"]
            for args in (["set", e["name"], "off" if e["on"] else "on"], ["edit", e["name"], "--waits", ", ".join(e["waits"] + where)],
                         ["edit", e["name"], "--command", e["command"]]):
                f.write_text(BY_HAND)
                self.tool(*args)
                now = f.read_text().rstrip("\n").split("\n")
                self.assertEqual(now[:at] + now[at + 1:], lines[:at] + lines[at + 1:], args)
                again = next(x for x in json.loads(self.tool("list"))["entries"] if x["name"] == e["name"])
                self.assertEqual({**again, "on": e["on"]}, e, args)
            f.write_text(BY_HAND)
            self.tool("remove", e["name"])
            self.assertEqual(f.read_text().rstrip("\n").split("\n"), lines[:at] + lines[at + 1:])
        f.write_text(BY_HAND)
        self.tool("add", "Files", "gtk-launch files", "--waits", "notifications")
        self.assertEqual(f.read_text(), BY_HAND + "\non | Files | notifications | gtk-launch files\n")

    def test_switch_add_remove_keep_the_rest(self):
        f = self.write("drift/autostart", LIST)
        self.tool("set", "Chat", "off")
        self.tool("set", "Lights", "on")
        self.assertEqual(f.read_text(), "# mine\noff | Chat | network, tray | letschat --start-in-tray\n\n# why\non|Lights|delay 5|openrgb | tee x\n")
        self.tool("add", "Chat", "gtk-launch chat", "--waits", "network")
        self.assertIn("on | Chat 2 | network | gtk-launch chat\n", f.read_text())
        self.tool("remove", "Chat")
        self.assertNotIn("letschat", f.read_text())
        self.assertIn("# why\n", f.read_text())
        self.tool("remove", "Nobody", code=1)

    def test_add_creates_the_file_and_rejects_nonsense(self):
        self.tool("add", "A|B", "true")
        self.assertIn("on | A B |  | true\n", (self.config / "drift/autostart").read_text())
        self.tool("add", "x", "true", "--waits", "moonrise", code=1)
        self.tool("add", "x", "a\nb", code=1)

    def test_waits_become_shell_in_order(self):
        self.write("drift/autostart", "on | G | window brave-browser, monitor ZEN PZ270Q, delay 5 | brave --app=x\noff | no | | false\n")
        out = self.tool("run", "--print").splitlines()
        self.assertEqual(len(out), 1)
        line = out[0]
        self.assertTrue(line.startswith("G: for _ in $(seq 600); do hyprctl clients | grep -qE -- 'class: brave-browser$'"), line)
        self.assertLess(line.index("grep -qF -- 'ZEN PZ270Q'"), line.index("sleep 5; brave --app=x"))

    def test_notifications_and_network_wait_with_a_time_limit(self):
        self.write("drift/autostart", "on | B | notifications, network | brave\n")
        line = self.tool("run", "--print").strip()
        self.assertTrue(line.startswith("B: gdbus wait --session --timeout 30 org.freedesktop.Notifications"), line)
        self.assertIn("nm-online -q -t 60", line)
        self.assertIn("for _ in $(seq 60); do ping -c1 -W1 1.1.1.1", line)
        self.assertNotIn("until", line)
        self.assertTrue(line.endswith("; brave"), line)

    def test_network_without_networkmanager_pings_and_gives_up(self):
        bin_ = self.config / "bin"
        bin_.mkdir()
        for name in ("bash", "seq", "sleep"):
            (bin_ / name).symlink_to(shutil.which(name))
        self.stub("ping", "#!/bin/sh\necho >>\"$XDG_CONFIG_HOME/pinged\"\nexit 1\n")
        (bin_ / "ping").symlink_to(self.stubs / "ping")
        self.write("drift/autostart", "on | C | network | true\n")
        script = self.tool("run", "--print").strip().split(": ", 1)[1].replace("seq 60", "seq 3").replace("sleep 1", "sleep 0")
        r = subprocess.run(["bash", "-c", script], env={**self.env, "PATH": str(bin_)}, timeout=20)
        self.assertEqual(r.returncode, 0)
        self.assertEqual(len((self.config / "pinged").read_text().splitlines()), 3)

    def test_place_is_kept_apart_from_the_waits(self):
        f = self.write("drift/autostart", "on | B | notifications, place brave-browser on web | brave\non | T | place a on 1, place b on 2 | t\n")
        self.assertEqual(self.tool("run", "--print").strip(), "B: gdbus wait --session --timeout 30 org.freedesktop.Notifications >/dev/null 2>&1; brave")
        self.write("units.json", "[]")
        got = json.loads(self.tool("list"))
        self.assertEqual(got["entries"][0]["waits"], ["notifications"])
        self.assertEqual(got["entries"][0]["place"], {"class": "brave-browser", "workspace": "web"})
        self.assertEqual(got["errors"], ["line 2: a second place or screen"])
        self.tool("place", "B", "com.brave.Browser", "my web")
        self.assertTrue(f.read_text().startswith("on | B | notifications, place com.brave.Browser on my web | brave\n"), f.read_text())
        self.tool("place", "B", "off")
        self.assertTrue(f.read_text().startswith("on | B | notifications | brave\n"), f.read_text())
        self.tool("place", "B", "x", "a, b", code=2)
        self.tool("add", "C", "chat", "--waits", "tray, place chat on 21")
        self.assertIn("on | C | tray, place chat on 21 | chat\n", f.read_text())
        self.tool("add", "D", "d", "--waits", "place two words on 21", code=1)

    def test_screen_waits_for_its_monitor_first(self):
        # The page offers a screen; the entry waits for that monitor before its own waits.
        f = self.write("drift/autostart", "on | B | network, screen brave-browser on MEGA-VIEW MV27Q28G | brave\n"
                                          "on | T | screen a on X, place b on 2 | t\n")
        line = self.tool("run", "--print").strip()
        self.assertTrue(line.startswith("B: for _ in $(seq 60); do hyprctl monitors | grep -qF -- 'MEGA-VIEW MV27Q28G' && break; sleep 1; done; "
                                        "if command -v nm-online"), line)
        self.assertTrue(line.endswith("; brave"), line)
        self.write("units.json", "[]")
        got = json.loads(self.tool("list"))
        self.assertEqual(got["entries"][0]["place"], {"class": "brave-browser", "screen": "MEGA-VIEW MV27Q28G"})
        self.assertEqual(got["errors"], ["line 2: a second place or screen"])
        self.tool("add", "C", "gtk-launch chat", "--waits", "tray, screen chat on Larkin L27q")
        self.assertIn("on | C | tray, screen chat on Larkin L27q | gtk-launch chat\n", f.read_text())

    def test_edit_changes_only_what_is_given(self):
        f = self.write("drift/autostart", "# mine\noff|Lights|delay 5, place l on web|openrgb | tee x\non | Chat | tray | letschat\n")
        self.tool("edit", "Lights", "--waits", "network, screen l on ACME")
        self.assertEqual(f.read_text(), "# mine\noff |Lights| network, screen l on ACME |openrgb | tee x\non | Chat | tray | letschat\n")
        self.tool("edit", "Lights", "--command", "openrgb -p day", "--name", "RGB")
        self.assertEqual(f.read_text().splitlines()[1], "off | RGB | network, screen l on ACME | openrgb -p day")
        self.tool("edit", "RGB", "--waits", "")
        self.assertEqual(f.read_text().splitlines()[1], "off | RGB | | openrgb -p day")
        self.tool("edit", "RGB", "--name", "Chat", code=1)
        self.tool("edit", "RGB", "--waits", "moonrise", code=1)
        self.tool("edit", "RGB", "--command", " ", code=1)
        self.tool("edit", "Nobody", "--waits", "", code=1)
        self.tool("edit", "RGB", "--colour", "red", code=2)
        self.tool("edit", "RGB", code=2)
        self.assertEqual(f.read_text().splitlines()[1], "off | RGB | | openrgb -p day")

    def test_run_starts_what_is_on_after_its_waits(self):
        for name in ("nm-online", "gdbus", "dbus-send"):
            self.stub(name)
        mark = self.config / "ran"
        self.write("drift/autostart", f"on | A | notifications, network, tray | echo a >>{mark}\noff | B | | echo b >>{mark}\nbroken line\n")
        self.tool("run")
        for _ in range(100):
            if mark.exists() and mark.read_text():
                break
            time.sleep(0.05)
        self.assertEqual(mark.read_text(), "a\n")

    def test_listing(self):
        self.write("drift/autostart", "on | A | | true\non | A | | true\nwhat\n")
        self.write("hypr/custom.lua", '  -- autostart: Bridge | tray icons\n-- hl.exec_cmd("drift-autostart run")\n')
        self.write("units.json", "[]")
        got = json.loads(self.tool("list"))
        self.assertEqual([e["name"] for e in got["entries"]], ["A"])
        self.assertEqual(len(got["errors"]), 2)
        self.assertEqual(got["fixed"], [{"name": "Bridge", "what": "tray icons"}])
        self.assertFalse(got["wired"])
        self.write("hypr/drift.lua", "")
        self.write("hypr/hyprland.lua", 'require("drift")\n')
        self.assertTrue(json.loads(self.tool("list"))["wired"])


def entry(exec_line, *more, name=None):
    lines = ["[Desktop Entry]", "Type=Application", f"Name={name or exec_line.split()[0]}", "Name[de]=Anders", f"Exec={exec_line}", *more]
    return "\n".join(lines) + "\n[Desktop Action x]\nExec=never\n"


class InstalledApps(Sandbox):
    """Installed apps' autostart entries: the rule that sorts them, the switches, the start."""

    def setUp(self):
        super().setUp()
        for name in ("prog-a", "prog-e", "prog-m", "blueman-applet", "solaar", "dbus-send"):
            self.stub(name)
        system = {
            "a.desktop": entry("prog-a %U --x=%%y", "Comment=Plain", "Icon=a-icon"),
            "b.desktop": entry("prog-a"),
            "c.desktop": entry("prog-a", "OnlyShowIn=GNOME;Unity;"),
            "d.desktop": entry("prog-a", "NotShowIn=KDE;Hyprland;"),
            "e.desktop": entry("prog-e", "OnlyShowIn=KDE;Hyprland;"),
            "f.desktop": entry("prog-a", "X-GNOME-Autostart-Phase=Initialization"),
            "g.desktop": entry("prog-a", "X-systemd-skip=true"),
            "h.desktop": entry("prog-a", "TryExec=not-installed-anywhere"),
            "i.desktop": entry("not-installed-anywhere"),
            "j.desktop": entry("/usr/bin/true"),
            "k.desktop": entry("blueman-applet"),
            "l.desktop": entry("env A=1 solaar --window=hide"),
            "m.desktop": entry("prog-a", name="System m"),
            "n.desktop": entry("prog-a", "X-GNOME-Autostart-enabled=false"),
            "o.desktop": entry("prog-a", "Hidden=true"),
            "p.desktop": entry("prog-a", "X-GNOME-HiddenUnderSystemd=true"),
            "q.desktop": "[Desktop Entry]\nType=Link\nName=q\nURL=x\n",
        }
        for name, text in system.items():
            self.write(f"system/autostart/{name}", text)
        self.write("autostart/b.desktop", entry("prog-a", "Hidden=true"))
        self.write("autostart/m.desktop", entry("prog-m", name="Mine m"))
        self.write("systemd/user/solaar.service", "[Service]\nExecStart=-/usr/bin/solaar --window=hide\n[Install]\nWantedBy=default.target\n")
        self.write("units.json", json.dumps([{"unit_file": "solaar.service", "state": "enabled"}]))

    def installed(self):
        return {e["id"]: e for e in json.loads(self.tool("list"))["installed"]}

    def test_the_rule_sorts_them(self):
        got = self.installed()
        self.assertEqual(sorted(got), ["a.desktop", "e.desktop", "k.desktop", "l.desktop", "m.desktop"])
        self.assertEqual(got["a.desktop"], {"id": "a.desktop", "name": "prog-a", "icon": "a-icon", "what": "Plain",
                                            "on": True, "default": True, "why": "", "mine": False})
        self.assertEqual((got["m.desktop"]["name"], got["m.desktop"]["mine"]), ("Mine m", True))
        self.assertEqual((got["k.desktop"]["on"], got["k.desktop"]["why"]), (False, "Drift pairs Bluetooth devices itself"))
        self.assertEqual((got["l.desktop"]["on"], got["l.desktop"]["why"]), (False, "Already started by solaar.service"))

    def test_another_desktop_name(self):
        self.env["XDG_CURRENT_DESKTOP"] = "GNOME"
        self.assertIn("c.desktop", self.installed())
        self.assertNotIn("e.desktop", self.installed())

    def test_switches_come_from_drifts_settings(self):
        self.write("drift/settings.json", json.dumps({"driftAutostart": {"installedOff": ["a.desktop"], "installedOn": ["k.desktop"]}}))
        got = self.installed()
        self.assertFalse(got["a.desktop"]["on"])
        self.assertTrue(got["k.desktop"]["on"])
        self.assertFalse(got["k.desktop"]["default"])
        started = [l.split(":")[0] for l in self.tool("run", "--print").splitlines()]
        self.assertEqual(sorted(started), ["e.desktop", "k.desktop", "m.desktop"])
        self.assertEqual(sorted(p.name for p in (self.config / "autostart").iterdir()), ["b.desktop", "m.desktop"])

    def test_run_starts_the_command_with_field_codes_gone(self):
        mark = self.config / "ran"
        self.write("system/autostart/a.desktop", entry(f"sh -c \"echo %%done-%c >>{mark}\" %F", name="A"))
        line = next(l for l in self.tool("run", "--print").splitlines() if l.startswith("a.desktop:"))
        self.assertTrue(line.endswith(f"exec sh -c 'echo %done-A >>{mark}'"), line)
        self.tool("run")
        for _ in range(100):
            if mark.exists() and mark.read_text():
                break
            time.sleep(0.05)
        self.assertEqual(mark.read_text(), "%done-A\n")


class Units(Sandbox):
    def setUp(self):
        super().setUp()
        unit = "[Unit]\nDescription=Dock\n[Install]\nWantedBy=graphical-session.target\n"
        self.source = self.write("repo/drift-dock.service", unit)
        (self.config / "systemd/user").mkdir(parents=True)
        self.link = self.config / "systemd/user/drift-dock.service"
        self.link.symlink_to(self.source)
        self.write("systemd/user/drift-bar.service", "[Install]\nWantedBy=drift-session.target\n")
        self.write("systemd/user/drift-settings.service", "[Service]\n")
        self.write("units.json", json.dumps([{"unit_file": u, "state": s} for u, s in (
            ("drift-dock.service", "enabled"), ("drift-bar.service", "disabled"),
            ("drift-settings.service", "static"), ("pipewire.service", "enabled"))]))

    def test_only_own_units_that_can_be_enabled(self):
        got = json.loads(self.tool("list"))
        self.assertEqual([(u["unit"], u["on"], u["note"]) for u in got["units"]],
                         [("drift-bar.service", False, "Only in a Hyprland session"), ("drift-dock.service", True, "")])
        self.tool("unit", "pipewire.service", "off", code=1)
        self.assertNotIn("disable", (self.config / "systemctl.log").read_text())

    def test_switching_off_keeps_the_linked_unit_file(self):
        self.tool("unit", "drift-dock.service", "off")
        self.assertTrue(self.link.is_symlink())
        self.assertEqual(os.readlink(self.link), str(self.source))
        log = (self.config / "systemctl.log").read_text()
        self.assertIn("disable drift-dock.service", log)
        self.assertIn("daemon-reload", log)
        self.assertNotIn("stop", log)


class Displays(Sandbox):
    def setUp(self):
        super().setUp()
        self.stub("tool", '#!/bin/sh\necho "$*" >"$XDG_CONFIG_HOME/args"\n')
        self.env["NWG_DISPLAYS"] = "tool"

    def test_prepares_what_the_revert_needs(self):
        self.write("nwg-displays/config", '{"use-desc": false, "confirm-timeout": 10}')
        self.tool(name="drift-displays")
        self.assertEqual(json.loads((self.config / "nwg-displays/config").read_text()), {"use-desc": True, "confirm-timeout": 10})
        self.assertTrue((self.config / "hypr/monitors.lua").read_text().startswith("--"))
        self.assertEqual((self.config / "args").read_text().split(), ["-m", str(self.config / "hypr/monitors.conf")])

    def test_saved_rules_are_left_alone(self):
        lua = self.write("hypr/monitors.lua", "hl.monitor({})\n")
        self.tool(name="drift-displays")
        self.assertEqual(lua.read_text(), "hl.monitor({})\n")


if __name__ == "__main__":
    unittest.main()
