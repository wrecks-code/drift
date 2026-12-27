.pragma library

// The picture a monitor's workspace cards show: its own one while drift · Wallpaper is on
// "One per monitor" and session.json holds one for it, else the common picture, as drift-wallpaper
// does. `conn`: kit/qs/monitors.js `connected(...)` (its `key` is what session.json stores per
// monitor); `own(key)`: DriftSession.wallpaperOf; `name`: the monitor's connector name.
function wallpaperFor(perMonitor, own, common, conn, name) {
    const m = conn.find(c => c.name === name);
    const mine = perMonitor && m ? own(m.key) : "";
    return mine ? mine : common;
}
