#!/usr/bin/python3
"""A stand-in for BlueZ on a private bus, for `drift test bluetooth`: never the machine's BlueZ.

  fake_bluez.py serve          own org.bluez on DBUS_SYSTEM_BUS_ADDRESS (a private bus)
  fake_bluez.py ping           exit 0 once it serves
  fake_bluez.py <cmd> [args]   poke it, print the answer (JSON)

It has one adapter (hci0) with a paired pair of headphones; a search finds five devices, each
pairing in its own way, as BlueZ would ask its default agent (org.bluez.Agent1):

  Keyboard      DisplayPasskey 4821 ("type 00:..:02 3" types three keys, "finish 00:..:02" ends it)
  Phone         RequestConfirmation 7
  Old keyboard  DisplayPinCode "093412"
  Car kit       RequestPinCode
  Watch         RequestPasskey
  Tablet        RequestConfirmation 615243

The headphones report their battery (Battery1, 80 %).
Pokes: log (what happened, oldest first), type, finish, authorize <addr> (RequestAuthorization),
service <addr> <uuid> (AuthorizeService), cancel (Agent1.Cancel), stall <addr> (RequestConfirmation
nobody pairs for), other (a blueman-applet in DRIFT_BT_AGENT_PROC).
Only what Quickshell's Bluetooth module and drift-bt-agent use is here.
"""
import json
import os
import sys

import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

ADAPTER = "/org/bluez/hci0"
TEST_PATH = "/org/drift/FakeBluez"
TEST_IFACE = "org.drift.FakeBluez"

XML = """
<node>
  <interface name="org.freedesktop.DBus.ObjectManager">
    <method name="GetManagedObjects"><arg type="a{oa{sa{sv}}}" direction="out"/></method>
    <signal name="InterfacesAdded"><arg type="o"/><arg type="a{sa{sv}}"/></signal>
    <signal name="InterfacesRemoved"><arg type="o"/><arg type="as"/></signal>
  </interface>
  <interface name="org.bluez.AgentManager1">
    <method name="RegisterAgent"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
    <method name="UnregisterAgent"><arg type="o" direction="in"/></method>
    <method name="RequestDefaultAgent"><arg type="o" direction="in"/></method>
  </interface>
  <interface name="org.bluez.Adapter1">
    <method name="StartDiscovery"/>
    <method name="StopDiscovery"/>
    <method name="RemoveDevice"><arg type="o" direction="in"/></method>
    <method name="SetDiscoveryFilter"><arg type="a{sv}" direction="in"/></method>
    <property name="Address" type="s" access="read"/>
    <property name="AddressType" type="s" access="read"/>
    <property name="Name" type="s" access="read"/>
    <property name="Alias" type="s" access="readwrite"/>
    <property name="Class" type="u" access="read"/>
    <property name="Powered" type="b" access="readwrite"/>
    <property name="PowerState" type="s" access="read"/>
    <property name="Discoverable" type="b" access="readwrite"/>
    <property name="DiscoverableTimeout" type="u" access="readwrite"/>
    <property name="Pairable" type="b" access="readwrite"/>
    <property name="PairableTimeout" type="u" access="readwrite"/>
    <property name="Discovering" type="b" access="read"/>
    <property name="UUIDs" type="as" access="read"/>
  </interface>
  <interface name="org.bluez.Device1">
    <method name="Connect"/>
    <method name="Disconnect"/>
    <method name="Pair"/>
    <method name="CancelPairing"/>
    <property name="Address" type="s" access="read"/>
    <property name="AddressType" type="s" access="read"/>
    <property name="Name" type="s" access="read"/>
    <property name="Alias" type="s" access="readwrite"/>
    <property name="Icon" type="s" access="read"/>
    <property name="Paired" type="b" access="read"/>
    <property name="Bonded" type="b" access="read"/>
    <property name="Trusted" type="b" access="readwrite"/>
    <property name="Blocked" type="b" access="readwrite"/>
    <property name="WakeAllowed" type="b" access="readwrite"/>
    <property name="Connected" type="b" access="read"/>
    <property name="LegacyPairing" type="b" access="read"/>
    <property name="ServicesResolved" type="b" access="read"/>
    <property name="Adapter" type="o" access="read"/>
    <property name="UUIDs" type="as" access="read"/>
  </interface>
  <interface name="org.bluez.Battery1">
    <property name="Percentage" type="y" access="read"/>
  </interface>
  <interface name="org.drift.FakeBluez">
    <method name="Poke"><arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="s" direction="out"/></method>
  </interface>
</node>
"""
NODE = Gio.DBusNodeInfo.new_for_xml(XML)
IFACES = {i.name: i for i in NODE.interfaces}

