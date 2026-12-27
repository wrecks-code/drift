.pragma library

// What the machine can be told to do, once: the power menu (surfaces/power) and the control
// centre's power page list these. `key` is the menu's shortcut.
// `needs`: only listed while that is there. `instant`: harmless, no holding. `onRelease`: from the
// keyboard it waits until the key is up, or the release would wake the machine again.
// `confirm`: never runs from a tap or an Enter: the power menu opens on it and asks for the hold
// (the launcher sends these there). `words`: extra names the launcher's search finds it by;
// `themeIcon`: the icon-theme name the launcher draws (it has no Material font). `closeFirst`: the
// power menu asks every window to close before it runs it (see closeTargets). `program`: the name a
// failure without a message gives, where `cmd` starts with sh. `inhibit`: the logind inhibitor that
// blocks it ("shutdown", "sleep"); the power menu says who holds one before the click.
// Lock is drift-lock (bin/): through logind while Screen & Sleep's hypridle runs, else hyprlock
// directly, so it locks with the idle part off too. Hibernate needs `hibernate`: logind's
// CanHibernate says "yes" (a resume swap is set up), see CAN_HIBERNATE.
var ACTIONS = [
    { id: "reboot", name: "Reboot", icon: "restart_alt", key: "R", cmd: ["systemctl", "reboot"], inhibit: "shutdown", confirm: true, themeIcon: "system-reboot", words: ["restart"] },
    { id: "logout", name: "Log out", icon: "logout", key: "X", cmd: ["hyprctl", "dispatch", "hl.dsp.exit()"], confirm: true, closeFirst: true, themeIcon: "system-log-out", words: ["logout", "exit hyprland"] },
    { id: "poweroff", name: "Power off", icon: "power_settings_new", key: "P", cmd: ["systemctl", "poweroff"], inhibit: "shutdown", confirm: true, themeIcon: "system-shutdown", words: ["poweroff", "shutdown", "shut down"] },
    { id: "lock", name: "Lock", icon: "lock", key: "L", cmd: ["sh", "-c", "exec \"$HOME/.local/bin/drift-lock\""], program: "drift-lock", needs: "hyprlock", instant: true, themeIcon: "system-lock-screen", words: ["sperren"] },
    { id: "suspend", name: "Suspend", icon: "bedtime", key: "S", cmd: ["systemctl", "suspend"], inhibit: "sleep", onRelease: true, themeIcon: "system-suspend", words: ["sleep", "standby"] },
    { id: "hibernate", name: "Hibernate", icon: "ac_unit", key: "H", cmd: ["systemctl", "hibernate"], inhibit: "sleep", onRelease: true, needs: "hibernate", themeIcon: "system-hibernate", words: ["sleep", "standby", "suspend to disk"] }
];

// Asks logind whether the machine can hibernate: `s "yes"` when a resume swap is set up.
var CAN_HIBERNATE = ["busctl", "--system", "--json=short", "call", "org.freedesktop.login1", "/org/freedesktop/login1",
    "org.freedesktop.login1.Manager", "CanHibernate"];

// Whether CAN_HIBERNATE's answer allows it.
function canHibernate(json) {
    try {
        return JSON.parse(json).data[0] === "yes";
    } catch (e) {
        return false;
    }
}

// `have`: { hyprlock: bool, hibernate: bool }.
function list(have) {
    return ACTIONS.filter(a => !a.needs || !!have[a.needs]);
}

// The words a search matches an action by: its name and its extra words.
function names(a) {
    return [a.name.toLowerCase()].concat(a.words ?? []);
}

// The name of the global shortcut that opens the power menu on `monitor` with `a` picked
// (surfaces/power listens under the app id `driftpower`).
function selectShortcut(a, monitor) {
    return "select-" + a.id + "-" + monitor;
}

// What the launcher does with Enter on `a`: "menu" (open the power menu on it, the hold confirms)
// or "run" (lock and suspend start at once).
function launcherRoute(a) {
    return a.confirm ? "menu" : "run";
}

// The power key (XF86PowerOff, hypr/drift/binds.lua) opens the menu only while logind leaves the key
// alone: the power menu holds this inhibitor for as long as it runs, so with the menu stopped (or
// switched off, or another desktop) a short press is logind's again.
var POWER_KEY_INHIBITOR = ["systemd-inhibit", "--what=handle-power-key", "--who=Drift",
    "--why=Drift's power menu handles the power key", "--mode=block", "sleep", "infinity"];

