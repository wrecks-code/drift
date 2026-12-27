"""`drift try` without a window: what is set in its sandbox and what is not, what the sandbox shows of
the machine, the refusals, the relay to a desktop with an older xdg_wm_base and the stand-ins. The
whole of it runs in `drift test try`. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import contextlib
import io
import json
import os
import socket
import struct
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import trying, wayland  # noqa: E402

DESKTOP = {
    "HOME": "/home/ada", "USER": "ada", "SHELL": "/usr/bin/fish", "LANG": "de_DE.UTF-8", "LC_TIME": "en_GB.UTF-8", "TZ": "Europe/Berlin",
    "PATH": "/home/ada/bin:/usr/bin", "WAYLAND_DISPLAY": "wayland-0", "DISPLAY": ":0", "XAUTHORITY": "/run/user/1000/xauth",
    "XDG_RUNTIME_DIR": "/run/user/1000", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/run/user/1000/bus", "SSH_AUTH_SOCK": "/run/user/1000/ssh",
    "HYPRLAND_INSTANCE_SIGNATURE": "abc", "SWAYSOCK": "/run/user/1000/sway", "XDG_CURRENT_DESKTOP": "GNOME", "XDG_SESSION_ID": "2",
    "XDG_CONFIG_HOME": "/home/ada/.config", "DRIFT_HOME": "/home/ada/x", "GH_TOKEN": "secret", "QT_QPA_PLATFORMTHEME": "kde",
    "GTK_THEME": "Adwaita", "PULSE_SERVER": "unix:/run/user/1000/pulse", "NOTIFY_SOCKET": "/run/user/1000/systemd/notify", "INVOCATION_ID": "1",
}


class Environment(unittest.TestCase):
    def setUp(self):
        self.env = trying.environment(DESKTOP, Path("/home/ada"), Path("/run/user/1000"))

    def test_language_and_shell_come_along(self):
        for k in ("LANG", "LC_TIME", "TZ", "SHELL", "USER"):
            self.assertEqual(self.env[k], DESKTOP[k])

    def test_nothing_of_the_desktops_session_does(self):
        for k in ("WAYLAND_DISPLAY", "DISPLAY", "XAUTHORITY", "DBUS_SESSION_BUS_ADDRESS", "SSH_AUTH_SOCK", "HYPRLAND_INSTANCE_SIGNATURE",
                  "SWAYSOCK", "XDG_SESSION_ID", "DRIFT_HOME", "GH_TOKEN", "QT_QPA_PLATFORMTHEME", "GTK_THEME", "PULSE_SERVER", "NOTIFY_SOCKET",
                  "INVOCATION_ID"):
            self.assertNotIn(k, self.env)
        self.assertEqual(self.env["PATH"], "/usr/local/bin:/usr/bin:/bin")
        self.assertEqual(self.env["XDG_CURRENT_DESKTOP"], "Hyprland")

    def test_hyprland_leaves_the_service_manager_alone(self):
        self.assertEqual((self.env["HYPRLAND_NO_SD_NOTIFY"], self.env["HYPRLAND_NO_SD_VARS"]), ("1", "1"))

    def test_a_shell_from_the_home_is_not_there(self):
        env = trying.environment({"SHELL": "/home/ada/.nix-profile/bin/zsh"}, Path("/home/ada"), Path("/run/user/1000"))
        self.assertEqual((env["SHELL"], env["LANG"]), ("/bin/sh", "C.UTF-8"))


class Window(unittest.TestCase):
    def test_size(self):
        self.assertEqual(trying.window_size([(1920, 1080), (1280, 1024)]), (1440, 900))
        self.assertEqual(trying.window_size([(1366, 768)]), (1228, 652))
        self.assertEqual(trying.window_size([(800, 600)]), trying.SMALLEST)
        self.assertEqual(trying.window_size([]), trying.WINDOW)


class Sandbox(unittest.TestCase):
    """The command line, and where bubblewrap runs also what a program in there finds."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-trying-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name) / "home"
        (self.home / ".local/share/icons/hicolor").mkdir(parents=True)
        (self.home / ".local/share/icons/Mine").mkdir()
        (self.home / "letter.txt").write_text("private")
        self.runtime = Path(f"/run/user/{os.getuid()}")

    def argv(self, command, **more):
        return trying.sandbox(command, trying.environment(DESKTOP, self.home, self.runtime), self.home, self.runtime, **more)

    def test_the_root_is_read_only_and_only_the_graphics_card_is_let_in(self):
        argv = self.argv(["true"])
        self.assertIn("--ro-bind / /", " ".join(argv))
        for flag in ("--die-with-parent", "--unshare-pid", "--unshare-ipc", "--clearenv", "--new-session"):
            self.assertIn(flag, argv)
        bound = [argv[i + 1] for i, a in enumerate(argv) if a == "--dev-bind"]
        self.assertTrue(all(b == "/dev/dri" or b.startswith("/dev/nvidia") for b in bound), bound)
        self.assertNotIn("--bind", argv)

    def test_keep_binds_that_folder_and_no_other(self):
        argv = self.argv(["true"], keep="/tmp/kept")
        at = argv.index("--bind")
        self.assertEqual((argv[at + 1:at + 3], argv.count("--bind")), (["/tmp/kept", str(self.home)], 1))

    def test_a_program_in_there(self):
        why = trying.sandbox_refused() if Path("/usr/bin/bwrap").exists() else "no bubblewrap"
        if why:
            self.skipTest(why)
        code = """import json, os, sys
def write(p):
    try:
        open(p + "/drift-check", "w").close(); os.unlink(p + "/drift-check"); return True
    except OSError: return False
home, runtime, repo = sys.argv[1:]
print(json.dumps({"home": sorted(os.listdir(home)), "icons": os.listdir(home + "/.local/share/icons"), "runtime": os.listdir(runtime),
    "run": sorted(os.listdir("/run")), "input": os.path.exists("/dev/input"), "sound": os.path.exists("/dev/snd"),
    "writes": [p for p in (home, runtime, "/tmp") if write(p)], "refused": [p for p in ("/usr", "/etc", repo) if not write(p)],
    "pids": len([p for p in os.listdir("/proc") if p.isdigit()]), "git": os.path.isdir(repo + "/.git") and os.listdir(repo + "/.git") or [],
    "env": sorted(os.environ)}))"""
        argv = self.argv([sys.executable, "-c", code, self.home, self.runtime, REPO])
        r = subprocess.run(argv, capture_output=True, text=True, timeout=30, env={"PATH": trying.PATH})
        self.assertEqual(r.returncode, 0, r.stderr)
        found = json.loads(r.stdout)
        self.assertEqual((found["home"], found["icons"], found["runtime"]), ([".local"], ["Mine"], []))
        self.assertLessEqual(set(found["run"]), {"user", "systemd", "resolvconf", "NetworkManager"})
        self.assertEqual((found["input"], found["sound"], found["git"]), (False, False, []))
        self.assertEqual(found["writes"], [str(self.home), str(self.runtime), "/tmp"])
        self.assertEqual(found["refused"], ["/usr", "/etc", str(REPO)])
        self.assertLessEqual(found["pids"], 3)
        self.assertNotIn("WAYLAND_DISPLAY", found["env"])
        self.assertEqual((self.home / "letter.txt").read_text(), "private")