# name, address, icon, how it pairs (Agent1 method), its number
FOUND = [
    ("Keyboard", "00:11:22:33:44:02", "input-keyboard", "DisplayPasskey", 4821),
    ("Phone", "00:11:22:33:44:03", "phone", "RequestConfirmation", 7),
    ("Old keyboard", "00:11:22:33:44:04", "input-keyboard", "DisplayPinCode", "093412"),
    ("Car kit", "00:11:22:33:44:05", "audio-card", "RequestPinCode", None),
    ("Watch", "00:11:22:33:44:06", "", "RequestPasskey", None),
    ("Tablet", "00:11:22:33:44:07", "computer", "RequestConfirmation", 615243),
]
HEADPHONES = ("Headphones", "00:11:22:33:44:01", "audio-headphones")


def dev_path(addr):
    return ADAPTER + "/dev_" + addr.replace(":", "_")


def device_props(name, addr, icon, paired=False):
    return {
        "Address": ("s", addr), "AddressType": ("s", "public"), "Name": ("s", name), "Alias": ("s", name),
        "Icon": ("s", icon), "Paired": ("b", paired), "Bonded": ("b", paired), "Trusted": ("b", paired),
        "Blocked": ("b", False), "WakeAllowed": ("b", False), "Connected": ("b", False),
        "LegacyPairing": ("b", False), "ServicesResolved": ("b", False), "Adapter": ("o", ADAPTER), "UUIDs": ("as", []),
    }


def poke(cmd, args):
    bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    out = bus.call_sync("org.bluez", TEST_PATH, TEST_IFACE, "Poke", GLib.Variant("(sas)", (cmd, args)),
                        GLib.VariantType("(s)"), Gio.DBusCallFlags.NONE, 5000, None)
    return out.unpack()[0]


