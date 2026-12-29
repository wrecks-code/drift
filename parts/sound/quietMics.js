.pragma library

// "While an app records" (drift · Sound), on plain objects so it is testable. A rule per app
// (`whileRecording`: [{ key, name, role }], the key as in kit/services/audio.js apps):
// - "leads": while it records, the microphones of the quiet apps are muted;
// - "quiet": goes silent meanwhile. Its stream is muted, not the microphone.
// QuietMics.qml (in the Drift bar) runs it.

var KEPT = 12;

function roleOf(rules, key) {
    const r = (rules || []).find(x => x.key === key);
    return r ? r.role : "";
}

// ours: the keys muted by this rule, kept in session.json: WirePlumber remembers an app's mute, so
// a call left while it was silent would start silent the next time. apps: [{ key, muted }], the
// apps recording now. Returns { ours, mute: [key], unmute: [key] }.
// A microphone muted by hand before is not ours: it stays muted afterwards.
function step(ours, apps, rules) {
    const led = apps.some(a => roleOf(rules, a.key) === "leads");
    let kept = (ours || []).slice();
    const mute = [], unmute = [];
    for (const a of apps) {
        if (led && roleOf(rules, a.key) === "quiet") {
            if (!a.muted) {
                mute.push(a.key);
                if (kept.indexOf(a.key) === -1)
                    kept.push(a.key);
            }
        } else if (a.muted && kept.indexOf(a.key) !== -1) {
            unmute.push(a.key);
        }
    }
    return { ours: kept, mute: mute, unmute: unmute };
}

// The apps the rule keeps silent right now: the quiet ones that record while a leading one does.
function silenced(apps, rules) {
    return apps.some(a => roleOf(rules, a.key) === "leads") ? apps.filter(a => roleOf(rules, a.key) === "quiet") : [];
}

// The keys still ours once the apps recording now had SETTLE_MS: an app that is back and not muted
// is done with. Not at once: a new stream shows unmuted for a moment before WirePlumber puts the
// mute it remembers back on it.
var SETTLE_MS = 2000;
function settled(ours, apps, rules) {
    if (apps.some(a => roleOf(rules, a.key) === "leads"))
        return ours;
    return ours.filter(k => !apps.some(a => a.key === k && !a.muted));
}

// The apps that recorded lately ([{ key, name }], newest first), so the page can offer one that is
// not recording right now.
function remember(known, apps) {
    const list = known || [];
    const fresh = apps.filter(a => !list.some(k => k.key === a.key)).map(a => ({ key: a.key, name: a.name }));
    return fresh.length ? fresh.concat(list).slice(0, KEPT) : list;
}

// The page's rows [{ key, name, role }]: the apps with a rule, then the others known, by name.
function rows(rules, known, apps) {
    const out = (rules || []).slice();
    const others = remember(known, apps).filter(k => !out.some(r => r.key === k.key));
    others.sort((a, b) => a.name.localeCompare(b.name));
    return out.concat(others.map(k => ({ key: k.key, name: k.name, role: "" })));
}

// The rules with this row's role, "" takes the app out.
function withRole(rules, row, role) {
    const list = rules || [];
    if (role === "")
        return list.filter(r => r.key !== row.key);
    const next = { key: row.key, name: row.name, role: role };
    return list.some(r => r.key === row.key) ? list.map(r => r.key === row.key ? next : r) : list.concat([next]);
}