class Refusals(unittest.TestCase):
    """Each names what is wrong and what to do, and nothing starts."""

    def refused(self, env=DESKTOP, problems=(), sandbox=None, offered=wayland.NEEDED, probe=None):
        host = mock.Mock(globals={n: 7 for n in offered}, screens=[], keymap="")
        out = io.StringIO()
        with mock.patch.object(trying, "programs_missing", return_value=(list(problems), [])), \
                mock.patch.object(trying, "sandbox_refused", return_value=sandbox), \
                mock.patch.object(wayland, "probe", side_effect=probe, return_value=host), \
                mock.patch.object(trying, "run", return_value=0) as run, contextlib.redirect_stdout(out):
            code = trying.try_cmd(env=env)
        return code, run.called, out.getvalue()

    def check(self, *words, **how):
        code, ran, out = self.refused(**how)
        self.assertEqual((code, ran), (1, False), out)
        for w in (*words, "Nothing was started or changed"):
            self.assertIn(w, out)

    def test_it_runs_where_all_is_there(self):
        self.assertEqual(self.refused()[:2], (0, True))

    def test_no_wayland(self):
        self.check("no Wayland desktop", "X11", env={k: v for k, v in DESKTOP.items() if k != "WAYLAND_DISPLAY"})

    def test_a_program_missing(self):
        self.check("not installed: hyprland", "pacman", problems=[("not installed: hyprland", "sudo pacman -S hyprland")])

    def test_no_user_namespaces(self):
        self.check("can't make a sandbox", "Operation not permitted", "user namespaces", sandbox="setting up uid map: Operation not permitted")

    def test_a_desktop_without_what_hyprland_needs(self):
        self.check("zwp_linux_dmabuf_v1", offered=("wl_compositor", "xdg_wm_base"))

    def test_a_desktop_that_does_not_answer(self):
        self.check("does not answer", probe=ConnectionRefusedError("refused"))

    def test_every_need_is_an_entry_of_deps(self):
        known = {e["id"] for e in json.loads((REPO / "deps.json").read_text())["deps"]}
        self.assertLessEqual({*trying.NEEDS, *trying.BETTER}, known)

    def test_the_check_leaves_the_environment_as_it_was(self):
        before = dict(os.environ)
        trying.programs_missing()
        self.assertEqual(dict(os.environ), before)


