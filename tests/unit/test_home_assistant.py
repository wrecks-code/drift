"""drift-home-assistant (parts/homeAssistant): the real program against a stand-in Home Assistant and
notification server on a private bus, its keyring a file (libsecret's own test backend). Nothing
reaches the session's bus, keyring or browser.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
from importlib.machinery import SourceFileLoader
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest

try:
    import gi
    gi.require_version("Soup", "3.0")
    gi.require_version("Secret", "1")
    from gi.repository import Gio, GLib, Soup
except (ImportError, ValueError):
    raise unittest.SkipTest("PyGObject, libsoup or libsecret missing (drift deps)") from None

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import testing  # noqa: E402

TOOL = ROOT / "parts/homeAssistant/drift-home-assistant"
XML = """<node><interface name="org.freedesktop.Notifications">
<method name="Notify"><arg type="s" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/>
<arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="a{sv}" direction="in"/><arg type="i" direction="in"/><arg type="u" direction="out"/></method>
<method name="CloseNotification"><arg type="u" direction="in"/></method>
<signal name="ActionInvoked"><arg type="u"/><arg type="s"/></signal>
<signal name="NotificationReplied"><arg type="u"/><arg type="s"/></signal>
<signal name="NotificationClosed"><arg type="u"/><arg type="u"/></signal>
</interface></node>"""
PLAYER = """<node><interface name="org.mpris.MediaPlayer2.Player"><method name="Play"/><method name="Pause"/>
<property name="PlaybackStatus" type="s" access="read"/></interface></node>"""
NOTIFY = ("/org/freedesktop/Notifications", "org.freedesktop.Notifications")
TOKEN = "a-test-token"


def load_tool():
    loader = SourceFileLoader("home_assistant", str(TOOL))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("home_assistant", loader))
    loader.exec_module(mod)
    return mod


class World(threading.Thread):
    """The stand-in Home Assistant and the notification server, both in one thread's main loop."""

    def __init__(self, bus_address):
        super().__init__(daemon=True)
        self.bus_address = bus_address
        self.ready = threading.Event()
        self.registered, self.events, self.confirmed = [], [], []
        self.channel = None  # (connection, number) while the program listens
        self.logins = 0
        self.token = TOKEN
        self.known = True  # the device is there
        self.late = False  # confirmations come too late
        self.broken = False  # events are not taken
        self.shown, self.next = {}, 1

    def run(self):
        self.context = GLib.MainContext.new()
        self.context.push_thread_default()
        self.loop = GLib.MainLoop.new(self.context, False)
        self.server = Soup.Server()
        self.server.add_handler("/api/mobile_app/registrations", self.registration)
        self.server.add_handler("/api/webhook/", self.webhook)
        self.server.add_websocket_handler("/api/websocket", None, None, self.websocket)
        self.server.listen_local(0, Soup.ServerListenOptions.IPV4_ONLY)
        self.url = f"http://127.0.0.1:{self.server.get_uris()[0].get_port()}"
        self.bus = Gio.DBusConnection.new_for_address_sync(
            self.bus_address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        register = getattr(self.bus, "register_object_with_closures2", None) or self.bus.register_object
        register(NOTIFY[0], Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], self.called, None, None)
        self.bus.call_sync("org.freedesktop.DBus", "/", "org.freedesktop.DBus", "RequestName", GLib.Variant("(su)", (NOTIFY[1], 0)), None, 0, 5000, None)
        self.ready.set()
        self.loop.run()

    def do(self, call):
        """Runs `call` in the loop's thread and waits for it."""
        done = threading.Event()
        self.context.invoke_full(GLib.PRIORITY_DEFAULT, lambda: (call(), done.set()) and False)
        assert done.wait(5)

    def registration(self, _server, msg, _path, _query):
        if msg.get_request_headers().get_one("Authorization") != f"Bearer {self.token}":
            msg.set_status(401, None)
            return
        self.registered.append(json.loads(msg.get_request_body().flatten().get_data()))
        msg.set_status(201, None)
        msg.set_response("application/json", Soup.MemoryUse.COPY, json.dumps({"webhook_id": "hook", "secret": None}).encode())

    def webhook(self, _server, msg, path, _query):
        self.events.append((path, json.loads(msg.get_request_body().flatten().get_data())))
        msg.set_status(502 if self.broken else 200, None)

    def websocket(self, _server, _msg, _path, conn):
        conn.connect("message", self.heard)
        conn.connect("closed", self.left)
        self.connection = conn
        conn.send_text('{"type": "auth_required"}')

    def left(self, conn):
        if self.channel and self.channel[0] is conn:
            self.channel = None

    def heard(self, conn, _kind, data):
        said = json.loads(data.get_data())
        if said["type"] == "auth":
            self.logins += 1
            conn.send_text(json.dumps({"type": "auth_ok" if said["access_token"] == self.token else "auth_invalid"}))
            return
        ok = True
        if said["type"] == "mobile_app/push_notification_channel":
            ok = self.known and said["webhook_id"] == "hook" and said["support_confirm"]
            if ok:
                self.channel = (conn, said["id"])
        elif said["type"] == "mobile_app/push_notification_confirm":
            ok = not self.late
            self.confirmed.append(said["confirm_id"])
            if self.late:
                self.late, self.channel = False, None
        conn.send_text(json.dumps({"id": said["id"], "type": "result", "success": bool(ok)}))

    def push(self, message, title=None, **data):
        event = {"message": message, "hass_confirm_id": f"c{len(self.confirmed)}", **({"title": title} if title else {}), **({"data": data} if data else {})}
        self.do(lambda: self.channel[0].send_text(json.dumps({"id": self.channel[1], "type": "event", "event": event})))

    def called(self, _conn, _sender, _path, _iface, method, args, inv):
        if method == "Notify":
            app, old, _icon, summary, body, actions, hints, _expire = args.unpack()
            ident = old if old in self.shown else self.next
            self.next = max(self.next, ident + 1)
            self.shown[ident] = {"app": app, "summary": summary, "body": body, "actions": dict(zip(actions[::2], actions[1::2])), "urgency": hints.get("urgency")}
            inv.return_value(GLib.Variant("(u)", (ident,)))
        else:
            self.gone(args.unpack()[0])
            inv.return_value(None)

    def emit(self, signal, kind, *args):
        self.bus.emit_signal(None, *NOTIFY, signal, GLib.Variant(kind, args))

    def gone(self, ident):
        self.shown.pop(ident, None)
        self.emit("NotificationClosed", "(uu)", ident, 3)

    def press(self, ident, key):
        self.do(lambda: self.emit("ActionInvoked", "(us)", ident, key))


