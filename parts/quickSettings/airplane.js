.pragma library

// drift · Quick Settings: airplane mode. Turns Wi-Fi and Bluetooth off together and
// remembers which were on, so switching it off brings back exactly those. `radios` is
// { wifi, bluetooth, setWifi(on), setBluetooth(on) } (the services, or fakes in the tests);
// `saved` is what the state file holds: { on, wifi, bluetooth }.

// On only while both radios are still off: a radio switched on by hand ends it.
function active(saved, radios) {
    return !!saved?.on && !radios.wifi && !radios.bluetooth;
}

// Switches it and returns the new `saved`.
function toggle(saved, radios) {
    if (active(saved, radios)) {
        if (saved.wifi)
            radios.setWifi(true);
        if (saved.bluetooth)
            radios.setBluetooth(true);
        return { on: false, wifi: false, bluetooth: false };
    }
    const was = { on: true, wifi: !!radios.wifi, bluetooth: !!radios.bluetooth };
    if (was.wifi)
        radios.setWifi(false);
    if (was.bluetooth)
        radios.setBluetooth(false);
    return was;
}