// The inhibitors logind holds right now (what, who, why, mode, uid, pid), as JSON.
var INHIBITORS = ["busctl", "--system", "--json=short", "call", "org.freedesktop.login1", "/org/freedesktop/login1",
    "org.freedesktop.login1.Manager", "ListInhibitors"];

// "Who (why)", as the menu and a refusal name a blocker.
function blockerName(who, why) {
    return why ? who + " (" + why + ")" : who;
}

// What blocks each kind of action, from INHIBITORS' answer: { shutdown: ["Updates (installing)"],
// sleep: [] }. Only locks in "block" mode count ("delay" only holds it up a moment), and none of
// Drift's own (the power key, the lid: they never block an action).
function blockers(json) {
    const found = { shutdown: [], sleep: [] };
    let rows = [];
    try {
        rows = JSON.parse(json).data[0];
    } catch (e) {
        return found;
    }
    for (const r of Array.isArray(rows) ? rows : []) {
        if (!Array.isArray(r) || r[3] !== "block" || r[1] === "Drift")
            continue;
        for (const what of String(r[0]).split(":")) {
            const name = blockerName(r[1], r[2]);
            if (found[what] && !found[what].includes(name))
                found[what].push(name);
        }
    }
    return found;
}

// Who blocks `a` (blockers' map): [] when nothing does.
function blockedBy(a, found) {
    return (a && a.inhibit && found && found[a.inhibit]) || [];
}

// The command for `a`; `anyway`: past the inhibitors (logind still asks for the password where its
// policy wants one).
function command(a, anyway) {
    return anyway && a.inhibit ? a.cmd.concat(["--check-inhibitors=no"]) : a.cmd;
}

// The windows a log out asks to close, from `hyprctl -j clients`: every one with an address,
// on any workspace (the special ones too). [{ address, name }]; `name` is what the list shows.
function closeTargets(clients) {
    return (Array.isArray(clients) ? clients : []).filter(c => /^0x[0-9a-f]+$/i.test(c?.address ?? "")).map(c => ({
                address: c.address,
                name: String(c.title || c.class || c.initialClass || "A window").trim() || "A window"
            }));
}

// One command that sends each window the close request its own close button sends. First "Bring back
// open apps" is told (hypr/drift/pickup.lua): what closes now was open.
function closeCommand(targets) {
    return ["sh", "-c", 'hyprctl eval "if drift and drift.pick_up_hold then drift.pick_up_hold() end" >/dev/null; for a; do hyprctl dispatch "hl.dsp.window.close({ window = \\"address:$a\\" })" >/dev/null; done', "sh"].concat(targets.map(t => t.address));
}

// "Firefox, Terminal and 2 more": the windows still open, short enough for one line.
function stillOpenLine(targets, most) {
    const names = targets.map(t => t.name);
    const n = most ?? 3;
    if (names.length <= n)
        return names.length < 2 ? (names[0] ?? "") : names.slice(0, -1).join(", ") + " and " + names[names.length - 1];
    return names.slice(0, n).join(", ") + " and " + (names.length - n) + " more";
}

// What a failed action says, from its exit code and what the command wrote (systemctl, loginctl,
// hyprctl): { title, body }, in plain words. logind names what blocks it; polkit only says no.
function failure(a, code, text) {
    const title = "Could not " + a.name.toLowerCase();
    const out = String(text ?? "");
    const blockers = [];
    const inhibited = /inhibited by "([^"]*)"(?: \([^)]*\))?, reason is "([^"]*)"/g;
    let m;
    while ((m = inhibited.exec(out)) !== null)
        blockers.push(blockerName(m[1], m[2]));
    if (blockers.length > 0)
        return { title: title, body: "Blocked by " + blockers.join(", ") + "." };
    if (/logged in/i.test(out) && /access denied|not authori[sz]ed|authentication/i.test(out))
        return { title: title, body: "Another user is logged in, and the system did not allow it." };
    if (/access denied|not authori[sz]ed|authentication (is )?required|permission denied/i.test(out))
        return { title: title, body: "Not allowed: the system's policy (polkit) refused it." };
    const line = out.split("\n").map(l => l.trim()).find(l => l !== "");
    if (line)
        return { title: title, body: line.replace(/^(Call to \w+ failed|Failed to [^:]+):\s*/, "").replace(/^./, c => c.toUpperCase()) };
    return { title: title, body: (a.program ?? a.cmd[0]) + " stopped with code " + code + "." };
}
