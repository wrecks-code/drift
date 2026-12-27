# Device Batteries

Reference for `parts/deviceBatteries/`.

The batteries of the devices around the computer. **Pill:** a controller while it is connected, every other device by `others` (by default only once it runs low); icon, level, a bolt while it charges. **Popout:** all of them. Quick Settings lists the same rows (its section "Device batteries").

## Settings

`others` (`low`, `always`, `never`), `lowPercent` (from when a device counts as low, in the pill, the lists and the warning), `lowAlert` (one notification per discharge, only while the widget is on the bar).

A device that only knows steps shows a word ("Normal", "Low"): UPower makes up a percentage for it (55 for "normal") and marks it as one to ignore.

## Programs

`drift-controller-battery` reads the ASUS ROG Raikiri II (0b05:1c92) through its 2.4 GHz dongle, which neither `xpad` nor UPower does. It runs only while such a dongle is plugged in: `Peripherals` (kit/services) watches `/dev/input/by-id`, so a machine without one starts nothing. It needs the right to open the dongle's hidraw node; without a udev rule it ends and says nothing:

```
KERNEL=="hidraw*", ATTRS{idVendor}=="0b05", ATTRS{idProduct}=="1c92", TAG+="uaccess"
```

It sends two questions, "connected" every 10 s and "battery" every 4 minutes while the controller is on, and no other command: the firmware updater uses the same report.

## Tests

`tests/unit/peripherals.test.mjs` (words, low, what the pill shows, one warning per discharge), `tests/unit/test_controller_battery.py` (the reader against a stand-in dongle on a socket), `drift test powerprofiles` (the service against a fake UPower).

## Decisions

- The dongle answers "connected" while the controller is off (measured: not connected, and `ff aa` to the battery question), so that question cannot keep it awake. Whether the battery question does is not measured; it is asked less often than the controller's 3 minutes to sleep, so it can sleep either way. The price: a level or a cable shows up to 4 minutes late.
