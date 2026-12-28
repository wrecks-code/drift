.pragma library
.import "../bar/clock.js" as Clock
.import "../bar/dates.js" as Dates
.import "../bar/duration.js" as Dur

// Notification rules (drift · Notifications' `rules`; Modelled on DankMaterialShell (MIT)'s rule shape):
// { enabled, field, pattern, matchType: exact|contains|regex, conditions: [{ field, pattern,
// matchType }], action: default|mute|ignore|popup_only|no_history, urgency, bypassDnd, expiresAt }.
// info: { appName, shownName, desktopEntry, summary, body }; a rule on the app takes the name it gives
// itself or the one the cards show (kit/qs AppLookup.shownName).

function expired(rule, now) {
    const at = rule && rule.expiresAt ? rule.expiresAt : 0;
    return at > 0 && (now === undefined ? Date.now() : now) > at;
}

// Every condition (the rule's own field included) must match; matching ignores case.
function matches(rule, info) {
    if (!rule || rule.enabled === false)
        return false;
    return [rule].concat(rule.conditions || []).every(c => {
        const pattern = String(c.pattern || "");
        if (!pattern.trim())
            return false;
        const type = String(c.matchType || "contains").toLowerCase();
        const of = info || {};
        return (c.field === "appName" ? [of.appName, of.shownName] : [of[c.field]]).some(v => {
            const value = String(v || "");
            if (type === "exact")
                return value.toLowerCase() === pattern.toLowerCase();
            if (type === "regex") {
                try {
                    return new RegExp(pattern, "i").test(value);
                } catch (e) {
                    return false;
                }
            }
            return value.toLowerCase().indexOf(pattern.toLowerCase()) !== -1;
        });
    });
}

const URGENCY = { low: 0, normal: 1, critical: 2 };

// What happens to one notification. urgency: 0 low, 1 normal, 2 critical.
function policy(rules, info, urgency, now) {
    const p = { drop: false, popup: true, center: true, history: true, bypassDnd: false, urgency: typeof urgency === "number" ? urgency : 1 };
    const list = rules || [];
    p.bypassDnd = list.some(r => r.bypassDnd === true && matches(r, info));
    if (list.some(r => String(r.action || "default").toLowerCase() === "mute" && !expired(r, now) && matches(r, info)))
        p.popup = false;
    const first = list.find(r => matches(r, info));
    if (first) {
        const action = String(first.action || "default").toLowerCase();
        if (action === "ignore")
            p.drop = true;
        else if (action === "popup_only") {
            p.center = false;
            p.history = false;
        } else if (action === "no_history")
            p.history = false;
        const u = URGENCY[String(first.urgency || "").toLowerCase()];
        if (u !== undefined)
            p.urgency = u;
    }
    return p;
}

// Do not disturb holds popups back, except critical ones (if allowed) and bypassing rules.
function showPopup(p, dnd, allowCritical) {
    if (p.drop || !p.popup)
        return false;
    return !dnd || p.bypassDnd || (allowCritical && p.urgency === 2);
}

// History kept to `max` entries and `maxAgeDays` (0 = no age limit), newest first.
function prune(history, max, maxAgeDays, now) {
    const t = now === undefined ? Date.now() : now;
    const limit = maxAgeDays > 0 ? maxAgeDays * 86400000 : Infinity;
    return (history || []).filter(n => t - (n.time || 0) <= limit).sort((a, b) => (b.time || 0) - (a.time || 0)).slice(0, max > 0 ? max : 100);
}

// ---- the notification server (surfaces/notifications/Notifs.qml, drift-notifications) ----

// How long a popup stays, in ms (0 = until closed). The app's own timeout (> 0) wins when
// `useApp`; otherwise `seconds` for its urgency ([low, normal, critical]).
function timeoutMs(seconds, urgency, appTimeout, useApp) {
    if (useApp && appTimeout > 0)
        return appTimeout;
    const s = seconds[urgency === 2 ? 2 : urgency === 0 ? 0 : 1];
    return Math.max(0, Math.round((Number(s) || 0) * 1000));
}

