"""drift-nm-agent: its decisions without D-Bus (what it asks for, what it answers), and the VPN
request path end to end against a fake NetworkManager on a private bus, with fake VPN plugins and
fake auth dialogs (never the machine's NetworkManager or system bus).
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import importlib.machinery
import importlib.util
import json
import os
import queue
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import warnings
from pathlib import Path

BIN = Path(__file__).parents[2] / "parts" / "wifi" / "drift-nm-agent"
loader = importlib.machinery.SourceFileLoader("drift_nm_agent", str(BIN))
spec = importlib.util.spec_from_loader("drift_nm_agent", loader)
A = importlib.util.module_from_spec(spec)
loader.exec_module(A)


def wifi(mgmt="wpa-psk", **extra):
    c = {"connection": {"type": "802-11-wireless", "id": "Home profile", "uuid": "u1"},
         "802-11-wireless": {"ssid": list(b"Home")},
         "802-11-wireless-security": {"key-mgmt": mgmt}}
    c.update(extra)
    return c


class Ask(unittest.TestCase):
    def test_psk(self):
        a = A.ask_for(wifi(), "802-11-wireless-security", A.ALLOW_INTERACTION)
        self.assertEqual((a["kind"], a["fields"], a["ssid"], a["uuid"], a["retry"]), ("psk", ["psk"], "Home", "u1", False))

    def test_wpa3_and_wep(self):
        self.assertEqual(A.ask_for(wifi("sae"), "802-11-wireless-security", 1)["kind"], "psk")
        self.assertEqual(A.ask_for(wifi("none"), "802-11-wireless-security", 1)["fields"], ["wep-key0"])
        self.assertIsNone(A.ask_for(wifi("owe"), "802-11-wireless-security", 1))

    def test_retry(self):
        self.assertTrue(A.ask_for(wifi(), "802-11-wireless-security", A.ALLOW_INTERACTION | A.REQUEST_NEW)["retry"])

    def test_no_interaction_or_other_types(self):
        self.assertIsNone(A.ask_for(wifi(), "802-11-wireless-security", 0))
        vpn = {"connection": {"type": "vpn", "id": "Work"}}
        self.assertIsNone(A.ask_for(vpn, "vpn", A.ALLOW_INTERACTION))

    def test_enterprise(self):
        c = wifi("wpa-eap", **{"802-1x": {"eap": ["peap"], "identity": "alice"}})
        a = A.ask_for(c, "802-1x", A.ALLOW_INTERACTION)
        self.assertEqual((a["kind"], a["fields"], a["identity"]), ("eap", ["identity", "password"], "alice"))
        c["802-1x"]["eap"] = ["tls"]
        self.assertEqual(A.ask_for(c, "802-1x", 1)["fields"], ["private-key-password"])

    def test_ssid_fallback(self):
        c = wifi()
        del c["802-11-wireless"]["ssid"]
        self.assertEqual(A.ssid_of(c), "Home profile")


class Reply(unittest.TestCase):
    def test_psk(self):
        a = A.ask_for(wifi(), "802-11-wireless-security", 1)
        self.assertEqual(A.reply_for(a, {"psk": "secret12"}), {"802-11-wireless-security": {"psk": "secret12"}})
        self.assertIsNone(A.reply_for(a, {"psk": ""}))
        self.assertIsNone(A.reply_for(a, {}))

    def test_enterprise_keeps_or_changes_user(self):
        a = A.ask_for(wifi("wpa-eap", **{"802-1x": {"eap": ["ttls"], "identity": "alice"}}), "802-1x", 1)
        self.assertEqual(A.reply_for(a, {"identity": "", "password": "pw"}), {"802-1x": {"identity": "alice", "password": "pw"}})
        self.assertFalse(A.identity_changed(a, {"identity": "alice", "password": "pw"}))
        self.assertTrue(A.identity_changed(a, {"identity": "bob", "password": "pw"}))



NAME_FILE = """[VPN Connection]
name={name}
service=org.freedesktop.NetworkManager.{name}
program=/usr/libexec/nm-{name}-service
aliases=org.example.{name};

