# Bluetooth

Reference for `parts/bluetooth/` and `parts/bluetooth/drift-bt-agent`.

Bluetooth pairing that needs the user comes from Drift too: the bar runs `drift-bt-agent`, BlueZ's default pairing agent (`org.bluez.Agent1` at `/org/drift/BluetoothAgent`, capability `KeyboardDisplay`, so every kind of device gets the pairing it can do), through the kit's Bluetooth service (module `pairing`), and shows `parts/bluetooth/PairPrompt.qml` on the focused monitor: a code to type on a keyboard (the digits typed so far underlined), a code to compare with a phone, a PIN or a code to type here, a yes for a device that pairs from its side or wants a service.

## Settings

Cancel from BlueZ, a finished pairing and 60 s without an answer close it. A device answered for is marked trusted. Pairing is started from Quick Settings' Bluetooth page ("Pair new device": search, click) or Settings → Bluetooth, both through `Bluetooth.setSearching(on)` and `Bluetooth.pair(d)`.

The Settings page also has, per paired device, its name on this computer (BlueZ's `Alias`; empty: the device's own name), "Connect automatically when in range" (`Trusted`, kept by BlueZ in /var/lib/bluetooth, so it survives a reboot; the row's subtitle adds "auto-connect" when on; BlueZ never scans for a trusted device itself, the device reconnects when it wakes, so a Drift-side list would need a permanent scan and was not built; a device that refuses to re-pair on its own, such as some earbuds, needs `JustWorksRepairing = always` in /etc/bluetooth/main.conf, a system file Drift does not edit) and its battery (`Battery1`), and "Visible to other devices" (the adapter's `Discoverable`; BlueZ ends it after the adapter's timeout, the page ends it when it closes if it switched it on).

A search from the page ends after two minutes or when the page closes; stopping and hiding go to the default adapter even after the page let go of the service.

## Programs

One agent at a time: while `blueman-applet` or bluez-tools' `bt-agent` runs, `drift-bt-agent` does not register, says so in the bar's journal and in `drift doctor`, and takes over within 30 s once it is gone.

Blueman (`blueman-manager`, in the launcher as "Bluetooth Manager") is for file transfer.

It is optional (deps.json `optional`): `drift deps` lists it but never installs it, and the page's "More" row shows only where it is installed. It starts Blueman's applet, whose tray icon stays until logout, and that applet then answers pairing requests instead of Drift until logout.

## Tests

`drift test bluetooth` runs the agent against a fake BlueZ on a bus of its own.
