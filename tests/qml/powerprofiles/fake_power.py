#!/usr/bin/python3
"""Stand-ins for power-profiles-daemon and UPower on a private bus, for `drift test powerprofiles`:
never the machine's daemons.

  fake_power.py serve    own the names on DBUS_SYSTEM_BUS_ADDRESS (a private bus)
  fake_power.py ping     exit 0 once it serves

DRIFT_FAKE_PROFILES: the profiles power-profiles-daemon offers, comma-separated
("power-saver,balanced,performance"); empty: no power-profiles-daemon at all.
DRIFT_FAKE_BATTERY: "1" for one laptop battery at 64%, else UPower without a battery.
DRIFT_FAKE_CHARGE_LIMIT: "1" when that battery can limit its charging (UPower's charge threshold,
EnableChargeThreshold switches ChargeThresholdEnabled), else ChargeThresholdSupported is false.
DRIFT_FAKE_DEVICES: "1" for a mouse that only knows steps (55%, "normal"), a keyboard at 12% and a
controller that charges at 80%.

Like the real daemon: setting ActiveProfile releases every hold; HoldProfile(profile, reason,
application id) switches to that profile (power-saver wins over performance) until ReleaseProfile.
Only what Quickshell's UPower module and Drift's busctl probe use is here.
"""
import os
import sys

import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

PPD = "org.freedesktop.UPower.PowerProfiles"
PPD_PATH = "/org/freedesktop/UPower/PowerProfiles"
UP = "org.freedesktop.UPower"
UP_PATH = "/org/freedesktop/UPower"
DEV = "org.freedesktop.UPower.Device"
BAT_PATH = "/org/freedesktop/UPower/devices/battery_BAT1"
DISPLAY_PATH = "/org/freedesktop/UPower/devices/DisplayDevice"

XML = f"""
<node>
  <interface name="{PPD}">
    <method name="HoldProfile">
      <arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="s" direction="in"/>
      <arg type="u" direction="out"/>
    </method>
    <method name="ReleaseProfile"><arg type="u" direction="in"/></method>
    <property name="ActiveProfile" type="s" access="readwrite"/>
    <property name="PerformanceDegraded" type="s" access="read"/>
    <property name="Profiles" type="aa{{sv}}" access="read"/>
    <property name="ActiveProfileHolds" type="aa{{sv}}" access="read"/>
  </interface>
  <interface name="{UP}">
    <method name="EnumerateDevices"><arg type="ao" direction="out"/></method>
    <method name="GetDisplayDevice"><arg type="o" direction="out"/></method>
    <signal name="DeviceAdded"><arg type="o"/></signal>
    <signal name="DeviceRemoved"><arg type="o"/></signal>
    <property name="OnBattery" type="b" access="read"/>
  </interface>
  <interface name="{DEV}">
    <property name="Type" type="u" access="read"/>
    <property name="PowerSupply" type="b" access="read"/>
    <property name="Energy" type="d" access="read"/>
    <property name="EnergyFull" type="d" access="read"/>
    <property name="EnergyRate" type="d" access="read"/>
    <property name="TimeToEmpty" type="x" access="read"/>
    <property name="TimeToFull" type="x" access="read"/>
    <property name="Percentage" type="d" access="read"/>
    <property name="IsPresent" type="b" access="read"/>
    <property name="State" type="u" access="read"/>
    <property name="Capacity" type="d" access="read"/>
    <property name="IconName" type="s" access="read"/>
    <property name="NativePath" type="s" access="read"/>
    <property name="Model" type="s" access="read"/>
    <method name="EnableChargeThreshold"><arg type="b" direction="in"/></method>
    <property name="ChargeThresholdSupported" type="b" access="read"/>
    <property name="ChargeThresholdEnabled" type="b" access="read"/>
    <property name="ChargeStartThreshold" type="u" access="read"/>
    <property name="ChargeEndThreshold" type="u" access="read"/>
    <property name="BatteryLevel" type="u" access="read"/>
  </interface>
</node>
"""

PROFILES = [p for p in os.environ.get("DRIFT_FAKE_PROFILES", "").split(",") if p]
BATTERY = os.environ.get("DRIFT_FAKE_BATTERY") == "1"
CHARGE_LIMIT = os.environ.get("DRIFT_FAKE_CHARGE_LIMIT") == "1"
state = {"active": "balanced" if "balanced" in PROFILES else (PROFILES[0] if PROFILES else ""), "chosen": "", "holds": {}, "cookie": 0}


def device(kind, supply, present):
    return {"Type": GLib.Variant("u", kind), "PowerSupply": GLib.Variant("b", supply),
            "Energy": GLib.Variant("d", 32.0), "EnergyFull": GLib.Variant("d", 50.0), "EnergyRate": GLib.Variant("d", 8.0),
            "TimeToEmpty": GLib.Variant("x", 14400), "TimeToFull": GLib.Variant("x", 0),
            "Percentage": GLib.Variant("d", 64.0), "IsPresent": GLib.Variant("b", present),
            "State": GLib.Variant("u", 2), "Capacity": GLib.Variant("d", 95.0),
            "IconName": GLib.Variant("s", "battery-good-symbolic"), "NativePath": GLib.Variant("s", "BAT1"),
            "Model": GLib.Variant("s", "Fake battery"),
            "ChargeThresholdSupported": GLib.Variant("b", CHARGE_LIMIT), "ChargeThresholdEnabled": GLib.Variant("b", False),
            "ChargeStartThreshold": GLib.Variant("u", 0), "ChargeEndThreshold": GLib.Variant("u", 0),
            "BatteryLevel": GLib.Variant("u", 1)}