[GNOME]
auth-dialog={dialog}
{extra}
"""


def plugin_dir(d, name, dialog, extra=""):
    p = Path(d) / f"nm-{name}-service.name"
    p.write_text(NAME_FILE.format(name=name, dialog=dialog, extra=extra))
    p.chmod(0o644)
    return p


def vpn(service="org.freedesktop.NetworkManager.openvpn", data=None, uuid="v1", name="Work"):
    return {"connection": {"type": "vpn", "id": name, "uuid": uuid},
            "vpn": {"service-type": service, "data": data or {}, "secrets": {}}}


class VpnPlugins(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.d = self.tmp.name
        self.dialog = Path(self.d) / "dialog"
        self.dialog.write_text("#!/bin/sh\n")
        self.dialog.chmod(0o755)

    def tearDown(self):
        self.tmp.cleanup()

    def test_finds_by_service_or_alias(self):
        plugin_dir(self.d, "openvpn", self.dialog, "supports-external-ui-mode=true\nsupports-hints=yes")
        p = A.find_plugin("org.freedesktop.NetworkManager.openvpn", [self.d])
        self.assertEqual((p["name"], p["dialog"], p["external"], p["hints"]), ("openvpn", str(self.dialog), True, True))
        self.assertEqual(A.find_plugin("org.example.openvpn", [self.d])["name"], "openvpn")
        self.assertIsNone(A.find_plugin("org.freedesktop.NetworkManager.vpnc", [self.d]))
        self.assertIsNone(A.find_plugin("", [self.d]))

    def test_first_folder_wins_and_writable_files_are_skipped(self):
        etc, lib = Path(self.d) / "etc", Path(self.d) / "lib"
        etc.mkdir()
        lib.mkdir()
        plugin_dir(lib, "openconnect", "/lib/dialog")
        plugin_dir(etc, "openconnect", "/etc/dialog")
        self.assertEqual(A.find_plugin("org.freedesktop.NetworkManager.openconnect", [etc, lib])["dialog"], "/etc/dialog")
        (etc / "nm-openconnect-service.name").chmod(0o666)
        self.assertEqual(A.find_plugin("org.freedesktop.NetworkManager.openconnect", [etc, lib])["dialog"], "/lib/dialog")

    def test_route(self):
        plugin_dir(self.d, "openconnect", self.dialog)
        plugin_dir(self.d, "openvpn", self.dialog, "supports-external-ui-mode=true")
        plugin_dir(self.d, "pptp", "/nonexistent/dialog", "supports-external-ui-mode=true")
        oc = A.vpn_route(vpn("org.freedesktop.NetworkManager.openconnect"), "vpn", A.ALLOW_INTERACTION, [self.d])
        self.assertEqual(oc[0], "dialog")
        self.assertEqual(A.vpn_route(vpn(), "vpn", A.ALLOW_INTERACTION, [self.d])[0], "external")
        self.assertEqual(A.vpn_route(vpn("org.freedesktop.NetworkManager.pptp"), "vpn", 1, [self.d]), ("prompt", None))
        self.assertEqual(A.vpn_route(vpn("org.example.none"), "vpn", 1, [self.d]), ("prompt", None))
        self.assertIsNone(A.vpn_route(vpn(), "vpn", 0, [self.d]))
        self.assertIsNone(A.vpn_route({"connection": {"type": "wireguard"}}, "wireguard", 1, [self.d]))


class VpnProtocol(unittest.TestCase):
    def test_argv(self):
        plugin = {"dialog": "/d", "hints": True, "external": True}
        argv = A.dialog_argv(plugin, vpn(), "svc", ["password", "x-vpn-message:Hi"], A.ALLOW_INTERACTION | A.REQUEST_NEW)
        self.assertEqual(argv, ["/d", "-u", "v1", "-n", "Work", "-s", "svc", "-i", "-r", "-t", "password", "-t", "x-vpn-message:Hi", "--external-ui-mode"])
        argv = A.dialog_argv({"dialog": "/d"}, vpn(), "svc", ["password"], A.ALLOW_INTERACTION)
        self.assertEqual(argv, ["/d", "-u", "v1", "-n", "Work", "-s", "svc", "-i"])

    def test_stdin(self):
        v = {"data": {"gateway": "vpn.example", "note": "a\nb"}, "secrets": {"cookie": "c"}}
        self.assertEqual(A.dialog_input(v, False), "DATA_KEY=gateway\nDATA_VAL=vpn.example\nDATA_KEY=note\nDATA_VAL=a b\n"
                         "SECRET_KEY=cookie\nSECRET_VAL=c\nDONE\n\n")
        self.assertTrue(A.dialog_input({}, True).endswith("DONE\n\nQUIT\n\n"))

    def test_window_answer(self):
        self.assertIsNone(A.pairs("cookie\nC1\ngateway\n"))
        self.assertEqual(A.pairs("cookie\nC1\ngateway\nvpn.example\n\n"), {"cookie": "C1", "gateway": "vpn.example"})
        self.assertEqual(A.pairs("cookie\nC1\n", final=True), {"cookie": "C1"})

    def test_external_ui(self):
        text = """[VPN Plugin UI]