// A picture the notification carries, as a URL Image can load: "" for none. Quickshell hands
// the image-path hint in as image://icon/<path or name>; raw image data as image://qsimage/…,
// which only lives as long as the notification.
function imageUrl(image) {
    const s = String(image || "");
    if (s === "")
        return "";
    if (s.indexOf("image://icon/") === 0) {
        const rest = s.substring(13);
        return rest.indexOf("/") === 0 ? "file://" + rest : rest.indexOf("file://") === 0 ? rest : "";
    }
    if (s.indexOf("/") === 0)
        return "file://" + s;
    return s;
}

// The icon name in image://icon/<name> (an image-path hint that names a themed icon), else "".
function imageIconName(image) {
    const s = String(image || "");
    if (s.indexOf("image://icon/") !== 0)
        return "";
    const rest = s.substring(13);
    return rest.indexOf("/") === 0 || rest.indexOf("file://") === 0 ? "" : rest;
}

// An app icon: a path or file URL as a URL, else a themed icon name (resolved by the host).
function appIconUrl(icon) {
    const s = String(icon || "");
    if (s.indexOf("file://") === 0)
        return s;
    return s.indexOf("/") === 0 ? "file://" + s : "";
}

// Progress 0..100 from the "value" hint, -1 without one.
function progress(hints) {
    const v = hints ? hints.value : undefined;
    if (v === undefined || v === null || v === "")
        return -1;
    const n = Number(v);
    return isNaN(n) ? -1 : Math.max(0, Math.min(100, Math.round(n)));
}

// Notifications that replace each other without knowing their id (volume and brightness
// scripts): the tag both carry. "" without one.
function stackTag(hints) {
    const h = hints || {};
    return String(h["x-canonical-private-synchronous"] || h["x-dunst-stack-tag"] || "");
}

// Same app, same words: the second one only refreshes the first.
function sameAs(a, b) {
    return !!a && !!b && a.appName === b.appName && a.summary === b.summary && a.body === b.body;
}

// Actions as plain objects; "default" is what a click on the card does, not a button.
function actions(list) {
    return (list || []).map(a => ({ id: String(a.identifier), text: String(a.text || "") }));
}
function buttons(acts) {
    // "inline-reply" is the reply field's, not a button.
    return (acts || []).filter(a => a.id !== "default" && a.id !== "inline-reply" && a.text !== "");
}

// An app's notifications are grouped from this many on; fewer stay cards of their own.
var GROUP_FROM = 3;

// The list grouped by app (drift · Notifications → Group by app, off by default): rows
// [{ key, appName }] newest first, `open` the apps whose group is open ({ name: true }), `on` the
// setting. An app with GROUP_FROM or more entries: its newest leads the group where it stands, with
// `more` (how many of the app's others it stands for); the others follow it right away (`member`),
// `folded` while the group is closed: they stay rows so that opening and closing slides their
// height instead of adding and taking away rows. Every other entry, and every entry when
// off: as it is, in its place.
function grouped(rows, open, on) {
    const list = rows || [];
    const plain = r => ({ key: r.key, appName: r.appName || "", more: 0, open: false, member: false, folded: false });
    if (!on)
        return list.map(plain);
    const byApp = {};
    for (const r of list)
        if (r.appName)
            (byApp[r.appName] = byApp[r.appName] || []).push(r);
    const out = [];
    for (const r of list) {
        const g = r.appName ? byApp[r.appName] : null;
        if (!g || g.length < GROUP_FROM) {
            out.push(plain(r));
            continue;
        }
        if (g[0] !== r)
            continue;
        const isOpen = !!(open || {})[r.appName];
        out.push({ key: r.key, appName: r.appName, more: g.length - 1, open: isOpen, member: false, folded: false });
        for (let i = 1; i < g.length; i++)
            out.push({ key: g[i].key, appName: r.appName, more: 0, open: isOpen, member: true, folded: !isOpen });
    }
    return out;
}