def peripheral(kind, model, percent, state, level):
    return {**device(kind, False, True), "Model": GLib.Variant("s", model), "NativePath": GLib.Variant("s", model.lower().replace(" ", "_")),
            "Percentage": GLib.Variant("d", percent), "State": GLib.Variant("u", state), "BatteryLevel": GLib.Variant("u", level)}


DEVICES = {BAT_PATH: device(2, True, True)} if BATTERY else {}
if os.environ.get("DRIFT_FAKE_DEVICES") == "1":
    base = "/org/freedesktop/UPower/devices/"
    DEVICES |= {base + "mouse_0": peripheral(5, "Office Mouse", 55.0, 2, 6), base + "keyboard_0": peripheral(6, "Travel Keyboard", 12.0, 2, 1),
                base + "gaming_input_0": peripheral(12, "Wireless Controller", 80.0, 1, 1)}
DISPLAY = device(2, True, True) if BATTERY else device(0, False, False)


def holds_variant():
    return GLib.Variant("aa{sv}", [{"Profile": GLib.Variant("s", h[0]), "Reason": GLib.Variant("s", h[1]),
                                    "ApplicationId": GLib.Variant("s", h[2])} for h in state["holds"].values()])


def ppd_props():
    return {"ActiveProfile": GLib.Variant("s", state["active"]),
            "PerformanceDegraded": GLib.Variant("s", ""),
            "Profiles": GLib.Variant("aa{sv}", [{"Profile": GLib.Variant("s", p), "Driver": GLib.Variant("s", "fake")} for p in PROFILES]),
            "ActiveProfileHolds": holds_variant()}


def changed(conn, names):
    props = ppd_props()
    conn.emit_signal(None, PPD_PATH, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                     GLib.Variant("(sa{sv}as)", (PPD, {n: props[n] for n in names}, [])))


def settle(conn):
    """The active profile after a hold came or went: power-saver wins, else performance, else the
    profile the user chose."""
    held = [h[0] for h in state["holds"].values()]
    before = state["active"]
    state["active"] = "power-saver" if "power-saver" in held else ("performance" if "performance" in held else state["chosen"] or before)
    changed(conn, ["ActiveProfile", "ActiveProfileHolds"])


def on_call(conn, sender, path, iface, method, params, inv):
    if iface == PPD and method == "HoldProfile":
        profile, reason, app = params.unpack()
        if profile not in ("power-saver", "performance") or profile not in PROFILES:
            inv.return_dbus_error("org.freedesktop.UPower.PowerProfiles.Error", "cannot hold " + profile)
            return
        if not state["holds"]:
            state["chosen"] = state["active"]
        state["cookie"] += 1
        state["holds"][state["cookie"]] = (profile, reason, app)
        settle(conn)
        inv.return_value(GLib.Variant("(u)", (state["cookie"],)))
    elif iface == PPD and method == "ReleaseProfile":
        state["holds"].pop(params.unpack()[0], None)
        settle(conn)
        inv.return_value(None)
    elif iface == DEV and method == "EnableChargeThreshold" and path in DEVICES:
        if not DEVICES[path]["ChargeThresholdSupported"].unpack():
            inv.return_dbus_error("org.freedesktop.UPower.GeneralError", "setting the charge limits is not supported")
            return
        DEVICES[path]["ChargeThresholdEnabled"] = GLib.Variant("b", params.unpack()[0])
        conn.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                         GLib.Variant("(sa{sv}as)", (DEV, {"ChargeThresholdEnabled": DEVICES[path]["ChargeThresholdEnabled"]}, [])))
        inv.return_value(None)
    elif iface == UP and method == "EnumerateDevices":
        inv.return_value(GLib.Variant("(ao)", (list(DEVICES),)))
    elif iface == UP and method == "GetDisplayDevice":
        inv.return_value(GLib.Variant("(o)", (DISPLAY_PATH,)))
    else:
        inv.return_dbus_error("org.freedesktop.DBus.Error.UnknownMethod", method)


def on_get(conn, sender, path, iface, name):
    if iface == PPD:
        return ppd_props()[name]
    if iface == UP:
        return GLib.Variant("b", BATTERY)
    if path == DISPLAY_PATH:
        return DISPLAY[name]
    return DEVICES[path][name]


def on_set(conn, sender, path, iface, name, value):
    if iface == PPD and name == "ActiveProfile" and value.unpack() in PROFILES:
        # The real daemon: a profile picked by hand releases every hold.
        state["holds"].clear()
        state["active"] = state["chosen"] = value.unpack()
        changed(conn, ["ActiveProfile", "ActiveProfileHolds"])
        return True
    return False


def serve():
    info = Gio.DBusNodeInfo.new_for_xml(XML)
    conn = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    iface = {i.name: i for i in info.interfaces}
    conn.register_object(UP_PATH, iface[UP], on_call, on_get, on_set)
    conn.register_object(DISPLAY_PATH, iface[DEV], on_call, on_get, on_set)
    for path in DEVICES:
        conn.register_object(path, iface[DEV], on_call, on_get, on_set)
    names = [UP]
    if PROFILES:
        conn.register_object(PPD_PATH, iface[PPD], on_call, on_get, on_set)
        names.append(PPD)
    for name in names:
        conn.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                       GLib.Variant("(su)", (name, 4)), None, Gio.DBusCallFlags.NONE, -1, None)
    GLib.MainLoop().run()


def ping():
    conn = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    owner = conn.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner",
                           GLib.Variant("(s)", (UP,)), None, Gio.DBusCallFlags.NONE, -1, None)
    sys.exit(0 if owner.unpack()[0] else 1)


if __name__ == "__main__":
    {"serve": serve, "ping": ping}[sys.argv[1]]()