Version=2
Description=You need to authenticate to access the Virtual Private Network 'Work'.
Title=Authenticate VPN

[password]
Value=
Label=Password:
IsSecret=true
ShouldAsk=true

[x-dynamic-challenge-echo:Token]
Value=
Label=Token:
IsSecret=true
ShouldAsk=true
ForceEcho=true

[cert-pass]
Value=sav\\sed
Label=Certificate password:
IsSecret=true
ShouldAsk=false
"""
        ui = A.external_ui(text)
        self.assertEqual([(f["key"], f["label"], f["secret"]) for f in ui["fields"]],
                         [("password", "Password", True), ("x-dynamic-challenge-echo:Token", "Token", False)])
        self.assertEqual(ui["known"], {"cert-pass": "sav ed"})
        self.assertIn("authenticate", ui["message"])
        self.assertEqual(A.external_ui(""), {"message": "", "fields": [], "known": {}})
        self.assertIsNone(A.external_ui("[Other]\nVersion=2\n"))
        self.assertIsNone(A.external_ui("[VPN Plugin UI]\nVersion=1\n"))

    def test_hint_fields(self):
        msg, fields = A.hint_fields("org.example.x", {}, ["x-vpn-message:Open the app", "x-dynamic-challenge:Code from the app"])
        self.assertEqual(msg, "Open the app")
        self.assertEqual([(f["key"], f["label"], f["secret"]) for f in fields], [("x-dynamic-challenge:Code from the app", "Code from the app", True)])
        # No hints: what the plugin keeps outside the profile, else a password.
        _, fields = A.hint_fields("org.freedesktop.NetworkManager.openvpn", {"password-flags": "2", "cert-pass-flags": "0"}, [])
        self.assertEqual([f["key"] for f in fields], ["password"])
        _, fields = A.hint_fields("org.freedesktop.NetworkManager.vpnc", {"Xauth password-flags": "1", "IPSec secret-flags": "1"}, [])
        self.assertEqual([f["label"] for f in fields], ["Password", "Group password"])
        _, fields = A.hint_fields("org.example.x", {}, [])
        self.assertEqual([(f["key"], f["label"]) for f in fields], [("password", "Password")])
        _, fields = A.hint_fields("org.freedesktop.NetworkManager.openvpn", {}, ["password"])
        self.assertEqual([(f["key"], f["label"]) for f in fields], [("password", "Password")])

    def test_reply(self):
        ask = A.vpn_ask(vpn(), A.ALLOW_INTERACTION, "", [{"key": "password", "label": "Password", "secret": True, "value": ""}], {"cert-pass": "c"})
        self.assertNotIn("known", A.public(ask))
        self.assertEqual(A.reply_for(ask, {"password": "pw"}), {"vpn": {"secrets": {"cert-pass": "c", "password": "pw"}}})
        self.assertIsNone(A.reply_for(ask, {"password": ""}))
        self.assertEqual((ask["kind"], ask["name"], ask["uuid"], ask["retry"]), ("vpn", "Work", "v1", False))


# --- end to end ------------------------------------------------------------------------------

try:
    import gi
    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib
except (ImportError, ValueError):
    Gio = GLib = None

BUS_CONF = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:dir={dir}</listen>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
"""

AGENT_MANAGER = """<node><interface name="org.freedesktop.NetworkManager.AgentManager">
  <method name="RegisterWithCapabilities"><arg type="s" direction="in"/><arg type="u" direction="in"/></method>
</interface></node>"""