class Player:
    """A stand-in media player on a connection of its own, in the World's loop."""

    def __init__(self, world, name, status):
        self.name, self.status, self.asked = name, status, []
        world.do(lambda: self.appear(world.bus_address))

    def appear(self, address):
        self.bus = Gio.DBusConnection.new_for_address_sync(
            address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        register = getattr(self.bus, "register_object_with_closures2", None) or self.bus.register_object
        register("/org/mpris/MediaPlayer2", Gio.DBusNodeInfo.new_for_xml(PLAYER).interfaces[0], self.called, lambda *_a: GLib.Variant("s", self.status), None)
        self.bus.call_sync("org.freedesktop.DBus", "/", "org.freedesktop.DBus", "RequestName", GLib.Variant("(su)", (f"org.mpris.MediaPlayer2.{self.name}", 0)), None, 0, 5000, None)

    def called(self, _conn, _sender, _path, _iface, method, _args, inv):
        self.asked.append(method)
        self.turn("Playing" if method == "Play" else "Paused")
        inv.return_value(None)

    def turn(self, status):
        self.status = status
        self.bus.emit_signal(None, "/org/mpris/MediaPlayer2", "org.freedesktop.DBus.Properties", "PropertiesChanged",
                             GLib.Variant("(sa{sv}as)", ("org.mpris.MediaPlayer2.Player", {"PlaybackStatus": GLib.Variant("s", status)}, [])))


def wait_for(check, seconds=15):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        value = check()
        if value:
            return value
        time.sleep(0.02)
    return check()


@unittest.skipUnless(shutil.which("dbus-daemon"), "dbus-daemon missing")
class Desktop(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-home-assistant-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        (self.home / "stubs").mkdir()
        (self.home / "stubs/systemd-run").write_text('#!/bin/sh\nprintf "%s\\n" "$*" >>"$HOME/opened"\n')
        (self.home / "stubs/systemd-run").chmod(0o755)
        # No service directories: nothing (a portal, gvfs) is started on it.
        (self.home / "bus.conf").write_text(testing.PRIVATE_BUS)
        bus = subprocess.Popen(["dbus-daemon", f"--config-file={self.home}/bus.conf", "--nofork", "--print-address=1", f"--address=unix:path={self.home}/bus"], stdout=subprocess.PIPE, text=True)
        self.addCleanup(lambda: (bus.terminate(), bus.wait(), bus.stdout.close()))
        address = bus.stdout.readline().strip()
        self.world = World(address)
        self.world.start()
        self.assertTrue(self.world.ready.wait(10))
        self.addCleanup(lambda: (self.world.loop.quit(), self.world.join(5)))
        self.env = {**os.environ, "HOME": str(self.home), "DRIFT_HOME": str(self.home), "XDG_RUNTIME_DIR": str(self.home), "DBUS_SESSION_BUS_ADDRESS": address,
                    "PATH": f"{self.home}/stubs:{os.environ['PATH']}", "GIO_USE_NETWORK_MONITOR": "base", "GIO_USE_VFS": "local",
                    "SECRET_BACKEND": "file", "SECRET_FILE_TEST_PATH": str(self.home / "keyring"), "SECRET_FILE_TEST_PASSWORD": "test"}
        for name in ("XDG_STATE_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME"):
            self.env.pop(name, None)
        self.log = open(self.home / "log", "w+")
        self.addCleanup(self.log.close)
        self.service = None
        self.addCleanup(self.end)

    def tool(self, *args, typed=""):
        p = subprocess.run([sys.executable, str(TOOL), *args], input=typed, env=self.env, text=True, capture_output=True, timeout=30)
        self.assertNotIn(TOKEN, p.stdout + p.stderr)
        return json.loads(p.stdout) if p.stdout else None

    def connect(self, **more):
        return self.tool("connect", typed=json.dumps({"url": self.world.url, "token": TOKEN, **more}) + "\n")

    def start(self):
        self.service = subprocess.Popen([sys.executable, str(TOOL)], env=self.env, stderr=self.log)
        self.assertTrue(wait_for(lambda: self.world.channel and self.state().get("connected")), self.said())

    def end(self):
        if self.service:
            self.service.terminate()
            self.service.wait(10)
            self.service = None

    def state(self):
        try:
            return json.loads((self.home / "drift/home-assistant/status.json").read_text())
        except (OSError, ValueError):
            return {}

    def said(self):
        return (self.home / "log").read_text()

    def shows(self, **want):
        """The one open notification once it has these values, and its number."""
        def look():
            found = [(i, n) for i, n in self.world.shown.items() if all(n[k] == v for k, v in want.items())]
            return found[0] if len(found) == len(self.world.shown) == 1 else None
        found = wait_for(look)
        self.assertTrue(found, f"{want} not in {self.world.shown}; {self.said()}")
        return found


class Program(Desktop):
    def test_signing_in(self):
        self.assertEqual(self.tool("status"), {"name": "", "service": ""})
        self.assertIn("accept", self.connect(token="wrong")["failed"])
        self.assertIn("address", self.connect(url="")["failed"].lower())
        self.assertIn("token", self.connect(token=" ")["failed"])
        self.assertIn("No answer", self.connect(url="http://127.0.0.1:1")["failed"])
        self.assertEqual(self.tool("status")["name"], "")
        name = self.connect()["connected"]
        self.assertEqual(self.tool("status")["name"], name)
        self.connect()
        first, again = self.world.registered
        self.assertEqual(first["app_data"], {"push_websocket_channel": True})
        self.assertEqual(first["device_id"], again["device_id"])
        self.assertTrue(first["os_version"])
        self.assertNotIn(Path("/etc/machine-id").read_text().strip(), json.dumps(first))
        for f in self.home.rglob("*"):
            if f.is_file() and f.name != "keyring":
                self.assertNotIn(TOKEN.encode(), f.read_bytes(), f)
        self.tool("disconnect")
        self.assertEqual(self.tool("status")["name"], "")

    def test_messages(self):
        w = self.world
        self.connect()
        self.start()
        w.push("5 < 6 & more", "Washing machine", tag="wash", clickAction="/lovelace/wash", actions=[
            {"action": "WASH_OFF", "title": "Off"}, {"action": "URI", "title": "Manual", "uri": "https://example.com/$a"}, {"action": "REPLY", "title": "Answer"}])
        i, n = self.shows(summary="Washing machine")
        self.assertEqual((n["app"], n["body"], n["urgency"]), ("Home Assistant", "5 &lt; 6 &amp; more", 1))
        self.assertEqual(n["actions"], {"default": "Open", "0": "Off", "1": "Manual", "inline-reply": "Answer"})
        self.assertTrue(wait_for(lambda: w.confirmed == ["c0"]))
        w.press(i, "0")
        w.press(i, "default")
        w.press(i, "1")
        w.do(lambda: w.emit("NotificationReplied", "(us)", i, "soon"))
        self.assertTrue(wait_for(lambda: len(w.events) == 2))
        self.assertEqual([e[0] for e in w.events], ["/api/webhook/hook"] * 2)
        self.assertEqual([e[1] for e in w.events], [{"type": "fire_event", "data": {"event_type": "mobile_app_notification_action", "event_data": d}}
                                                    for d in ({"action": "WASH_OFF", "tag": "wash"}, {"action": "REPLY", "tag": "wash", "reply_text": "soon"})])
        opened = self.home / "opened"
        self.assertTrue(wait_for(lambda: opened.exists() and len(opened.read_text().splitlines()) == 2))
        self.assertEqual({o.split()[-1] for o in opened.read_text().splitlines()}, {f"{w.url}/lovelace/wash", "https://example.com/%24a"})

        w.push("Done", "Washing machine", tag="wash")
        self.assertEqual(self.shows(body="Done")[0], i)
        # The buttons and tags of what is open outlive a restart of the program.
        self.end()
        self.assertTrue(wait_for(lambda: not w.channel))
        self.start()
        w.push("command_screen_on")
        w.push("clear_notification", tag="another")
        w.push("Emptied", "Washing machine", tag="wash", channel="alarm_stream")
        self.assertEqual(self.shows(body="Emptied", urgency=2)[0], i)
        w.push("clear_notification", tag="wash")
        self.assertTrue(wait_for(lambda: not w.shown), w.shown)
        w.push("Short", timeout=1)
        self.shows(summary="Short", body="")
        self.assertTrue(wait_for(lambda: not w.shown), w.shown)
        self.assertEqual(self.said(), "")

    def test_the_call(self):
        w = self.world
        stub = self.home / "stubs/qs"
        stub.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >>"$HOME/muted"\n')
        stub.chmod(0o755)
        call, store = self.home / "drift/voicecall/status.json", self.home / ".config/drift/settings.json"
        call.parent.mkdir(parents=True)
        store.parent.mkdir(parents=True)

        def write(path, value):
            path.with_suffix(".new").write_text(json.dumps(value))
            path.with_suffix(".new").replace(path)

        def told():
            return [[s["state"] for s in e["data"]] for _p, e in w.events if e["type"] == "update_sensor_states"]
        write(call, {"connected": True, "call": True, "muted": False})
        self.connect()
        self.start()
        w.push("command_mute_call")
        time.sleep(0.5)
        self.assertEqual((w.events, (self.home / "muted").exists()), ([], False), "switched off")
        write(store, {"driftHomeAssistant": {"call": True}})
        self.assertTrue(wait_for(lambda: told() == [[True, False]]), (w.events, self.said()))
        self.assertEqual([e["data"]["unique_id"] for _p, e in w.events if e["type"] == "register_sensor"], ["in_call", "call_muted"])
        w.push("command_mute_call")
        self.assertTrue(wait_for(lambda: (self.home / "muted").exists()))
        self.assertEqual((self.home / "muted").read_text(), "-c bar ipc call bar mute\n")
        w.push("command_unmute_call")
        self.assertTrue(wait_for(lambda: (self.home / "muted").read_text().endswith("bar unmute\n")))
        write(call, {"connected": True, "call": True, "muted": True})
        self.assertTrue(wait_for(lambda: told()[-1] == [True, True]))
        call.unlink()
        self.assertTrue(wait_for(lambda: told()[-1] == [False, False]))
        w.do(lambda: w.connection.close(1001, None))
        self.assertTrue(wait_for(lambda: len(told()) == 4), told())
        write(store, {"driftHomeAssistant": {"call": False}})
        self.assertTrue(wait_for(lambda: told()[-1] == [None, None]), told())
        self.assertEqual(w.shown, {})

    def test_what_plays_here(self):
        w = self.world
        video, music, idle = Player(w, "brave.instance1", "Playing"), Player(w, "mpv", "Playing"), Player(w, "other", "Paused")
        twin = Player(w, "playerctld", "Playing")
        self.connect()
        self.start()

        def order(what):
            before = len(w.confirmed)
            w.push(what)
            self.assertTrue(wait_for(lambda: len(w.confirmed) > before), self.said())

        def now():
            return [p.status for p in (video, music, idle)]
        order("command_resume_media")
        self.assertEqual(now(), ["Playing", "Playing", "Paused"], "nothing was paused here")
        order("command_pause_media")
        self.assertEqual(now(), ["Paused"] * 3)
        order("command_pause_media")
        order("command_resume_media")
        self.assertEqual(now(), ["Playing", "Playing", "Paused"], "a second pause forgets nothing, the third was the user's")
        order("command_pause_media")
        w.do(lambda: (music.turn("Playing"), music.turn("Paused")))
        order("command_resume_media")
        self.assertEqual(now(), ["Playing", "Paused", "Paused"], "the user went on and paused by hand")
        order("command_resume_media")
        self.assertEqual(now(), ["Playing", "Paused", "Paused"])
        order("command_pause_media")
        w.do(lambda: video.bus.close_sync(None))
        order("command_resume_media")
        self.assertEqual((video.status, idle.asked, twin.asked, w.shown), ("Paused", [], [], {}), "closed meanwhile")

    def test_the_connection_comes_back(self):
        w = self.world
        self.connect()
        self.start()
        w.do(lambda: w.connection.close(1001, None))
        self.assertTrue(wait_for(lambda: w.logins == 2 and w.channel), self.said())
        # A confirmation too late: Home Assistant drops the channel and says nothing else.
        w.late = True
        w.push("One", tag="a")
        self.assertTrue(wait_for(lambda: w.channel and not w.late))
        self.assertEqual(w.logins, 2)
        w.push("Two", tag="a")
        self.shows(summary="Two")
        # Right after its start Home Assistant does not know the device yet.
        w.known = False
        w.do(lambda: w.connection.close(1001, None))
        self.assertTrue(wait_for(lambda: "does not know" in self.state().get("problem", "")))
        w.known = True
        self.assertTrue(wait_for(lambda: w.channel and self.state().get("connected")))

    def test_a_refused_token_is_not_tried_again(self):
        w = self.world
        self.connect()
        self.start()
        w.token = "another"
        w.do(lambda: w.connection.close(1001, None))
        self.assertTrue(wait_for(lambda: "no longer accepts" in self.state().get("problem", "")))
        logins = w.logins
        time.sleep(3)  # longer than the first wait between two attempts
        self.assertEqual(w.logins, logins)
        self.assertIsNone(self.service.poll())

    def test_a_button_that_does_not_arrive_says_so(self):
        w = self.world
        self.connect()
        self.start()
        w.push("Rain?", "Terrarium", tag="t", actions=[{"action": "RAIN", "title": "Rain now"}])
        i, _ = self.shows(summary="Terrarium")
        w.broken = True
        w.press(i, "0")
        self.assertTrue(wait_for(lambda: any("Rain now" in n["summary"] for n in w.shown.values())), w.shown)


@unittest.skipUnless(shutil.which("sway") and shutil.which("qs"), "sway or qs missing (drift deps)")
class Page(Desktop):
    def test_page(self):
        """The settings page with the real program (tests/qml/homeAssistant/page.qml). DRIFT_SHOT=<folder>: its pictures."""
        with tempfile.TemporaryDirectory(prefix="drift-ha-page-") as tmp, testing.temp_home({}, compositor=True) as args:
            for f in (ROOT / "surfaces/settings").iterdir():
                if f.name != "shell.qml":
                    os.symlink(f.resolve(), Path(tmp) / f.name)
            for f, name in (("homeAssistant/page.qml", "shell.qml"), ("TestRun.qml", "TestRun.qml"), ("Shot.qml", "Shot.qml")):
                shutil.copy(ROOT / "tests/qml" / f, Path(tmp) / name)
            page = dict(a.split("=", 1) for a in args)
            os.symlink(TOOL, Path(page["HOME"]) / ".local/bin/drift-home-assistant")
            env = {**self.env, **page, "DRIFT_HOME": page["HOME"], "DRIFT_TEST_URL": self.world.url, "DRIFT_TEST_TOKEN": TOKEN}
            out = subprocess.run(["qs", "-p", str(Path(tmp) / "shell.qml")], env=env, text=True, timeout=60, stdout=subprocess.PIPE, stderr=subprocess.STDOUT).stdout
        self.assertRegex(out, r"DRIFT-TEST RESULT pass=5 fail=0", out[-3000:])
        self.assertNotRegex(out, testing.HEADLESS_ERRORS + "|Traceback")


class Reading(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mod = load_tool()

    def test_address(self):
        for typed, want in ((" https://ha.example.com/ ", "https://ha.example.com"), ("ha.example.com", "https://ha.example.com"),
                            ("homeassistant.local:8123", "http://homeassistant.local:8123"), ("192.168.4.20:8123/lovelace/0", "http://192.168.4.20:8123"),
                            ("http://[fd00::1]:8123", "http://[fd00::1]:8123"), ("", ""), ("ftp://a", ""), ("https://", ""), ("https://me:pw@a.example.com", "")):
            self.assertEqual(self.mod.address(typed), want, typed)

    def test_link(self):
        for target, want in (("/lovelace/0", "https://ha/lovelace/0"), ("https://example.com", "https://example.com"), ("//evil", ""), ("noAction", ""),
                             ("app://x", ""), ("entityId:sun.sun", ""), ("javascript:x", ""), ("file:///etc/passwd", ""), (None, ""), (3, "")):
            self.assertEqual(self.mod.link("https://ha", target), want, target)

    def test_odd_messages(self):
        """Whatever an automation sends, it is a notification and never a crash."""
        for data in ("x", [], {"actions": "x"}, {"actions": [None, {}, {"title": "no name"}, {"action": "x"}]}, {"timeout": "soon"}, {"push": 1}, {"tag": 7}):
            note = self.mod.read({"message": "m", "data": data}, "https://ha")
            self.assertEqual((note["summary"], note["actions"]), ("m", []), data)
        self.assertIsNone(self.mod.read({"message": "TTS"}, ""))

    def test_service(self):
        self.assertEqual(self.mod.service_of("My-PC"), "notify.mobile_app_my_pc")


if __name__ == "__main__":
    unittest.main()
