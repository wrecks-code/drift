.pragma library

// The Drift greeter's words and lists, host-free: tests/unit/greeter.test.mjs.

// The people who can log in: /etc/passwd lines with a uid from 1000 (not nobody's 65534) and a
// shell that is one. [{ name, full, uid }], by uid.
var NO_SHELL = /(nologin|\/false|\/sync|\/shutdown|\/halt)$/;
function users(passwd) {
    return String(passwd || "").split("\n").map(l => l.split(":")).filter(f => f.length >= 7).map(f => ({
                name: f[0],
                full: (f[4] || "").split(",")[0],
                uid: parseInt(f[2], 10),
                shell: f[6].trim()
            })).filter(u => u.uid >= 1000 && u.uid < 60000 && u.shell !== "" && !NO_SHELL.test(u.shell)).sort((a, b) => a.uid - b.uid).map(u => ({
                name: u.name,
                full: u.full,
                uid: u.uid
            }));
}

// The name to show: the full name, else the login name.
function shown(user) {
    return user ? (user.full || user.name) : "";
}

// The sessions of `listing`: each file as "@@<path>" and then its text (the greeter's sh loop over
// /usr/local/share/wayland-sessions and /usr/share/wayland-sessions). [{ file, name, exec, desktop }],
// Drift's first, a file of the same name only once (the first folder wins), hidden ones left out.
function sessions(listing) {
    const out = [];
    const seen = {};
    let cur = null;
    const flush = () => {
        if (cur && cur.exec && cur.name && !cur.hidden && !seen[cur.file]) {
            seen[cur.file] = true;
            out.push({ file: cur.file, name: cur.name, exec: cur.exec, desktop: cur.desktop || cur.file.replace(/\.desktop$/, "") });
        }
    };
    let entry = false;
    for (const raw of String(listing || "").split("\n")) {
        const line = raw.trim();
        if (line.startsWith("@@")) {
            flush();
            cur = { file: line.slice(2).split("/").pop() };
            entry = false;
            continue;
        }
        if (!cur)
            continue;
        if (line.startsWith("[")) {
            entry = line === "[Desktop Entry]";
            continue;
        }
        if (!entry)
            continue;
        const i = line.indexOf("=");
        if (i < 0)
            continue;
        const key = line.slice(0, i).trim(), value = line.slice(i + 1).trim();
        if (key === "Name")
            cur.name = value;
        else if (key === "Exec")
            cur.exec = value;
        else if (key === "DesktopNames")
            cur.desktop = value.split(";")[0];
        else if ((key === "Hidden" || key === "NoDisplay") && value === "true")
            cur.hidden = true;
    }
    flush();
    const drift = out.filter(s => s.file === "hyprland-drift.desktop");
    return drift.concat(out.filter(s => s.file !== "hyprland-drift.desktop"));
}

// A desktop file's Exec as argv: quoted words kept together, field codes (%f, %U …) dropped.
function argv(exec) {
    const out = [];
    const re = /"((?:[^"\\]|\\.)*)"|(\S+)/g;
    let m;
    while ((m = re.exec(String(exec || ""))) !== null) {
        const word = m[1] !== undefined ? m[1].replace(/\\(.)/g, "$1") : m[2];
        if (!/^%[a-zA-Z]$/.test(word))
            out.push(word);
    }
    return out;
}

// What a session is started with besides its command.
function environment(session) {
    return ["XDG_SESSION_TYPE=wayland", "XDG_SESSION_DESKTOP=" + (session ? session.desktop : "")];
}

// The one to preselect: the remembered one while it is still there, else the first.
function pick(list, key, remembered) {
    const i = list.findIndex(x => x[key] === remembered);
    return i >= 0 ? i : 0;
}

// The next in a list, round.
function next(i, n) {
    return n > 0 ? (i + 1) % n : 0;
}

// The remembered state (state.json), {} when it is not there or not JSON.
function state(text) {
    try {
        const s = JSON.parse(text || "{}");
        return s && typeof s === "object" ? s : {};
    } catch (e) {
        return {};
    }
}

// What a failed login says: PAM's "authentication failure" texts are a wrong password, anything
// else greetd says is shown as it is.
function failure(text) {
    const t = String(text || "");
    if (t === "" || /auth(entication)?[ _](error|failure|err)|AUTH_ERR|authentication token|incorrect|wrong/i.test(t))
        return "Wrong password";
    return t;
}

// The power buttons: a press arms one, a second press within a few seconds runs it.
var POWER = [
    { id: "suspend", icon: "bedtime", text: "Suspend", again: "Press again to suspend" },
    { id: "reboot", icon: "restart_alt", text: "Restart", again: "Press again to restart" },
    { id: "poweroff", icon: "power_settings_new", text: "Power off", again: "Press again to power off" }
];