# A plugin's dialog window (old style): logs what it got, answers as vpn.data "mode" says.
WINDOW = """#!{py} -I
import os, sys, time
log = open(os.environ["FAKE_DIALOG_LOG"], "a")
log.write("argv " + " ".join(sys.argv[1:]) + "\\n")
log.write("pid " + str(os.getpid()) + "\\n")
log.flush()
data, key = {{}}, None
for line in sys.stdin:
    line = line.rstrip("\\n")
    log.write("in " + line + "\\n")
    if line == "DONE":
        break
    if line.startswith("DATA_KEY="):
        key = line[9:]
    elif line.startswith("DATA_VAL="):
        data[key] = line[9:]
log.flush()
mode = data.get("mode", "ok")
if mode == "cancel":
    sys.exit(1)
if mode == "stubborn":
    import signal
    signal.signal(signal.SIGTERM, lambda *a: (log.write("term\\n"), log.flush(), os._exit(143)))
    log.write("deaf\\n")  # the test cancels only now: a SIGTERM before the handler would end it unlogged
    log.flush()
    while True:
        signal.pause()
if mode == "ok":
    sys.stdout.write("cookie\\nC123\\ngateway\\nvpn.example\\n\\n")
    sys.stdout.flush()
for line in sys.stdin:
    if line.strip() == "QUIT":
        log.write("quit\\n")
        log.flush()
        sys.exit(0 if mode == "ok" else 1)
sys.exit(0 if mode == "ok" else 1)
"""

# A dialog with the external UI mode: describes a password field, knows a saved certificate password.
EXTERNAL = """#!{py} -I
import os, sys
log = open(os.environ["FAKE_DIALOG_LOG"], "a")
log.write("argv " + " ".join(sys.argv[1:]) + "\\n")
log.write("lang " + os.environ.get("LANGUAGE", "") + "\\n")
log.write("stdin " + repr(sys.stdin.read()) + "\\n")
log.flush()
print("[VPN Plugin UI]\\nVersion=2\\nDescription=Authenticate\\nTitle=Authenticate VPN\\n")
print("[password]\\nValue=\\nLabel=Password:\\nIsSecret=true\\nShouldAsk=true\\n")
print("[cert-pass]\\nValue=saved\\nLabel=Certificate password:\\nIsSecret=true\\nShouldAsk=false")
"""