// Over a fullscreen window: "never" holds every popup back (they wait in the list), "critical"
// lets critical ones through, "always" all of them.
function overFullscreen(mode, urgency) {
    return mode === "always" || (mode === "critical" && urgency === 2);
}

// Short age for the list: "now", "5 min", "14:02" today, "Mon 14:02" this week, else "3 Dec". The
// time in the format of `look` (kit/bar/clock.js: DriftSettings.timeLook), day and month names in its
// date language (kit/bar/dates.js).
function age(time, now, look) {
    const d = new Date(time), n = new Date(now);
    const mins = Math.floor((now - time) / 60000);
    if (mins < 1)
        return "now";
    if (mins < 60)
        return Dur.spoken(now - time, 1, "min");
    const hm = Clock.time(d, look);
    const day = x => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
    const days = Math.round((day(n) - day(d)) / 86400000);
    if (days === 0)
        return hm;
    if (days < 7)
        return Dates.text(d, "weekday", look) + " " + hm;
    return Dates.text(d, "day", look);
}

// Do not disturb "until tomorrow morning": the next 8:00 after `now`.
function nextMorning(now) {
    const d = new Date(now);
    const m = new Date(d.getFullYear(), d.getMonth(), d.getDate(), 8, 0, 0, 0);
    if (m.getTime() <= now)
        m.setDate(m.getDate() + 1);
    return m.getTime();
}

// What a history entry keeps on disk: no actions (nothing can answer them after a restart),
// pictures only as files.
function stored(e) {
    const img = String(e.image || "");
    return {
        key: e.key,
        time: e.time,
        appName: e.appName,
        appIcon: e.appIcon,
        summary: e.summary,
        body: e.body,
        urgency: e.urgency,
        image: img.indexOf("file://") === 0 ? img : "",
        read: !!e.read
    };
}

// The entries the history file keeps: only while "Keep the list after a restart" is on, never a
// critical one (an alarm, a one-time code) or one a rule keeps out of the history.
function onDisk(entries, keepAfterRestart) {
    if (!keepAfterRestart)
        return [];
    return (entries || []).filter(e => e.kept && e.urgency !== 2).map(stored);
}

// ---- body markup ----

// A link the card may open: http, https or mailto, else "".
function safeLink(url) {
    const s = String(url || "").trim();
    return /^(https?:\/\/|mailto:)[^\s]/i.test(s) && !/[\s"<>\u0000-\u001f]/.test(s) ? s : "";
}

const ENTITIES = { amp: "&", lt: "<", gt: ">", quot: "\"", apos: "'", nbsp: " " };
function decodeEntities(s) {
    return String(s).replace(/&(#x[0-9a-f]{1,6}|#[0-9]{1,7}|[a-z]+);/gi, (m, name) => {
        if (name[0] === "#") {
            const code = name[1] === "x" || name[1] === "X" ? parseInt(name.substring(2), 16) : parseInt(name.substring(1), 10);
            return code > 0 && code <= 0x10ffff ? String.fromCodePoint(code) : m;
        }
        const c = ENTITIES[name.toLowerCase()];
        return c === undefined ? m : c;
    });
}

// A notification body as Text.StyledText may show it. The spec's markup is b, i, u, a and img;
// StyledText also loads <img> (http and local files) and takes any link, so only b, i, u, a with
// an http, https or mailto href stay, and <br> becomes a line break. Every other tag shows as
// text, a link to another scheme as its words alone. Entities: the ones StyledText knows and
// numbers stay, any other & is escaped.
function markup(body) {
    const s = String(body || "");
    const tag = /^<(\/?)([a-z][a-z0-9]*)\b([^<>]*?)\/?\s*>/i;
    const entity = /^&(#x[0-9a-f]{1,6}|#[0-9]{1,7}|amp|lt|gt|quot|nbsp);/i;
    const open = [];   // the <a> tags opened: true for one kept
    let out = "";
    let i = 0;
    while (i < s.length) {
        const c = s[i];
        if (c === "<") {
            const m = s.substring(i).match(tag);
            const close = !!m && m[1] === "/";
            const name = m ? m[2].toLowerCase() : "";
            if (m && (name === "b" || name === "i" || name === "u")) {
                out += "<" + (close ? "/" : "") + name + ">";
            } else if (m && name === "br" && !close) {
                out += "<br>";
            } else if (m && name === "a" && close) {
                if (open.length > 0 && open.pop())
                    out += "</a>";
            } else if (m && name === "a") {
                const h = m[3].match(/\bhref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))/i);
                const href = h ? safeLink(decodeEntities(h[1] ?? h[2] ?? h[3] ?? "")) : "";
                open.push(href !== "");
                if (href !== "")
                    out += "<a href=\"" + href + "\">";
            } else {
                out += "&lt;";
                i++;
                continue;
            }
            i += m[0].length;
        } else if (c === ">") {
            out += "&gt;";
            i++;
        } else if (c === "&") {
            const m = s.substring(i).match(entity);
            out += m ? m[0] : "&amp;";
            i += m ? m[0].length : 1;
        } else {
            out += c;
            i++;
        }
    }
    for (const kept of open)
        if (kept)
            out += "</a>";
    return out;
}