class Relay(unittest.TestCase):
    """A desktop with xdg_wm_base 5 and a Hyprland that binds 6 without looking."""

    def setUp(self):
        self.host, theirs = socket.socketpair(socket.AF_UNIX, socket.SOCK_STREAM)
        self.window = wayland.Relay(theirs).start().client
        for s in (self.host, self.window):
            s.settimeout(5)
            self.addCleanup(s.close)

    def version(self, data):
        return wayland.announced(data[8:])[1:3]

    def test_versions(self):
        self.window.sendall(wayland.message(1, 1, 2))
        self.assertEqual(self.host.recv(4096), wayland.message(1, 1, 2))
        self.host.sendall(wayland.message(2, 0, 9, "xdg_wm_base", 5))
        self.assertEqual(self.version(self.window.recv(4096)), ("xdg_wm_base", 6))
        self.host.sendall(wayland.message(2, 0, 10, "wl_compositor", 4))
        self.assertEqual(self.version(self.window.recv(4096)), ("wl_compositor", 4))
        self.window.sendall(wayland.message(2, 0, 9, "xdg_wm_base", 6, 3))
        self.assertEqual(self.version(self.host.recv(4096)), ("xdg_wm_base", 5))

    def test_a_message_in_two_pieces(self):
        m = wayland.message(7, 3, "a title", 1)
        self.window.sendall(m[:6])
        time.sleep(0.05)
        self.window.sendall(m[6:])
        self.assertEqual(self.host.recv(4096), m)

    def test_descriptors_go_with_their_message(self):
        r, w = os.pipe()
        self.addCleanup(os.close, r)
        socket.send_fds(self.window, [wayland.message(5, 0, 1)], [w])
        os.close(w)
        data, fds, _, _ = socket.recv_fds(self.host, 4096, 4)
        self.assertEqual((data, len(fds)), (wayland.message(5, 0, 1), 1))
        os.write(fds[0], b"x")
        os.close(fds[0])
        self.assertEqual(os.read(r, 1), b"x")

    def test_one_side_closing_closes_the_other(self):
        self.host.close()
        self.assertEqual(self.window.recv(16), b"")