def serve():
    bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    objs = {ADAPTER: {"org.bluez.Adapter1": {
        "Address": ("s", "AA:AA:AA:AA:AA:AA"), "AddressType": ("s", "public"), "Name": ("s", "fake"), "Alias": ("s", "Fake adapter"),
        "Class": ("u", 0), "Powered": ("b", True), "PowerState": ("s", "on"), "Discoverable": ("b", False),
        "DiscoverableTimeout": ("u", 180), "Pairable": ("b", True), "PairableTimeout": ("u", 0),
        "Discovering": ("b", False), "UUIDs": ("as", [])}}}
    objs[dev_path(HEADPHONES[1])] = {"org.bluez.Device1": device_props(*HEADPHONES, paired=True),
                                     "org.bluez.Battery1": {"Percentage": ("y", 80)}}
    log = []
    agent = {}  # sender, path, capability, default
    pairing = {}  # device path -> Pair invocation
    regs = {}

    def var(sig, value):
        return GLib.Variant(sig, value)

    def name_of(path):
        return objs.get(path, {}).get("org.bluez.Device1", {}).get("Alias", ("s", path))[1]

    def set_prop(path, iface, key, value, sender=None):
        sig = objs[path][iface][key][0]
        objs[path][iface][key] = (sig, value)
        bus.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                        var("(sa{sv}as)", (iface, {key: var(sig, value)}, [])))
        if key == "Trusted" and value:
            log.append({"event": "trusted", "device": name_of(path), "by": "agent" if sender == agent.get("sender") else "app"})

    def managed():
        return {p: {i: {k: var(s, v) for k, (s, v) in props.items()} for i, props in ifs.items()} for p, ifs in objs.items()}

    def register(path, iface):
        # GLib 2.84 renamed it; the old name still works on older distros.
        reg = getattr(bus, "register_object_with_closures2", None) or bus.register_object
        regs[(path, iface)] = reg(path, IFACES[iface], on_call, get_prop, set_prop_call)

    def add_device(name, addr, icon):
        path = dev_path(addr)
        if path in objs:
            return
        objs[path] = {"org.bluez.Device1": device_props(name, addr, icon)}
        register(path, "org.bluez.Device1")
        bus.emit_signal(None, "/", "org.freedesktop.DBus.ObjectManager", "InterfacesAdded",
                        var("(oa{sa{sv}})", (path, managed()[path])))

    def call_agent(method, params, done, reply="()"):
        if not agent.get("default"):
            done(None, "org.bluez.Error.AuthenticationFailed: no agent")
            return

        def finished(b, res):
            try:
                out = b.call_finish(res).unpack()
                done(out[0] if out else None, None)
            except GLib.Error as e:
                done(None, Gio.dbus_error_get_remote_error(e) or e.message)
        bus.call(agent["sender"], agent["path"], "org.bluez.Agent1", method, params, GLib.VariantType(reply),
                 Gio.DBusCallFlags.NONE, 60000, None, finished)

    def paired(path):
        set_prop(path, "org.bluez.Device1", "Paired", True)
        set_prop(path, "org.bluez.Device1", "Bonded", True)
        inv = pairing.pop(path, None)
        if inv:
            inv.return_value(None)

    def failed(path, error):
        inv = pairing.pop(path, None)
        if inv:
            inv.return_dbus_error(error, "fake: pairing failed")

    def start_pair(path, inv):
        name, addr, icon, how, number = next(f for f in FOUND if dev_path(f[1]) == path)
        pairing[path] = inv

        def answered(value, error):
            log.append({"event": "reply", "method": how, "device": name, "error": error,
                        "value": value if not isinstance(value, GLib.Variant) else value.unpack()})
            if error:
                failed(path, "org.bluez.Error.AuthenticationRejected" if "Rejected" in error else "org.bluez.Error.AuthenticationCanceled")
            elif how not in ("DisplayPasskey", "DisplayPinCode"):
                paired(path)
        if how == "DisplayPasskey":
            call_agent(how, GLib.Variant("(ouq)", (path, number, 0)), answered)
        elif how == "DisplayPinCode":
            call_agent(how, GLib.Variant("(os)", (path, number)), answered)
        elif how == "RequestConfirmation":
            call_agent(how, GLib.Variant("(ou)", (path, number)), answered)
        elif how == "RequestPinCode":
            call_agent(how, GLib.Variant("(o)", (path,)), answered, "(s)")
        elif how == "RequestPasskey":
            call_agent(how, GLib.Variant("(o)", (path,)), answered, "(u)")

    def on_call(_conn, sender, path, iface, method, params, inv):
        args = params.unpack()
        if iface == "org.freedesktop.DBus.ObjectManager":
            inv.return_value(var("(a{oa{sa{sv}}})", (managed(),)))
        elif iface == "org.bluez.AgentManager1":
            if method == "RegisterAgent":
                agent.update(sender=sender, path=args[0], capability=args[1], default=False)
                log.append({"event": "register", "capability": args[1]})
            elif method == "RequestDefaultAgent":
                agent["default"] = agent.get("sender") == sender and agent.get("path") == args[0]
                log.append({"event": "default", "ok": agent["default"]})
            elif method == "UnregisterAgent":
                agent.clear()
                log.append({"event": "unregister"})
            inv.return_value(None)
        elif iface == "org.bluez.Adapter1":
            if method == "StartDiscovery":
                log.append({"event": "search", "on": True})
                set_prop(ADAPTER, iface, "Discovering", True)
                GLib.timeout_add(150, lambda: [add_device(*f[:3]) for f in FOUND] and False)
            elif method == "StopDiscovery":
                log.append({"event": "search", "on": False})
                set_prop(ADAPTER, iface, "Discovering", False)
            inv.return_value(None)
        elif iface == "org.bluez.Device1":
            if method == "Pair":
                log.append({"event": "pair", "device": name_of(path)})
                start_pair(path, inv)
                return
            if method == "CancelPairing":
                log.append({"event": "cancelPairing", "device": name_of(path)})
                failed(path, "org.bluez.Error.AuthenticationCanceled")
            elif method in ("Connect", "Disconnect"):
                log.append({"event": method.lower(), "device": name_of(path)})
                set_prop(path, iface, "Connected", method == "Connect")
            inv.return_value(None)
        elif iface == TEST_IFACE:
            inv.return_value(var("(s)", (json.dumps(test_poke(*args)),)))

    def test_poke(cmd, args):
        if cmd == "log":
            return log
        if cmd == "agent":
            return {k: v for k, v in agent.items() if k != "sender"}
        path = dev_path(args[0]) if args else ""
        name = name_of(path)

        def answered(method):
            def done(value, error):
                log.append({"event": "reply", "method": method, "device": name, "error": error, "value": value})
            return done
        if cmd == "type":
            call_agent("DisplayPasskey", GLib.Variant("(ouq)", (path, 4821, int(args[1]))), answered("DisplayPasskey"))
        elif cmd == "finish":
            paired(path)
        elif cmd == "authorize":
            call_agent("RequestAuthorization", GLib.Variant("(o)", (path,)), answered("RequestAuthorization"))
        elif cmd == "service":
            call_agent("AuthorizeService", GLib.Variant("(os)", (path, args[1])), answered("AuthorizeService"))
        elif cmd == "stall":
            call_agent("RequestConfirmation", GLib.Variant("(ou)", (path, 615243)), answered("RequestConfirmation"))
        elif cmd == "cancel":
            call_agent("Cancel", None, answered("Cancel"))
        elif cmd == "other":
            d = os.path.join(os.environ["DRIFT_BT_AGENT_PROC"], "4242")
            os.makedirs(d, exist_ok=True)
            with open(os.path.join(d, "cmdline"), "wb") as f:
                f.write(b"/usr/bin/python3\0/usr/bin/blueman-applet\0")
        return "ok"

    def get_prop(_conn, _sender, path, iface, key):
        sig, value = objs[path][iface][key]
        return var(sig, value)

    def set_prop_call(_conn, sender, path, iface, key, value):
        value = value.unpack()
        if key == "Alias" and value == "":
            value = objs[path][iface]["Name"][1]  # BlueZ: an empty alias is the device's own name again
        if key in ("Alias", "Discoverable"):
            log.append({"event": "set", "key": key, "value": value, "device": name_of(path)})
        set_prop(path, iface, key, value, sender)
        return True

    register("/", "org.freedesktop.DBus.ObjectManager")
    register("/org/bluez", "org.bluez.AgentManager1")
    register(ADAPTER, "org.bluez.Adapter1")
    register(dev_path(HEADPHONES[1]), "org.bluez.Device1")
    register(dev_path(HEADPHONES[1]), "org.bluez.Battery1")
    register(TEST_PATH, TEST_IFACE)

    loop = GLib.MainLoop()
    # The agent goes with its connection, as BlueZ forgets it.
    def gone(_conn, _sender, _path, _iface, _signal, params):
        name, _old, new = params.unpack()
        if not new and agent.get("sender") == name:
            agent.clear()
            log.append({"event": "agentGone"})
    bus.signal_subscribe("org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged", "/org/freedesktop/DBus",
                         None, Gio.DBusSignalFlags.NONE, gone)
    Gio.bus_own_name_on_connection(bus, "org.bluez", Gio.BusNameOwnerFlags.NONE, None, lambda *_: loop.quit())
    loop.run()


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "serve"
    if cmd == "serve":
        serve()
    elif cmd == "ping":
        try:
            poke("log", [])
        except GLib.Error:
            sys.exit(1)
    else:
        print(poke(cmd, sys.argv[2:]))