// A rule in words for the settings page: "App is some-launcher, summary contains
// “Update ready” → no popup".
const FIELD_NAMES = { appName: "App", desktopEntry: "Desktop entry", summary: "Summary", body: "Text" };
const MATCH_NAMES = { exact: "is", contains: "contains", regex: "matches" };
const ACTION_NAMES = { default: "as usual", mute: "no popup", ignore: "dropped", popup_only: "popup only, not kept", no_history: "not kept in the history" };
function describe(rule) {
    const one = c => (FIELD_NAMES[c.field] || c.field) + " " + (MATCH_NAMES[String(c.matchType || "contains").toLowerCase()] || "contains") + " “" + c.pattern + "”";
    const parts = [rule].concat(rule.conditions || []).map(one);
    const first = parts[0];
    const all = [first].concat(parts.slice(1).map(p => p.charAt(0).toLowerCase() + p.slice(1))).join(", ");
    const action = ACTION_NAMES[String(rule.action || "default").toLowerCase()] || rule.action;
    const u = String(rule.urgency || "default").toLowerCase();
    return all + " → " + action + (u !== "default" && u !== "" ? ", as " + u : "") + (rule.bypassDnd ? ", even with do not disturb" : "");
}

// ---- between drift-notifications and the Drift bar (NotifHub, NotifLink) ----

// The socket the server process listens on: in the user's runtime dir, or `own`
// ($DRIFT_NOTIFICATIONS_SOCKET: every test sets one, so none reaches the desktop's).
function socketPath(runtimeDir, own) {
    return own || runtimeDir + "/drift-notifications.sock";
}

// What the bar gets of an entry in the list: what the card draws. A picture only as a file (raw
// picture data lives in the server process alone), buttons only while the app listens.
function shared(e) {
    return Object.assign(stored(e), {
        actions: e.live ? (e.actions || []) : [],
        canReply: !!e.live && !!e.canReply,
        replyHint: String(e.replyHint || ""),
        progress: e.progress === undefined ? -1 : e.progress,
        live: !!e.live
    });
}

// The steps that turn the keys `have` into `want` in a ListModel: ["remove", i], ["move", from,
// to], ["insert", i, key], applied in order. Rows that stay are moved, never re-created, so their
// delegates keep their state.
function reorder(have, want) {
    const cur = (have || []).slice();
    const keep = new Set(want);
    const ops = [];
    for (let i = cur.length - 1; i >= 0; i--) {
        if (!keep.has(cur[i])) {
            ops.push(["remove", i]);
            cur.splice(i, 1);
        }
    }
    for (let i = 0; i < want.length; i++) {
        if (cur[i] === want[i])
            continue;
        const j = cur.indexOf(want[i], i);
        if (j >= 0) {
            ops.push(["move", j, i]);
            cur.splice(j, 1);
            cur.splice(i, 0, want[i]);
        } else {
            ops.push(["insert", i, want[i]]);
            cur.splice(i, 0, want[i]);
        }
    }
    return ops;
}