class Socket(unittest.TestCase):
    def test_path(self):
        self.assertEqual(wayland.socket_path(DESKTOP), Path("/run/user/1000/wayland-0"))
        self.assertEqual(wayland.socket_path({"WAYLAND_DISPLAY": "/tmp/w"}), Path("/tmp/w"))
        self.assertIsNone(wayland.socket_path({}))

    def test_message(self):
        self.assertEqual(wayland.message(3, 2, "abc", 9), struct.pack("=III4sI", 3, 20 << 16 | 2, 4, b"abc\0", 9))


class StandIns(unittest.TestCase):
    """systemctl and the others as `drift try` has them; `qs` and notify-send are small scripts here."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-standin-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for d in ("bin", "run", "home/.local/state/drift/try"):
            (self.root / d).mkdir(parents=True)
        for name in ("systemctl", "systemd-run", "loginctl", "drift-lock"):
            (self.root / "bin" / name).symlink_to(REPO / "session/try/stand-in")
        for name, body in (("qs", "exec sleep 60"), ("notify-send", f'echo "$@" >> {self.root}/said')):
            (self.root / "bin" / name).write_text(f"#!/bin/sh\n{body}\n")
            (self.root / "bin" / name).chmod(0o755)
        self.env = {"PATH": f"{self.root}/bin:/usr/bin:/bin", "HOME": f"{self.root}/home", "XDG_RUNTIME_DIR": f"{self.root}/run"}

    def call(self, *argv):
        r = subprocess.run([str(self.root / "bin" / argv[0]), *argv[1:]], capture_output=True, text=True, env=self.env, timeout=30)
        return r.returncode, r.stdout.strip()

    def said(self):
        return (self.root / "said").read_text() if (self.root / "said").exists() else ""

    def test_a_unit_starts_and_stops(self):
        self.addCleanup(self.call, "systemctl", "--user", "stop", "drift-bar")
        self.assertEqual(self.call("systemctl", "--user", "is-active", "drift-bar"), (3, "inactive"))
        self.assertEqual(self.call("systemctl", "--user", "start", "drift-bar.service")[0], 0)
        self.assertEqual(self.call("systemctl", "--user", "is-active", "drift-bar.service"), (0, "active"))
        first = (self.root / "run/units/drift-bar").read_text()
        self.call("systemctl", "--user", "restart", "drift-bar")
        self.assertNotEqual((self.root / "run/units/drift-bar").read_text(), first)
        self.call("systemctl", "--user", "stop", "drift-bar")
        self.assertEqual(self.call("systemctl", "--user", "is-active", "drift-bar"), (3, "inactive"))

    def test_what_looks_after_the_computer_does_not_start(self):
        for unit in ("drift-idle", "drift-polkit", "drift-night-light", "drift-sysupdates"):
            self.call("systemctl", "--user", "start", unit)
            self.assertEqual(self.call("systemctl", "--user", "is-active", unit)[0], 3, unit)

    def test_power_and_lock_only_say_so(self):
        for argv, word in ((("systemctl", "poweroff"), "Power off"), (("systemctl", "suspend"), "Suspend"), (("drift-lock",), "Lock"),
                           (("loginctl", "lock-session"), "Lock"), (("systemd-run", "--user", "drift", "update"), "Updates")):
            self.assertEqual(self.call(*argv)[0], 0)
            self.assertIn(word, self.said().splitlines()[-1])

    def test_an_app_in_a_scope_runs(self):
        self.assertEqual(self.call("systemd-run", "--user", "--scope", "--quiet", "--", "echo", "hi"), (0, "hi"))

    def test_every_unit_of_the_session_exists(self):
        import runpy
        units = runpy.run_path(str(REPO / "session/try/stand-in"))["STARTS"] if os.environ.get("XDG_RUNTIME_DIR") else ()
        self.assertEqual([u for u in units if not (REPO / "systemd" / f"{u}.service").is_file()], [])


if __name__ == "__main__":
    unittest.main()
