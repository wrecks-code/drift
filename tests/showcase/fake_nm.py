#!/usr/bin/python3
"""A stand-in for NetworkManager on the pictures' private system bus: one Wi-Fi adapter, connected to
a made-up network with two more in reach. Read only: joining and leaving do nothing. Only what
Quickshell's Networking module asks for is here (nmcli is a stub of make.sh)."""
import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

NM = "org.freedesktop.NetworkManager"
ROOT = "/org/freedesktop/NetworkManager"
DEVICE, ACTIVE = ROOT + "/Devices/1", ROOT + "/ActiveConnection/1"
V = GLib.Variant
WPA2 = 0x100 | 0x8 | 0x80  # key management PSK, CCMP for the pair and the group
NETWORKS = [("Riverside", 88, 5180), ("Boathouse", 61, 2437), ("Millpond", 42, 2462)]


def access_point(n):
    ssid, strength, frequency = NETWORKS[n]
    return {"Flags": V("u", 1), "WpaFlags": V("u", 0), "RsnFlags": V("u", WPA2), "Ssid": V("ay", ssid.encode()),
            "Frequency": V("u", frequency), "HwAddress": V("s", f"02:00:00:00:00:{n + 1:02d}"), "Mode": V("u", 2),
            "MaxBitrate": V("u", 540000), "Strength": V("y", strength), "LastSeen": V("i", 1)}


APS = {f"{ROOT}/AccessPoint/{n + 1}": access_point(n) for n in range(len(NETWORKS))}
SAVED = ROOT + "/Settings/1"
SETTINGS = {"connection": {"id": V("s", "Riverside"), "uuid": V("s", "00000000-0000-4000-8000-000000000001"),
                           "type": V("s", "802-11-wireless")},
            "802-11-wireless": {"ssid": V("ay", b"Riverside"), "mode": V("s", "infrastructure")},
            "802-11-wireless-security": {"key-mgmt": V("s", "wpa-psk")}}

PROPS = {
    (ROOT, NM): {
        "Version": V("s", "1.54.0"), "State": V("u", 70), "Startup": V("b", False), "NetworkingEnabled": V("b", True),
        "WirelessEnabled": V("b", True), "WirelessHardwareEnabled": V("b", True), "Connectivity": V("u", 4),
        "ConnectivityCheckAvailable": V("b", False), "ConnectivityCheckEnabled": V("b", False),
        "ConnectivityCheckUri": V("s", ""), "Devices": V("ao", [DEVICE]), "AllDevices": V("ao", [DEVICE]),
        "ActiveConnections": V("ao", [ACTIVE]), "PrimaryConnection": V("o", ACTIVE)},
    (DEVICE, NM + ".Device"): {
        "Interface": V("s", "wlan0"), "IpInterface": V("s", "wlan0"), "HwAddress": V("s", "02:00:00:00:00:10"),
        "DeviceType": V("u", 2), "State": V("u", 100), "StateReason": V("(uu)", (100, 0)), "Managed": V("b", True),
        "Real": V("b", True), "Autoconnect": V("b", True), "ActiveConnection": V("o", ACTIVE),
        "AvailableConnections": V("ao", [SAVED]), "Metered": V("u", 4)},
    (DEVICE, NM + ".Device.Wireless"): {
        "HwAddress": V("s", "02:00:00:00:00:10"), "Mode": V("u", 2), "Bitrate": V("u", 540000),
        "AccessPoints": V("ao", list(APS)), "ActiveAccessPoint": V("o", list(APS)[0]),
        "WirelessCapabilities": V("u", 0xFFF), "LastScan": V("x", 1)},
    (ACTIVE, NM + ".Connection.Active"): {
        "Connection": V("o", SAVED), "SpecificObject": V("o", list(APS)[0]), "Id": V("s", "Riverside"),
        "Uuid": SETTINGS["connection"]["uuid"], "Type": V("s", "802-11-wireless"), "Devices": V("ao", [DEVICE]),
        "State": V("u", 2), "StateFlags": V("u", 0), "Default": V("b", True), "Vpn": V("b", False)},
    (SAVED, NM + ".Settings.Connection"): {"Unsaved": V("b", False), "Flags": V("u", 0), "Filename": V("s", "")},
    (ROOT + "/Settings", NM + ".Settings"): {"Connections": V("ao", [SAVED]), "CanModify": V("b", False)},
    **{(path, NM + ".AccessPoint"): ap for path, ap in APS.items()},
}
METHODS = {
    NM: {"GetDevices": ("", "ao", [DEVICE]), "GetAllDevices": ("", "ao", [DEVICE])},
    NM + ".Device.Wireless": {"GetAccessPoints": ("", "ao", list(APS)), "GetAllAccessPoints": ("", "ao", list(APS)),
                              "RequestScan": ("a{sv}", "", None)},
    NM + ".Settings": {"ListConnections": ("", "ao", [SAVED])},
    NM + ".Settings.Connection": {"GetSettings": ("", "a{sa{sv}}", SETTINGS)},
}


def xml(iface, props):
    arg = '<arg type="{}" direction="{}"/>'.format
    out = [f'<node><interface name="{iface}">']
    for name, (takes, gives, _) in METHODS.get(iface, {}).items():
        out.append(f'<method name="{name}">{arg(takes, "in") if takes else ""}{arg(gives, "out") if gives else ""}</method>')
    out += [f'<property name="{k}" type="{v.get_type_string()}" access="read"/>' for k, v in props.items()]
    return "".join(out) + "</interface></node>"


def on_call(_bus, _sender, _path, iface, method, _args, invocation):
    gives, value = METHODS[iface][method][1:]
    invocation.return_value(V(f"({gives})", (value,)) if gives else None)


def on_get(_bus, _sender, path, iface, name):
    return PROPS[path, iface][name]


def on_bus(bus, _name):
    for (path, iface), props in PROPS.items():
        bus.register_object(path, Gio.DBusNodeInfo.new_for_xml(xml(iface, props)).interfaces[0], on_call, on_get, None)


Gio.bus_own_name(Gio.BusType.SYSTEM, NM, Gio.BusNameOwnerFlags.NONE, on_bus, None, None)
GLib.MainLoop().run()