@unittest.skipIf(Gio is None or not shutil.which("dbus-daemon"), "needs python-gobject and dbus-daemon")
class VpnEndToEnd(unittest.TestCase):
    """drift-nm-agent against a fake NetworkManager on a private bus."""

    @classmethod
    def setUpClass(cls):
        # PyGObject's asyncio glue trips over Python 3.14's deprecations on every loop turn (the
        # runner resets the filters, so here and not at import).
        warnings.filterwarnings("ignore", category=DeprecationWarning, module="gi")
        cls.tmp = tempfile.TemporaryDirectory(prefix="drift-nm-agent-")
        t = Path(cls.tmp.name)
        (t / "bus.conf").write_text(BUS_CONF.format(dir=t))
        cls.daemon = subprocess.Popen(["dbus-daemon", "--config-file=" + str(t / "bus.conf"), "--print-address", "--nofork"],
                                      stdout=subprocess.PIPE, text=True)
        cls.address = cls.daemon.stdout.readline().strip()
        cls.bus = Gio.DBusConnection.new_for_address_sync(
            cls.address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        cls.bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                          GLib.Variant("(su)", ("org.freedesktop.NetworkManager", 4)), None, Gio.DBusCallFlags.NONE, -1, None)
        cls.agents = []

        def on_call(_c, sender, _p, _i, method, params, inv):
            cls.agents.append((sender, params.unpack()))
            inv.return_value(None)
        node = Gio.DBusNodeInfo.new_for_xml(AGENT_MANAGER)
        reg = getattr(cls.bus, "register_object_with_closures2", None) or cls.bus.register_object
        reg("/org/freedesktop/NetworkManager/AgentManager", node.interfaces[0], on_call, None, None)

        plugins = t / "vpn"
        plugins.mkdir()
        cls.log = t / "dialog.log"
        for name, body, extra in (("fakeweb", WINDOW, ""), ("fakeext", EXTERNAL, "supports-external-ui-mode=true\nsupports-hints=true")):
            prog = t / (name + "-auth-dialog")
            prog.write_text(body.format(py=sys.executable))
            prog.chmod(0o755)
            plugin_dir(plugins, name, prog, extra)
        env = {k: v for k, v in os.environ.items() if not k.startswith("DBUS_")}
        env.update(DBUS_SYSTEM_BUS_ADDRESS=cls.address, DRIFT_NM_VPN_DIRS=str(plugins), DRIFT_NM_AGENT_VPN_TIMEOUT="2",
                   FAKE_DIALOG_LOG=str(cls.log))
        cls.agent = subprocess.Popen([sys.executable, "-I", str(BIN)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env, text=True)
        cls.lines = queue.Queue()
        threading.Thread(target=lambda: [cls.lines.put(json.loads(x)) for x in cls.agent.stdout], daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.agent.stdin.close()
        try:
            cls.agent.wait(timeout=5)
        except subprocess.TimeoutExpired:
            cls.agent.kill()
        cls.daemon.terminate()
        cls.daemon.wait()
        cls.tmp.cleanup()

    def setUp(self):
        self.ready()
        self.log.write_text("")

    def pump(self, until, seconds=6):
        end = time.monotonic() + seconds
        ctx = GLib.MainContext.default()
        while time.monotonic() < end:
            while ctx.iteration(False):
                pass
            got = until()
            if got:
                return got
            time.sleep(0.01)
        self.fail("timed out waiting")

    def line(self, seconds=6):
        def get():
            try:
                return self.lines.get_nowait()
            except queue.Empty:
                return None
        return self.pump(get, seconds)

    def ready(self):
        if not getattr(type(self), "sender", None):
            self.assertEqual(self.line(), {"ready": True})
            sender, (ident, caps) = self.agents[0]
            self.assertEqual((ident, caps), ("drift.nm-agent", 1))
            type(self).sender = sender

    def get_secrets(self, service, data=None, hints=(), flags=1, setting="vpn"):
        conn = {"connection": {"id": GLib.Variant("s", "Uni"), "uuid": GLib.Variant("s", "u-1"), "type": GLib.Variant("s", "vpn")},
                "vpn": {"service-type": GLib.Variant("s", service), "data": GLib.Variant("a{ss}", data or {}),
                        "secrets": GLib.Variant("a{ss}", {})}}
        box = {}

        def done(c, res):
            try:
                box["ok"] = c.call_finish(res).unpack()[0]
            except GLib.Error as e:
                box["error"] = Gio.DBusError.get_remote_error(e)
        self.bus.call(self.sender, "/org/freedesktop/NetworkManager/SecretAgent", "org.freedesktop.NetworkManager.SecretAgent",
                      "GetSecrets", GLib.Variant("(a{sa{sv}}osasu)", (conn, "/org/freedesktop/NetworkManager/Settings/7", setting, list(hints), flags)),
                      GLib.VariantType("(a{sa{sv}})"), Gio.DBusCallFlags.NONE, 10000, None, done)
        return box

    def result(self, box):
        return self.pump(lambda: box or None)

    def cancel(self):
        self.bus.call_sync(self.sender, "/org/freedesktop/NetworkManager/SecretAgent", "org.freedesktop.NetworkManager.SecretAgent",
                           "CancelGetSecrets", GLib.Variant("(os)", ("/org/freedesktop/NetworkManager/Settings/7", "vpn")),
                           None, Gio.DBusCallFlags.NONE, -1, None)

    def send(self, obj):
        self.agent.stdin.write(json.dumps(obj) + "\n")
        self.agent.stdin.flush()

    def logged(self):
        return self.log.read_text().splitlines()

    def test_dialog_window_answers(self):
        box = self.get_secrets("org.freedesktop.NetworkManager.fakeweb", {"mode": "ok"}, ["password"])
        self.assertEqual(self.line(), {"vpn": {"uuid": "u-1", "name": "Uni", "state": "signing-in", "via": "dialog"}})
        self.assertEqual(self.result(box), {"ok": {"vpn": {"secrets": {"cookie": "C123", "gateway": "vpn.example"}}}})
        self.assertEqual(self.line()["vpn"]["state"], "done")
        log = self.pump(lambda: "quit" in self.logged() and self.logged())
        # No -t: this plugin doesn't say supports-hints; no external UI mode either.
        self.assertIn("argv -u u-1 -n Uni -s org.freedesktop.NetworkManager.fakeweb -i", log)
        self.assertIn("in DATA_KEY=mode", log)
        self.assertIn("in DATA_VAL=ok", log)

    def test_dialog_window_canceled(self):
        box = self.get_secrets("org.freedesktop.NetworkManager.fakeweb", {"mode": "cancel"})
        self.assertEqual(self.line()["vpn"]["state"], "signing-in")
        self.assertEqual(self.result(box), {"error": "org.freedesktop.NetworkManager.SecretAgent.UserCanceled"})
        self.assertEqual(self.line()["vpn"]["state"], "canceled")

    def test_dialog_window_timeout(self):
        box = self.get_secrets("org.freedesktop.NetworkManager.fakeweb", {"mode": "wait"})
        self.assertEqual(self.line()["vpn"]["state"], "signing-in")
        self.assertEqual(self.line(seconds=5)["vpn"]["state"], "timeout")
        self.assertEqual(self.result(box), {"error": "org.freedesktop.NetworkManager.SecretAgent.UserCanceled"})
        # The window was told to quit.
        self.pump(lambda: "quit" in self.logged())

    @staticmethod
    def gone_or_zombie(pid):
        """True once the process is reaped or a zombie. Reaped between open and read, the read fails
        with ESRCH (ProcessLookupError), not ENOENT: that means gone too."""
        try:
            return Path(f"/proc/{pid}/stat").read_text().rsplit(")", 1)[1].split()[0] == "Z"
        except (FileNotFoundError, ProcessLookupError):
            return True

    def test_networkmanager_cancels_a_stubborn_window(self):
        box = self.get_secrets("org.freedesktop.NetworkManager.fakeweb", {"mode": "stubborn"})
        self.assertEqual(self.line()["vpn"]["state"], "signing-in")
        pid = int(self.pump(lambda: next((x[4:] for x in self.logged() if x.startswith("pid ")), None)))
        self.pump(lambda: "deaf" in self.logged())
        self.cancel()
        self.assertEqual(self.result(box), {"error": "org.freedesktop.NetworkManager.SecretAgent.AgentCanceled"})
        self.assertEqual(self.line()["vpn"]["state"], "stopped")
        # It ignored QUIT: SIGTERM after 2 s.
        self.pump(lambda: "term" in self.logged(), seconds=5)
        self.pump(lambda: self.gone_or_zombie(pid), seconds=3)

    def test_external_ui_asks_in_drift(self):
        box = self.get_secrets("org.freedesktop.NetworkManager.fakeext", {"remote": "vpn.example"}, ["password"], flags=3)
        ask = self.line()["ask"]
        self.assertEqual((ask["kind"], ask["name"], ask["uuid"], ask["retry"], ask["line"]), ("vpn", "Uni", "u-1", True, "Authenticate"))
        self.assertEqual(ask["fields"], [{"key": "password", "label": "Password", "secret": True, "value": ""}])
        self.assertNotIn("known", ask)
        self.assertEqual(self.line()["vpn"], {"uuid": "u-1", "name": "Uni", "state": "signing-in", "via": "prompt"})
        log = self.logged()
        self.assertIn("argv -u u-1 -n Uni -s org.freedesktop.NetworkManager.fakeext -i -r -t password --external-ui-mode", log)
        self.assertIn("lang en", log)
        self.assertIn("stdin 'DATA_KEY=remote\\nDATA_VAL=vpn.example\\nDONE\\n\\nQUIT\\n\\n'", log)
        self.send({"id": ask["id"], "secrets": {"password": "pw"}})
        self.assertEqual(self.result(box), {"ok": {"vpn": {"secrets": {"cert-pass": "saved", "password": "pw"}}}})
        self.assertEqual(self.line()["vpn"]["state"], "done")

    def test_no_plugin_asks_for_the_hints(self):
        box = self.get_secrets("org.example.none", {}, ["x-vpn-message:Open your app", "x-dynamic-challenge:Code"])
        ask = self.line()["ask"]
        self.assertEqual((ask["line"], [f["label"] for f in ask["fields"]]), ("Open your app", ["Code"]))
        self.line()
        self.send({"id": ask["id"], "cancel": True})
        self.assertEqual(self.result(box), {"error": "org.freedesktop.NetworkManager.SecretAgent.UserCanceled"})
        self.assertEqual(self.line()["vpn"]["state"], "canceled")

    def test_prompt_closes_when_networkmanager_cancels(self):
        box = self.get_secrets("org.example.none", {}, ["password"])
        ask = self.line()["ask"]
        self.line()
        self.cancel()
        self.assertEqual(self.result(box), {"error": "org.freedesktop.NetworkManager.SecretAgent.AgentCanceled"})
        self.assertEqual(self.line(), {"cancel": ask["id"]})
        self.assertEqual(self.line()["vpn"]["state"], "stopped")

    def test_no_interaction_no_dialog(self):
        box = self.get_secrets("org.freedesktop.NetworkManager.fakeweb", {"mode": "ok"}, flags=0)
        self.assertEqual(self.result(box), {"error": "org.freedesktop.NetworkManager.SecretAgent.NoSecrets"})
        self.assertEqual(self.logged(), [])


if __name__ == "__main__":
    unittest.main()
