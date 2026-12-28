import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.notifications
import "parts/power" as K
import "kit/services" as KS
import "barcard" as BarCard
import "kit/qs/bar-geometry.js" as Geo
import "kit/qs/scale.js" as S
import "parts/notifications" as PN
import "parts/notificationBell/defaults.js" as BellD

// Headless test: drift-notifications (surfaces/notifications: server, popups, NotifHub) and the
// Drift bar's side of it (surfaces/bar/notifications: NotifLink, the list), without their windows,
// talking over a socket of the test's own ($DRIFT_NOTIFICATIONS_SOCKET). `drift test` runs it inside its own D-Bus
// session (dbus-run-session), so it owns org.freedesktop.Notifications there and nothing reaches
// the desktop's bus; notifications come from busctl like any app's. pw-play, wl-paste and hyprctl
// are stand-ins on PATH (calls.log).
ShellRoot {

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 30000
    }
    Item {
        id: t
        property var ids: ({})
        property int clearedFrom: 0
        property real heightAt5: 0
        property int closedAtClear: 0
        // The stand-in's fullscreen file made or removed (touch/rm done): only then may the next one come.
        property bool fsOn: false
        property bool fsOff: false
        // A NotificationClosed for this id seen on the bus (busctl monitor's JSON lines).
        function closedOnBus(id) {
            return id !== undefined && signals.seen.split("\n").some(l => l.includes("NotificationClosed") && new RegExp("\\[" + id + ",").test(l));
        }
        // The bar's side starts as the bar does: at once (a singleton is made when first used).
        readonly property bool linked: NotifLink.connected
        readonly property string home: Quickshell.env("HOME")
        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        // ---- talking to the server as an app does ----

        readonly property var bus: ["busctl", "--user", "call", "--", "org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications"]
        Component {
            id: procComp
            Process {
                property var done: null
                stdout: StdioCollector {
                    id: out
                }
                onExited: code => {
                    if (done)
                        done(out.text, code);
                    destroy();
                }
            }
        }
        function sh(args, done) {
            const p = procComp.createObject(t, { command: args, done: done ?? null });
            p.running = true;
        }
        // opts: { id (name to keep the returned id under), replaces (name), icon, actions: [[id, text]],
        // hints: [[key, type, value]], expire }
        function notify(app, summary, body, opts) {
            const o = opts || {};
            const acts = o.actions || [];
            const hints = o.hints || [];
            const args = bus.concat(["Notify", "susssasa{sv}i", app, String(o.replaces ? ids[o.replaces] : 0), o.icon || "", summary, body, String(acts.length * 2)]).concat([].concat(...acts)).concat([String(hints.length)]).concat([].concat(...hints).map(String)).concat([String(o.expire ?? -1)]);
            sh(args, text => {
                const m = String(text).match(/u (\d+)/);
                if (o.id)
                    t.ids[o.id] = m ? Number(m[1]) : -1;
            });
        }
        function find(summary) {
            return Object.values(Notifs.byKey).find(e => e.summary === summary) ?? null;
        }
        function inList(summary) {
            return Notifs.entries(Notifs.list).some(e => e.summary === summary);
        }
        function shown() {
            return Notifs.entries(Notifs.popups).filter(e => e.popupShown).map(e => e.summary);
        }
        // Files the server and the stand-ins write, read with cat (a FileView reload can hand back
        // what it read before): refresh() in one step, check in the next.
        property string calls: ""
        property string history: ""
        property string stateText: ""
        property string modes: ""
        property string pics: ""
        // A condition on what refresh() reads: read it again every 250 ms while waiting.
        function fresh(cond) {
            let last = 0;
            return () => {
                if (Date.now() - last >= 250) {
                    last = Date.now();
                    refresh();
                }
                return cond();
            };
        }
        function refresh() {
            sh(["stat", "-c", "%a", home + "/.local/state/drift/notifications", home + "/.local/state/drift/notifications/history.json", home + "/.cache/drift/notifications"], text => t.modes = text.trim().split("\n").join(" "));
            sh(["cat", home + "/calls.log"], text => t.calls = text);
            sh(["sh", "-c", 'cd "$1" && ls *.png | xargs', "sh", home + "/.cache/drift/notifications"], text => t.pics = text.trim());
            sh(["cat", home + "/.local/state/drift/notifications/history.json"], text => t.history = text);
            sh(["cat", home + "/.local/state/drift/notifications/state.json"], text => t.stateText = text);
        }
        function saved() {
            try {
                return JSON.parse(history);
            } catch (e) {
                return null;
            }
        }

        // The bar reloading as the hub goes away (reload.qml, a Quickshell of its own): its log.
        property string reloadLog: ""
        property bool reloadDone: false
        function reloadBar() {
            const r = home + "/reload";
            const script = 'set -e; repo=$(readlink -f "$1/notifications")/../../..; mkdir -p "$2"; for f in "$1"/*; do [ "$(basename "$f")" = shell.qml ] || ln -sfn "$(readlink -f "$f")" "$2/$(basename "$f")"; done; cp "$repo/tests/qml/notify/reload.qml" "$2/shell.qml"; '
                + 'DRIFT_RELOAD_DIR="$2" DRIFT_NOTIFICATIONS_SOCKET="$2/hub.sock" qs -p "$2" 2>&1';
            sh(["sh", "-c", script, "sh", Quickshell.shellDir, r], text => { t.reloadLog = text; t.reloadDone = true; });
        }

        // The signals the server sends the apps.
        Process {
            id: signals
            running: true
            command: ["busctl", "--user", "monitor", "--json=short", "--match=type='signal',interface='org.freedesktop.Notifications'"]
            stdout: SplitParser {
                onRead: line => signals.seen += line + "\n"
            }
            property string seen: ""
        }

        NotifServer {}
        NotifHub {}

        // The battery warnings, judging a faked battery (no UPower): see power.js alertStep.
        K.BatteryAlerts {
            id: battery
            source: ({ available: true, level: 50, charging: false, pluggedIn: false, low: false })
            // busctl as in notify() below (a bare CI container may lack notify-send).
            command: m => t.bus.concat(["Notify", "susssasa{sv}i", "Drift", "0", m.icon, m.summary, m.body, "0", "1", "urgency", "y", m.urgency === "critical" ? "2" : "1", "-1"])
        }
        function fakeBattery(level, pluggedIn) {
            battery.source = { available: true, level: level, charging: false, pluggedIn: pluggedIn === true, low: false };
        }

        // The popups and the list, drawn without windows: every popup, and each monitor's copies.
        NotifStack {
            id: stack
        }
        NotifStack {
            id: stack1
            screen: "DP-1"
        }
        NotifStack {
            id: stack2
            screen: "DP-2"
        }
        // A popup's copy in a monitor's stack (drawn: in or leaving), and its card.
        function copy(st, summary) {
            return Array.from(st.children).find(c => c.entry?.summary === summary && c.present) ?? null;
        }
        function named(item, name) {
            for (const c of item.children) {
                if (c.objectName === name)
                    return c;
                const f = named(c, name);
                if (f)
                    return f;
            }
            return null;
        }
        function cardOf(d) {
            return d ? Array.from(d.children).find(c => c.closeRequested !== undefined) ?? null : null;
        }
        // drift · Notifications as the settings app writes it (everything reads the file live).
        // `stores`: other pages' values written with it (the bar's, drift · Windows').
        function setConf(extra, stores) {
            const conf = Object.assign({ timeoutNormalSeconds: 2, rules: [{ enabled: true, field: "appName", pattern: "some-launcher", matchType: "exact", action: "mute" }], cardStyle: "message", size: "large", groupApps: false }, extra);
            sh(["sh", "-c", 'printf "%s" "$2" > "$1.tmp" && mv "$1.tmp" "$1"', "sh", home + "/.config/drift/settings.json", JSON.stringify(Object.assign({ "$version": 1, driftNotifications: conf }, stores ?? {}))]);
        }
        property real heldLeft: 0
        property real heldShare: 0
        QtObject {
            id: fakeStrip
            property int closed: 0
            function closePopout() {
                closed++;
            }
            function openSettings(id) {}
        }
        FloatingWindow {
            id: shotWin
            implicitWidth: 420
            implicitHeight: 760
            color: "#202020"
            visible: false
            BarCard.PopoutCard {
                id: shotCard
                spec: ({ title: "Notifications", width: 420, content: null, actions: [{ icon: "clear_all", text: "Clear all", run: () => NotifLink.clearAll() }] })
            }
        }
        Component {
            id: shotComp
            NotifCentre {
                strip: fakeStrip
                shownAtOnce: BellD.defaults.listShown
            }
        }
        // A list row and a popup, drawn alone, for the age and the cross.
        Component {
            id: ageCardComp
            PN.NotifCard {
                width: 388
                entry: PN.NotifEntry {
                    time: Date.now() - 2 * 3600000
                    appName: "Chat"
                    summary: "Two hours ago"
                }
            }
        }
        function ageAndCross(style, size, inList) {
            const c = ageCardComp.createObject(t, { cardStyle: style, s: S.step(size), inList: inList });
            // The card has a corner in the app line and one by the summary; the style shows one.
            const shown = name => {
                const all = [];
                const walk = item => { for (const k of item.children) { if (k.objectName === name) all.push(k); walk(k); } };
                walk(c);
                return all.find(k => k.parent.parent.visible) ?? null;
            };
            const age = shown("notificationAge"), cross = shown("notificationClose");
            const r = { age: !!age && age.visible && age.text !== "", cross: !!cross && cross.visible, apart: !!age && !!cross && age.mapToItem(c, age.width, 0).x <= cross.mapToItem(c, 0, 0).x };
            c.destroy();
            return r;
        }
        Loader {
            id: centre
            width: 388
            active: false
            sourceComponent: NotifCentre {
                strip: fakeStrip
                shownAtOnce: BellD.defaults.listShown
            }
        }

        // Closing in the list with groups on. Three apps' groups, the last one open, drawn in a
        // window (offscreen: the list lays its rows out only there); each close is watched frame by
        // frame: no two rows on top of each other, and in the end the list as tall as its rows.
        Item {
            id: closing
            property bool watching: false
            property int frames: 0
            property var overlaps: []
            readonly property var view: closeWin.list
            function rows() {
                return view ? Array.from(view.contentItem.children).filter(c => c.key !== undefined && c.visible && c.height > 0.5).sort((a, b) => a.y - b.y) : [];
            }
            // Nothing moving: no row growing, folding or leaving.
            function settled() {
                return !!view && Array.from(view.contentItem.children).every(c => c.key === undefined || ((c.share === 0 || c.share === 1) && c.stay === 1 && c.arrive === 1));
            }
            function keyOf(summary) {
                return NotifLink.entries(NotifLink.list).find(e => e.summary === summary)?.key ?? "";
            }
            // One after the other, so the groups stand in the order sent (the newest on top).
            function sendAll(list) {
                if (list.length === 0)
                    return;
                const n = list[0];
                t.sh(t.bus.concat(["Notify", "susssasa{sv}i", n[0], "0", "", n[1], "body", "0", "0", "-1"]), () => closing.sendAll(list.slice(1)));
            }
            function close(summaries) {
                const keys = summaries.map(keyOf);
                overlaps = [];
                frames = 0;
                watching = true;
                for (const k of keys)
                    NotifLink.remove(k);
                return keys;
            }
            function gone(summaries) {
                return () => frames > 2 && summaries.every(x => !t.inList(x)) && settled();
            }
            function verify(what) {
                watching = false;
                const r = rows();
                const sum = r.reduce((a, c) => a + c.height, 0);
                const last = r[r.length - 1];
                t.check("closed " + what + ": no row over another while it leaves", overlaps.length === 0, overlaps.slice(0, 4));
                t.check("closed " + what + ": the list as tall as its rows, the last one at the bottom", !!last && Math.abs(view.height - sum) < 1 && Math.abs(last.y + last.height - sum) < 1, [view.height, sum, last ? last.y + last.height : -1]);
            }
            FrameAnimation {
                running: closing.watching
                onTriggered: {
                    closing.frames++;
                    // As the frame is drawn: a card's new height is laid out at the list's polish,
                    // which can come after this tick.
                    closing.view?.forceLayout();
                    const r = closing.rows();
                    for (let i = 1; i < r.length; i++)
                        if (r[i].y < r[i - 1].y + r[i - 1].height - 1)
                            closing.overlaps.push(closing.frames + ": " + r[i].entry?.summary + " over " + r[i - 1].entry?.summary);
                }
            }
            function steps() {
                const sent = [["Gamma", "Gamma 4"], ["Gamma", "Gamma 3"], ["Gamma", "Gamma 2"], ["Gamma", "Gamma 1"], ["Gamma", "Gamma 0"], ["Beta", "Beta 3"], ["Beta", "Beta 2"], ["Beta", "Beta 1"], ["Beta", "Beta 0"], ["Alpha", "Alpha 2"], ["Alpha", "Alpha 1"], ["Alpha", "Alpha 0"]];
                return [[() => true, () => {
                        t.setConf({ groupApps: true });
                        NotifLink.clearAll();
                    }], [() => NotifLink.grouping && NotifLink.list.count === 0, () => {
                        closing.sendAll(sent);
                    }], [() => NotifLink.shown.count === sent.length && t.inList("Alpha 0"), () => {
                        NotifLink.toggleGroup("Gamma");
                        closeWin.visible = true;
                    }], [() => closing.view?.count === sent.length && closing.settled(), () => {
                        closing.close(["Beta 0"]);
                    }], [closing.gone(["Beta 0"]), () => {
                        closing.verify("the newest of a closed group");
                        closing.close(["Gamma 2"]);
                    }], [closing.gone(["Gamma 2"]), () => {
                        closing.verify("one inside an open group");
                        closing.close(["Beta 1", "Beta 2", "Beta 3"]);
                    }], [closing.gone(["Beta 1", "Beta 2", "Beta 3"]), () => {
                        closing.verify("the whole group in the middle");
                        closing.close(["Gamma 0"]);
                    }], [closing.gone(["Gamma 0"]), () => {
                        closing.verify("the newest of an open group");
                        closeWin.visible = false;
                    }]];
            }
        }
        FloatingWindow {
            id: closeWin
            readonly property var list: closeList.item?.list ?? null
            implicitWidth: 420
            implicitHeight: 1600
            visible: false
            Loader {
                id: closeList
                width: 388
                active: closeWin.visible
                sourceComponent: NotifCentre {
                    strip: fakeStrip
                    shownAtOnce: 20
                }
            }
        }

        Component.onCompleted: run.steps([[t.fresh(() => t.pics === "old-1.png"), () => {
                        t.check("pictures: after the start only the restored entry's is left", t.pics === "old-1.png", t.pics);
                    }], [() => Notifs.list.count === 1 && t.inList("Kept from yesterday") && !t.inList("Too old"), () => {
                        t.check("history: read back from disk, the entry older than 7 days left out", Notifs.list.count === 1 && t.inList("Kept from yesterday") && !t.inList("Too old"), Notifs.list.count);
                        t.check("history: read entries stay read, nothing unread", Notifs.unread === 0, Notifs.unread);
                        t.check("settings: 2 s for normal popups (drift · Notifications)", Notifs.conf.timeoutNormalSeconds === 2 && Notifs.conf.rules.length === 1);
                        t.check("settings: the popups' style and size (380 px at Large, 1.2)", stack.cardStyle === "message" && stack.cardWidth === 456, [stack.cardStyle, stack.cardWidth]);
                        t.check("geometry: the popups start where the Normal bar's popouts do (44 px strip, 12 px above and below it), 12 px from the right edge", Config.top("DP-1") === 67 && Config.top("DP-2") === 67 && Config.gap === 12, [Config.top("DP-1"), Config.top("DP-2"), Config.gap]);
                        t.sh(t.bus.concat(["GetCapabilities"]), text => t.check("server: actions, body markup, persistence", ["actions", "body-markup", "persistence"].every(c => String(text).includes('"' + c + '"')), text));
                        t.notify("Mail", "Hello", "<b>Hi</b> there", {
                            id: "mail",
                            icon: "/usr/share/icons/nothing.png",
                            actions: [["default", "Open"], ["reply", "Reply"]],
                            hints: [["value", "i", 40]]
                        });
                    }], [() => !!t.find("Hello") && t.inList("Hello") && t.shown().join() === "Hello" && NotifLink.connected && NotifLink.unread === 1 && NotifLink.list.count === 2, () => {
                        const e = t.find("Hello");
                        t.check("a notification lands in the list and pops up", !!e && t.inList("Hello") && t.shown().join() === "Hello", t.shown());
                        t.check("its text, progress, buttons (the default action is a click, not a button)", e.body === "<b>Hi</b> there" && e.progress === 40 && e.hasDefault && e.actions.length === 2 && e.appIcon === "file:///usr/share/icons/nothing.png", JSON.stringify([e.body, e.progress, e.actions, e.appIcon]));
                        t.check("its popup stays for the normal time", e.timeoutMs === 2000, e.timeoutMs);
                        t.check("show on the focused monitor (the default): on DP-1 only", JSON.stringify(e.screens) === '["DP-1"]' && !!t.copy(stack1, "Hello") && !t.copy(stack2, "Hello"), JSON.stringify(e.screens));
                        const d = t.copy(stack1, "Hello");
                        t.check("time left: a share that runs out with the popup's time", d.share > 0 && d.share < 1 && t.cardOf(d).timeLeft === d.share, d.share);
                        t.check("time left as water (the default; its wave rolls in a shown window: popups.qml)", t.cardOf(d).timeLeftStyle === "water", t.cardOf(d).timeLeftStyle);
                        t.check("unread: the bell has one", Notifs.unread === 1 && NotifLink.unread === 1, [Notifs.unread, NotifLink.unread]);
                        const l = NotifLink.entries(NotifLink.list)[0];
                        t.check("bar: connected to drift-notifications, the history in its list", NotifLink.connected && NotifLink.list.count === 2 && NotifLink.entries(NotifLink.list)[1].summary === "Kept from yesterday", [NotifLink.connected, NotifLink.list.count]);
                        t.check("bar: the new one on top of its list, live, with its buttons and progress", l?.summary === "Hello" && l.live && l.hasDefault && l.actions.length === 2 && l.progress === 40 && !l.read, JSON.stringify([l?.summary, l?.live, l?.actions, l?.progress]));
                        t.notify("Mail", "Hello again", "Still there", { replaces: "mail", hints: [["value", "i", 70]] });
                        t.refresh();
                    }], [t.fresh(() => t.calls.includes("pw-play --media-role=Notification --properties={ state.restore-props = false } --volume=1.000000 /usr/share/sounds/freedesktop/stereo/message.oga") && !!t.find("Hello again") && !t.find("Hello") && t.find("Hello again").progress === 70 && Array.from(stack.children).some(c => c.entry?.summary === "Hello again" && c.height > 60)), () => {
                        t.check("sound: the freedesktop message sound, through pw-play as a system sound", t.calls.includes("pw-play --media-role=Notification --properties={ state.restore-props = false } --volume=1.000000 /usr/share/sounds/freedesktop/stereo/message.oga"), t.calls);
                        const e = t.find("Hello again");
                        t.check("replaced by id: the same entry, updated in place", !!e && !t.find("Hello") && e.progress === 70 && Notifs.list.count === 2, Notifs.list.count);
                        t.check("replaced: still one popup", t.shown().join() === "Hello again", t.shown());
                        // (A Column only lays out inside a window: the delegate's own height is what counts here.)
                        t.check("the popup is drawn in the stack, its card full height once in", Array.from(stack.children).some(c => c.entry?.summary === "Hello again" && c.height > 60), Array.from(stack.children).map(c => c.height).join());
                        t.refresh();
                    }], [t.fresh(() => t.shown().length === 0 && Notifs.popups.count === 0), () => {
                        t.check("replaced: no second sound", t.calls.split("pw-play").length === 2, t.calls);
                        t.check("the popup leaves after its time; the notification stays in the list, unread", t.shown().length === 0 && Notifs.popups.count === 0 && t.inList("Hello again") && Notifs.unread === 1, [t.shown(), Notifs.popups.count, Notifs.unread]);
                        t.notify("some-launcher", "Update ready", "Restart to finish", { id: "launcher" });
                    }], [() => t.inList("Update ready"), () => {
                        t.check("rule (a mute for one app): no popup, kept in the list", t.shown().length === 0 && t.inList("Update ready"), t.shown());
                        Notifs.setDnd(true);
                        t.notify("Chat", "Quiet please", "", {});
                        t.notify("Alarm", "Disk failing", "", { hints: [["urgency", "y", 2]] });
                    }], [() => t.inList("Quiet please") && t.shown().includes("Disk failing") && !!t.copy(stack, "Disk failing") && NotifLink.dnd && NotifLink.dndStatus === "On", () => {
                        t.check("do not disturb: a normal one waits in the list", t.inList("Quiet please") && !t.shown().includes("Quiet please"), t.shown());
                        t.check("do not disturb: a critical one still shows", t.shown().includes("Disk failing"), t.shown());
                        t.check("bar: do not disturb on (the bell, Quick Settings)", NotifLink.dnd && NotifLink.dndActive && NotifLink.dndStatus === "On", [NotifLink.dnd, NotifLink.dndStatus]);
                        t.check("critical: stays until closed", t.find("Disk failing").timeoutMs === 0 && t.find("Disk failing").urgency === 2);
                        const crit = t.copy(stack, "Disk failing");
                        t.check("time left: no bar on a popup that stays until closed", !!crit && crit.share === -1 && t.cardOf(crit).timeLeft === -1, crit?.share);
                        t.refresh();
                    }], [t.fresh(() => t.calls.includes("message-new-instant.oga") && t.stateText.includes('"dnd":true')), () => {
                        t.check("sounds: none for the muted one or the one do not disturb held back, the critical sound for the critical one", t.calls.split("pw-play").length === 3 && t.calls.includes("message-new-instant.oga"), t.calls);
                        t.check("do not disturb is kept on disk", t.stateText.includes('"dnd":true'), t.stateText);
                        Notifs.hide(t.find("Disk failing").key, true);
                        Notifs.setDnd(false);
                        t.check("do not disturb off: what it held back stays in the list", !t.shown().includes("Quiet please"));
                        // A monitor capture past its 1.5 s, as Privacy sets it from screencastv2.
                        KS.Privacy.hyprCast = true;
                    }], [() => Notifs.dndActive && !Notifs.dnd && NotifLink.sharing && NotifLink.dndActive && NotifLink.dndStatus === "While sharing the screen", () => {
                        t.check("sharing the screen: held back, the bar's list says so", Notifs.dndActive && !Notifs.dnd && NotifLink.sharing && NotifLink.dndActive && NotifLink.dndStatus === "While sharing the screen", [Notifs.dndActive, NotifLink.sharing, NotifLink.dndStatus]);
                        NotifLink.toggleDnd();
                    }], [() => !Notifs.dnd && !Notifs.dndActive && !NotifLink.sharing && !NotifLink.dndActive && NotifLink.dndStatus === "Off", () => {
                        t.check("the toggle while sharing holds them back turns it off, not the real one on", !Notifs.dnd && !Notifs.dndActive && !NotifLink.sharing && !NotifLink.dndActive && NotifLink.dndStatus === "Off", [Notifs.dnd, Notifs.dndActive, NotifLink.dndStatus]);
                        KS.Privacy.hyprCast = false;
                    }], [300, () => {
                        KS.Privacy.hyprCast = true;
                    }], [() => Notifs.sharing && NotifLink.sharing, () => {
                        t.check("the share ended: the next one holds them back again", Notifs.sharing && NotifLink.sharing, [Notifs.sharing, Notifs.showWhileSharing]);
                        NotifLink.showAnyway();
                    }], [() => !Notifs.dndActive && !NotifLink.sharing && !Notifs.dnd, () => {
                        t.check("Show notifications anyway: they come through until the share ends", !Notifs.dndActive && !NotifLink.sharing && !Notifs.dnd, [Notifs.dndActive, NotifLink.sharing]);
                        KS.Privacy.hyprCast = false;
                        const hm = m => { const d = new Date(Date.now() + m * 60000); return String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0"); };
                        t.setConf({ quietHours: "daily", quietFrom: hm(-30), quietTo: hm(60) });
                    }], [() => Notifs.quiet && Notifs.dndActive && NotifLink.dndStatus.startsWith("Quiet hours"), () => {
                        t.check("quiet hours: on during the hours, the bell says until when", Notifs.quiet && Notifs.dndActive && !Notifs.dnd && NotifLink.dndStatus.startsWith("Quiet hours until"), [Notifs.quiet, NotifLink.dndStatus]);
                        NotifLink.toggleDnd();
                    }], [() => !Notifs.dndActive, () => {
                        t.check("quiet hours: the toggle turns them off for tonight", !Notifs.quiet && !Notifs.dndActive && !Notifs.dnd, [Notifs.quiet, Notifs.dnd]);
                        const hm = m => { const d = new Date(Date.now() + m * 60000); return String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0"); };
                        t.setConf({ quietHours: "daily", quietFrom: hm(-120), quietTo: hm(-60) });
                    }], [() => Notifs.quietSpan === null, () => {
                        t.check("quiet hours: hours that ended leave them off", !Notifs.quiet && !Notifs.dndActive, [Notifs.quiet]);
                        t.setConf({});
                        t.sh(["touch", t.home + "/fullscreen"], () => t.fsOn = true);
                    }], [() => t.fsOn, () => {
                        t.notify("Game", "Friend online", "", {});
                        t.notify("Alarm", "Battery low", "", { hints: [["urgency", "y", 2]] });
                        t.notify("Game", "Passing in a game", "", { id: "game", hints: [["transient", "b", true]] });
                    }], [() => t.inList("Friend online") && t.shown().includes("Battery low") && Notifs.overlay && t.closedOnBus(t.ids.game), () => {
                        t.check("fullscreen: a normal popup is held back (it waits in the list)", t.inList("Friend online") && !t.shown().includes("Friend online"), t.shown());
                        t.check("fullscreen: a critical one shows, on the overlay layer", t.shown().includes("Battery low") && Notifs.overlay, [t.shown(), Notifs.overlay]);
                        t.check("fullscreen: a transient one held back is done, not kept", !t.find("Passing in a game") && !t.inList("Passing in a game") && signals.seen.includes("NotificationClosed"), [!!t.find("Passing in a game"), signals.seen.includes("NotificationClosed")]);
                        t.check("the popups go to the focused monitor's name from Hyprland", Notifs.focusedMonitor === "DP-1", Notifs.focusedMonitor);
                        Notifs.hide(t.find("Battery low").key, true);
                        t.sh(["rm", "-f", t.home + "/fullscreen"], () => t.fsOff = true);
                    }], [() => t.fsOff, () => {
                        t.notify("volume", "Volume 30", "", { hints: [["x-dunst-stack-tag", "s", "vol"]] });
                    }], [() => !!t.find("Volume 30"), () => {
                        t.notify("volume", "Volume 40", "", { hints: [["x-dunst-stack-tag", "s", "vol"]] });
                        t.notify("Echo", "Same words", "twice", {});
                    }], [() => !!t.find("Volume 40") && t.shown().includes("Same words"), () => {
                        t.notify("Echo", "Same words", "twice", {});
                        t.notify("Downloads", "Done", "file.zip", { actions: [["open", "Open"]] });
                        t.notify("Copy", "Copying", "", { id: "copy", actions: [["cancel", "Cancel"]], hints: [["value", "i", 10]] });
                    }], [() => !!t.find("Volume 40") && !t.find("Volume 30") && t.find("Same words")?.popupGen === 1 && !!t.find("Done") && t.ids.copy !== undefined, () => {
                        t.check("stack tag: the second replaces the first", !!t.find("Volume 40") && !t.find("Volume 30"));
                        const echo = Object.values(Notifs.byKey).filter(e => e.summary === "Same words");
                        t.check("the same words again while shown: one entry, its time starts over", echo.length === 1 && echo[0].popupGen === 1, echo.length + " " + echo[0]?.popupGen);
                        t.check("no more than four popups at once", t.shown().length <= 4, t.shown());
                        NotifLink.invoke(t.find("Done").key, "open");
                        t.notify("notify-send", "Passing by", "", { hints: [["transient", "b", true]] });
                        t.notify("Chat", "Markup", 'A <img src="http://127.0.0.1:9/big.png"> <a href="file:///etc/passwd">file</a> <a href="https://example.org/">web</a> <b>R&D</b>', { expire: 3000 });
                        t.sh(t.bus.concat(["CloseNotification", "u", String(t.ids.copy)]));
                    }], [() => t.shown().includes("Passing by"), () => {
                        t.check("transient: pops up, never in the list", t.shown().includes("Passing by") && !t.inList("Passing by"), t.shown());
                    }], [() => !!t.find("Markup") && !!t.cardOf(t.copy(stack1, "Markup")), () => {
                        const mk = t.find("Markup");
                        t.check("an app's own time: 3 s", !!mk && mk.timeoutMs === 3000, mk?.timeoutMs);
                        // The card's text: no picture, no link to a file, the https link and bold stay.
                        const texts = [];
                        const walk = it => {
                            for (const c of it.children) {
                                if (c.textFormat === Text.StyledText)
                                    texts.push(c.text);
                                walk(c);
                            }
                        };
                        const mc = t.copy(stack1, "Markup");
                        if (mc)
                            walk(t.cardOf(mc));
                        const body = texts.find(x => x.includes("web")) ?? "";
                        t.check("body markup: the picture shows as text, the file link as its word, https and bold stay", body === 'A &lt;img src="http://127.0.0.1:9/big.png"&gt; file <a href="https://example.org/">web</a> <b>R&amp;D</b>', body);
                    }], [() => signals.seen.includes("ActionInvoked") && signals.seen.includes('"open"') && t.find("Done").read && !t.shown().includes("Done") && !t.find("Copying")?.live && !(NotifLink.entries(NotifLink.list).find(e => e.summary === "Copying")?.live ?? true), () => {
                        t.check("a button in the bar's list answers the app (ActionInvoked on the bus)", signals.seen.includes("ActionInvoked") && signals.seen.includes('"open"'), signals.seen.slice(0, 300));
                        t.check("an answered notification is read and its popup gone", t.find("Done").read && !t.shown().includes("Done"));
                        const copy = t.find("Copying");
                        t.check("closed by the app: stays in the list, its buttons gone", !!copy && !copy.live && copy.actions.length === 0 && t.inList("Copying"), JSON.stringify([copy?.live, copy?.actions]));
                        const lc = NotifLink.entries(NotifLink.list).find(e => e.summary === "Copying");
                        t.check("bar: closed by the app, its buttons gone there too", !!lc && !lc.live && lc.actions.length === 0, JSON.stringify([lc?.live, lc?.actions]));
                        const before = Notifs.list.count;
                        Notifs.remove(t.find("Same words").key);
                        t.check("removed by hand: out of the list", Notifs.list.count === before - 1 && !t.inList("Same words"), [before, Notifs.list.count]);
                        centre.active = true;
                    }], [() => centre.item.list.count === Notifs.list.count && Notifs.unread === 0 && NotifLink.unread === 0, () => {
                        t.check("the list (bell, Super+N) shows every entry and marks them read", centre.item.list.count === Notifs.list.count && Notifs.unread === 0 && NotifLink.unread === 0, [Notifs.unread, NotifLink.unread]);
                        const buttons = [];
                        const walk = it => {
                            for (const c of it.children) {
                                if ((c.text ?? "") !== "")
                                    buttons.push(c.text);
                                walk(c);
                            }
                        };
                        walk(centre.item);
                        t.check("the list is the cards and nothing else (no do-not-disturb row, no Clear all or Settings text)", !buttons.some(x => /disturb|hour|08:00|Clear all|Settings/.test(x)), buttons);
                        t.check("an open list in the bar holds the popups back", Notifs.listsOpen === 1 && t.shown().length === 0, [Notifs.listsOpen, t.shown()]);
                        const v = centre.item.list;
                        t.check("list limit: default 5 of " + v.count + ", the list is shorter than its content and scrolls to the rest", centre.item.shownAtOnce === 5 && v.count > 5 && v.height < v.contentHeight && v.interactive, [centre.item.shownAtOnce, v.count, v.height, v.contentHeight]);
                        t.heightAt5 = v.height;
                        centre.item.shownAtOnce = 1;
                    }], [() => (centre.item.list).height === (centre.item.list).itemAtIndex(0).height && (centre.item.list).height < t.heightAt5, () => {
                        const v = centre.item.list;
                        t.check("list limit: at 1 the list is one card tall, live", v.height === v.itemAtIndex(0).height && v.height < t.heightAt5, [v.height, t.heightAt5]);
                        centre.item.shownAtOnce = 10;
                    }], [() => (centre.item.list).height > t.heightAt5 && (centre.item.list).height < (centre.item.list).contentHeight, () => {
                        const v = centre.item.list;
                        t.check("list limit: at 10 it is taller again, still short of all " + v.count, v.height > t.heightAt5 && v.height < v.contentHeight, [v.height, t.heightAt5, v.contentHeight]);
                        // The rows below a closed one move up by the list's displaced
                        // Transition (it runs when a window lays the list out, there is none here): read its animation.
                        const a = centre.item.rowsUp;
                        const c = a.easing.bezierCurve;
                        t.check("closed in the list: with motion the rows below slide up, never past their place", a.duration > 0 && c.every(n => n <= 1), [a.duration, c]);
                        centre.active = false;
                        t.setConf({}, { driftStyle: { reduceMotion: true } });
                    }], [() => Config.motion?.reduceMotion === true, () => {
                        centre.active = true;
                    }], [() => !!centre.item?.rowsUp, () => {
                        const a = centre.item.rowsUp;
                        t.check("closed in the list: Reduce motion puts the rows below in their place at once", a.duration === 0, a.duration);
                        centre.active = false;
                        t.setConf({});
                    }], [() => Config.motion?.reduceMotion !== true && Notifs.listsOpen === 0, () => {
                        t.check("closed again: the popups may come", Notifs.listsOpen === 0, Notifs.listsOpen);
                    }], [() => Notifs.popups.count === 0, () => {
                        t.check("every popup left on its own (critical ones were closed)", Notifs.popups.count === 0, Notifs.popups.count);
                        t.check("a transient one is forgotten once its popup left", !t.find("Passing by"));
                        t.refresh();
                    }], [t.fresh(() => t.modes === "700 600 700" && (t.saved() ?? []).length === Notifs.entries(Notifs.list).filter(e => e.kept && e.urgency !== 2).length), () => {
                        t.check("nothing fetched the notification's picture or read the clipboard", !t.calls.includes("wl-paste") && !t.calls.includes("big.png"), t.calls);
                        t.check("history: the folder and the file only the user can read, the pictures' folder too", t.modes === "700 600 700", t.modes);
                        const saved = t.saved() ?? [];
                        const onDisk = Notifs.entries(Notifs.list).filter(e => e.kept && e.urgency !== 2).length;
                        t.check("history file: the kept entries, newest first, without buttons", saved.length === onDisk && onDisk > 0 && saved[0].time >= saved[saved.length - 1].time && saved.every(s => s.actions === undefined), saved.length + " vs " + onDisk);
                        t.check("history file: no critical one (they stay in the list until a restart)", !saved.some(s => s.urgency === 2) && t.inList("Disk failing"), JSON.stringify(saved.map(s => s.summary)));
                        t.clearedFrom = Notifs.list.count;
                        centre.active = true;
                        t.closedAtClear = fakeStrip.closed;
                        NotifLink.clearAll();
                    }], [() => Notifs.list.count === 0 && Notifs.unread === 0 && t.clearedFrom > 0 && NotifLink.list.count === 0, () => {
                        t.check("clear all (from the bar's list)", Notifs.list.count === 0 && Notifs.unread === 0 && t.clearedFrom > 0 && NotifLink.list.count === 0, [t.clearedFrom, Notifs.list.count, NotifLink.list.count]);
                        t.check("clear all closes the open list", fakeStrip.closed === t.closedAtClear + 1, [t.closedAtClear, fakeStrip.closed]);
                        t.check("dismissed ones tell the app (NotificationClosed on the bus)", signals.seen.includes("NotificationClosed"));
                        t.refresh();
                    }], [t.fresh(() => t.history.trim() === "[]"), () => {
                        t.check("clear all empties the history file", t.history.trim() === "[]", t.history);
                        // The bar goes away (reload, crash) with its list open.
                        centre.active = true;
                    }], [() => Notifs.listsOpen > 0, () => {
                        NotifLink.sock.connected = false;
                    }], [() => !NotifLink.connected && Notifs.listsOpen === 0, () => {
                        t.check("bar gone: its open list no longer holds the popups back", !NotifLink.connected && Notifs.listsOpen === 0, [NotifLink.connected, Notifs.listsOpen]);
                        t.notify("Mail", "While the bar restarts", "", {});
                    }], [() => t.inList("While the bar restarts") && t.shown().includes("While the bar restarts"), () => {
                        t.check("sent while the bar is away: received and shown all the same", t.inList("While the bar restarts") && t.shown().includes("While the bar restarts"), t.shown());
                    }], [() => NotifLink.connected && NotifLink.list.count === 1 && NotifLink.entries(NotifLink.list)[0].summary === "While the bar restarts" && NotifLink.unread === 0 && Notifs.listsOpen === 1, () => {
                        t.check("bar back: connected again, the one it missed in its list, unread", NotifLink.connected && NotifLink.list.count === 1 && NotifLink.entries(NotifLink.list)[0].summary === "While the bar restarts" && NotifLink.unread === 0 && Notifs.listsOpen === 1, [NotifLink.connected, NotifLink.list.count, NotifLink.unread, Notifs.listsOpen]);
                        centre.active = false;
                        t.fakeBattery(19);
                    }], [() => !!(t.find("Battery low")) && (t.find("Battery low")).urgency === 1 && (t.find("Battery low")).body === "19% left." && t.shown().includes("Battery low"), () => {
                        const e = t.find("Battery low");
                        t.check("battery: falling to 19% sends one low warning, normal urgency, popup shown", !!e && e.urgency === 1 && e.body === "19% left." && t.shown().includes("Battery low"), JSON.stringify(e && [e.urgency, e.body]));
                        t.fakeBattery(15);
                    }], 
                    // step-exempt: no second warning may come below the low line
                    [300, () => {
                        t.check("battery: staying below the low line sends nothing more", battery.sent.length === 1, battery.sent.length);
                        t.fakeBattery(9);
                    }], [() => !!(t.find("Battery critical")) && (t.find("Battery critical")).urgency === 2 && t.shown().includes("Battery critical") && battery.sent.length === 2, () => {
                        const e = t.find("Battery critical");
                        t.check("battery: falling to 9% sends the critical warning, urgency critical, popup shown", !!e && e.urgency === 2 && t.shown().includes("Battery critical") && battery.sent.length === 2, JSON.stringify(e && [e.urgency]));
                        t.fakeBattery(5);
                    }], 
                    // step-exempt: no third warning may come in this time
                    [300, () => {
                        t.check("battery: still two in all", battery.sent.length === 2, battery.sent.length);
                        t.fakeBattery(5, true);
                    }], [200, () => {
                        t.fakeBattery(18);
                    }], [() => battery.sent.length === 3 && battery.sent[2].kind === "low", () => {
                        t.check("battery: after plugging in, the next fall warns again", battery.sent.length === 3 && battery.sent[2].kind === "low", JSON.stringify(battery.sent));
                        t.fakeBattery(0, false);
                        battery.source = ({ available: false, level: 0, charging: false, pluggedIn: true, low: false });
                    }], [300, () => {
                        battery.source = ({ available: false, level: 0, charging: false, pluggedIn: false, low: false });
                    }], 
                    // step-exempt: nothing may be sent without a battery
                    [300, () => {
                        t.check("battery: no battery, nothing sent", battery.sent.length === 3, battery.sent.length);
                        t.notify("Clock", "Hold me", "", {});
                        // Held once it has counted a moment: held in the millisecond it started,
                        // no time had gone and its time was still the full 2000 ms.
                    }], [() => !!t.copy(stack1, "Hold me") && t.find("Hold me")?.counting && Date.now() - t.find("Hold me").since >= 100, () => {
                        const e = t.find("Hold me");
                        e.holds++;
                    }], [() => !t.find("Hold me").counting, () => {
                        const e = t.find("Hold me");
                        t.heldLeft = e.leftMs;
                        t.heldShare = t.copy(stack1, "Hold me").share;
                        t.check("pointing at a popup holds its time", !e.counting && e.leftMs > 0 && e.leftMs < 2000, [e.counting, e.leftMs]);
                    }], 
                    // step-exempt: a held popup's time and water level must stand still
                    [600, () => {
                        const e = t.find("Hold me");
                        const share = t.copy(stack1, "Hold me")?.share ?? -2;
                        t.check("held: its time and its water stand still", e.popupShown && e.leftMs === t.heldLeft && Math.abs(share - t.heldShare) < 0.02, [e.leftMs, t.heldLeft, share, t.heldShare]);
                        e.holds--;
                    }], [() => t.find("Hold me").counting, () => {
                        t.check("let go: it counts on from where it was", t.find("Hold me").counting && t.copy(stack1, "Hold me").share <= t.heldShare, t.copy(stack1, "Hold me")?.share);
                    }], [() => !t.shown().includes("Hold me"), () => {
                        t.check("let go: it leaves once the rest of its time is up", !t.shown().includes("Hold me"), t.shown());
                        t.setConf({ monitors: "all", position: "bottomRight", timerStyle: "tint" });
                    }], [() => Notifs.conf.monitors === "all" && stack1.place.newestAtBottom && stack1.place.bottom, () => {
                        t.check("settings: show on all monitors, bottom right", Notifs.conf.monitors === "all" && stack1.place.newestAtBottom && stack1.place.bottom, [Notifs.conf.monitors, stack1.place.position]);
                        t.notify("Mail", "On every screen", "", { actions: [["open", "Open"], ["archive", "Archive"]] });
                    }], [() => !!(t.find("On every screen")) && JSON.stringify((t.find("On every screen")).screens) === '["DP-1","DP-2"]' && !!t.copy(stack1, "On every screen") && !!t.copy(stack2, "On every screen") && (t.find("On every screen")).copies >= 2 && Object.values(Notifs.byKey).filter(x => x.summary === "On every screen").length === 1, () => {
                        const e = t.find("On every screen");
                        t.check("all monitors: one notification, one popup on each monitor", !!e && JSON.stringify(e.screens) === '["DP-1","DP-2"]' && !!t.copy(stack1, "On every screen") && !!t.copy(stack2, "On every screen") && e.copies >= 2 && Object.values(Notifs.byKey).filter(x => x.summary === "On every screen").length === 1, JSON.stringify([e?.screens, e?.copies]));
                        t.check("all monitors: both copies show the same time left", Math.abs(t.copy(stack1, "On every screen").share - t.copy(stack2, "On every screen").share) < 0.05);
                        t.check("time left as a tint: the setting reaches the card", t.cardOf(t.copy(stack1, "On every screen")).timeLeftStyle === "tint" && t.copy(stack1, "On every screen").share > 0, t.cardOf(t.copy(stack1, "On every screen")).timeLeftStyle);
                        t.cardOf(t.copy(stack2, "On every screen")).actionRequested("archive");
                    }], [() => signals.seen.split('"archive"').length === 2 && !t.copy(stack1, "On every screen") && !t.copy(stack2, "On every screen"), () => {
                        const e = t.find("On every screen");
                        t.check("all monitors: a button on one copy runs the action once", signals.seen.split('"archive"').length === 2, signals.seen.split('"archive"').length - 1);
                        t.check("all monitors: answered on one, gone from both", !!e && !e.popupShown && !t.copy(stack1, "On every screen") && !t.copy(stack2, "On every screen") && e.copies === 0 && e.read, JSON.stringify([e?.popupShown, e?.copies]));
                        t.notify("Mail", "Close me anywhere", "", {});
                    }], [() => !!t.copy(stack1, "Close me anywhere") && !!t.copy(stack2, "Close me anywhere"), () => {
                        t.check("all monitors: the next one on both again", !!t.copy(stack1, "Close me anywhere") && !!t.copy(stack2, "Close me anywhere"));
                        t.cardOf(t.copy(stack1, "Close me anywhere")).closeRequested();
                    }], [() => !t.copy(stack1, "Close me anywhere") && !t.copy(stack2, "Close me anywhere") && !t.shown().includes("Close me anywhere") && t.inList("Close me anywhere") && Notifs.indexOf(Notifs.popups, t.find("Close me anywhere").key) < 0, () => {
                        t.check("all monitors: closed on one, gone from both, kept in the list", !t.copy(stack1, "Close me anywhere") && !t.copy(stack2, "Close me anywhere") && !t.shown().includes("Close me anywhere") && t.inList("Close me anywhere") && Notifs.indexOf(Notifs.popups, t.find("Close me anywhere").key) < 0, t.shown());
                        t.setConf({ monitors: ["D27QC"], timerStyle: "off" });
                    }], [() => Array.isArray(Notifs.conf.monitors) && !stack1.place.newestAtBottom, () => {
                        t.check("settings: these monitors, by model; position back to its default", Array.isArray(Notifs.conf.monitors) && !stack1.place.newestAtBottom, JSON.stringify(Notifs.conf.monitors));
                        t.notify("Mail", "Only on the side", "", {});
                    }], [() => t.copy(stack2, "Only on the side")?.share === -1, () => {
                        const e = t.find("Only on the side");
                        t.check("time left off: nothing counts down on the card", t.copy(stack2, "Only on the side")?.share === -1, t.copy(stack2, "Only on the side")?.share);
                        t.check("these monitors: on the chosen one only", !!e && JSON.stringify(e.screens) === '["DP-2"]' && !t.copy(stack1, "Only on the side") && !!t.copy(stack2, "Only on the side"), JSON.stringify(e?.screens));
                        t.reloadBar();
                    }], [() => t.reloadDone, () => {
                        t.check("bar reload while the hub goes away: both generations ran", t.reloadLog.includes("RELOAD-TEST linked before: true") && t.reloadLog.includes("RELOAD-TEST done"), t.reloadLog.split("\n").filter(l => /RELOAD-TEST|ERROR/.test(l)).join(" | "));
                        t.check("bar reload while the hub goes away: no NotifLink warning", !/NotifLink|Unable to assign/.test(t.reloadLog), t.reloadLog.split("\n").filter(l => /NotifLink|Unable to assign/.test(l)).join(" | "));
                        // The bar Large on DP-2 only, Windows → Gaps outer 20.
                        t.setConf({ monitors: ["D27QC"], timerStyle: "off" }, { driftBar: { size: "large", monitors: ["D27QC"] }, driftHypr: { gapsOut: 20 } });
                    }], [() => Config.top("DP-2") === 83 && Config.top("DP-2") === Geo.popoutTop("large", 20), () => {
                        t.check("geometry: under the Large bar where the bar's popouts start (12 + 52 + 20 - 1)", Config.top("DP-2") === 83 && Config.top("DP-2") === Geo.popoutTop("large", 20), Config.top("DP-2"));
                        t.check("geometry: on a monitor without the bar, the outer gap from the top; the outer gap to the right", Config.top("DP-1") === 20 && Config.gap === 20, [Config.top("DP-1"), Config.gap]);
                        t.setConf({ monitors: ["D27QC"], timerStyle: "off" });
                    }], [() => Config.top("DP-1") === 67 && Config.gap === 12, () => {
                        t.check("geometry: back to the Normal bar on every monitor", Config.top("DP-1") === 67 && Config.gap === 12, [Config.top("DP-1"), Config.gap]);
                        // Group by app and the reply field.
                        t.setConf({ monitors: ["D27QC"], timerStyle: "off", timeoutNormalSeconds: 8, groupApps: true });
                    }], [() => Notifs.grouping && NotifLink.grouping, () => {
                        t.check("group by app: the setting reaches the popups and the bar", Notifs.grouping && NotifLink.grouping, [Notifs.grouping, NotifLink.grouping]);
                        t.notify("Talk", "One", "", {});
                    }], [() => t.shown().includes("One"), () => t.notify("Talk", "Two", "", {})], [() => t.shown().includes("Two"), () => t.notify("Talk", "Three", "", {})], [() => t.shown().includes("Three") && !t.shown().includes("One") && !t.shown().includes("Two"), () => {
                        t.check("group by app: the newest popup takes the place of the app's others", t.shown().includes("Three") && !t.shown().includes("One") && !t.shown().includes("Two"), t.shown());
                        t.check("group by app: the popup counts them", t.find("Three").popupMore === 2 && t.cardOf(t.copy(stack2, "Three"))?.moreText === "2 more", [t.find("Three").popupMore, t.cardOf(t.copy(stack2, "Three"))?.moreText]);
                        t.check("group by app: all three stay in the list", t.inList("One") && t.inList("Two") && t.inList("Three"));
                        const talk = () => NotifLink.entries(NotifLink.shown).filter(e => e.appName === "Talk" && !e.groupFolded);
                        const head = talk()[0];
                        t.check("bar's list: one card for the app, its newest, with the count", talk().length === 1 && head?.summary === "Three" && head.groupMore === 2 && !head.groupOpen && NotifLink.entries(NotifLink.shown).filter(e => !e.groupFolded).length < NotifLink.list.count, [talk().length, head?.summary, head?.groupMore]);
                        NotifLink.toggleGroup("Talk");
                        const open = talk();
                        t.check("bar's list: the count opens the group, the others right under it", open.map(e => e.summary).join() === "Three,Two,One" && open[0].groupOpen && open[1].groupMember && open[2].groupMember, open.map(e => e.summary).join());
                        centre.active = true;
                    }], [() => !!centre.item && centre.item.list.count === NotifLink.shown.count, () => {
                        const v = centre.item.list;
                        const cards = [];
                        for (let i = 0; i < v.count; i++)
                            cards.push(v.itemAtIndex(i)?.card);
                        const head = cards.find(c => c?.entry?.summary === "Three");
                        t.check("bar's list: the cards are the grouped rows; the head says Show less", v.count === NotifLink.shown.count && head?.moreText === "Show less", [v.count, NotifLink.shown.count, head?.moreText]);
                        head?.groupToggled();
                        t.check("bar's list: Show less folds the others away again (they stay rows, without height)", NotifLink.entries(NotifLink.shown).filter(e => e.appName === "Talk" && !e.groupFolded).length === 1 && NotifLink.entries(NotifLink.shown).filter(e => e.appName === "Talk").length === 3);
                        centre.active = false;
                        t.notify("Talk", "Ask", "", { actions: [["inline-reply", "Message Anna"], ["mute", "Mute"]] });
                    }], [() => !!(t.find("Ask")) && (t.find("Ask")).canReply && (t.find("Ask")).replyHint === "Message Anna" && !(t.find("Ask")).actions.some(a => a.id === "inline-reply") && !!NotifLink.entries(NotifLink.list).find(x => x.summary === "Ask")?.canReply && !!t.cardOf(t.copy(stack2, "Ask"))?.canReply, () => {
                        const e = t.find("Ask");
                        t.check("reply: the app offers it, its words as the placeholder, not a button", !!e && e.canReply && e.replyHint === "Message Anna" && !e.actions.some(a => a.id === "inline-reply"), JSON.stringify(e && [e.canReply, e.replyHint, e.actions]));
                        const le = NotifLink.entries(NotifLink.list).find(x => x.summary === "Ask");
                        t.check("reply: the bar's list knows too", !!le && le.canReply && le.replyHint === "Message Anna");
                        const card = t.cardOf(t.copy(stack2, "Ask"));
                        t.check("reply: the popup has a Reply button", !!card && card.canReply && !card.replying);
                        card.openReply();
                        t.check("reply: the field opens, its popup's window may take the keyboard, its time holds", card.replying && Notifs.replyingKey === e.key && stack2.replying && !e.counting, [card.replying, Notifs.replyingKey, stack2.replying, e.counting]);
                        const field = t.named(card, "notificationReplyField");
                        field.keyPressed({ key: Qt.Key_Escape, accepted: false });
                        t.check("reply: Escape leaves the field and keeps the notification", !card.replying && Notifs.replyingKey === "" && e.popupShown && e.live && e.counting, [card.replying, Notifs.replyingKey, e.popupShown, e.live]);
                        card.openReply();
                        field.text = "On my way";
                        field.accepted();
                    }], [() => signals.seen.includes("NotificationReplied") && signals.seen.includes("On my way"), () => {
                        const e = t.find("Ask");
                        t.check("reply: Enter sends the text to the app (NotificationReplied on the bus)", signals.seen.includes("NotificationReplied") && signals.seen.includes("On my way"), signals.seen.split("\n").filter(l => l.includes("Replied")).join(" | "));
                        t.check("reply: sent, the popup leaves and the card is read, no field open", !!e && !e.popupShown && e.read && Notifs.replyingKey === "", JSON.stringify(e && [e.popupShown, e.read, Notifs.replyingKey]));
                        t.check("reply: the app's notification is done (closed after the reply)", !!e && !e.live && !e.canReply);
                        t.notify("Talk", "Ask again", "", { actions: [["inline-reply", "Reply"]] });
                    }], [() => !!t.find("Ask again")?.canReply && !!NotifLink.entries(NotifLink.list).find(x => x.summary === "Ask again"), () => {
                        NotifLink.reply(t.find("Ask again").key, "From the list");
                    }], [() => signals.seen.includes("From the list"), () => {
                        t.check("reply: from the bar's list too", signals.seen.includes("From the list"), signals.seen.slice(-300));
                        t.setConf({ monitors: ["D27QC"], timerStyle: "off", groupApps: false });
                    }], [() => NotifLink.shown.count === NotifLink.list.count && !Notifs.grouping, () => {
                        t.check("group by app off: every entry its own card again", NotifLink.shown.count === NotifLink.list.count && !Notifs.grouping, [NotifLink.shown.count, NotifLink.list.count]);
                        for (const style of ["app", "message"])
                            for (const size of ["small", "normal", "large"]) {
                                const row = t.ageAndCross(style, size, true), pop = t.ageAndCross(style, size, false);
                                t.check("list row (" + style + ", " + size + "): the age beside the cross", row.age && row.cross && row.apart, JSON.stringify(row));
                                t.check("popup (" + style + ", " + size + "): the age, the cross only on hover", pop.age && !pop.cross, JSON.stringify(pop));
                            }
                    }], [1500, () => {
                        // Only with DRIFT_SHOT: this suite runs on the desktop's display, a window would show there.
                        if (!Quickshell.env("DRIFT_SHOT"))
                            return;
                        shotWin.visible = true;
                        shotCard.spec = { title: "Notifications", width: 420, content: shotComp, actions: [{ icon: "clear_all", text: "Clear all", run: () => NotifLink.clearAll() }] };
                    }], [1500, () => {
                        // DRIFT_SHOT=<path> saves the list before and after "Clear all"; unset, nothing is written.
                        const shot = Quickshell.env("DRIFT_SHOT");
                        if (!shot)
                            return;
                        sh(["sh","-c","echo before $1 > $2","sh",String(NotifLink.list.count),shot+".log"]);
                        shotCard.grabToImage(r => { const ok = r.saveToFile(shot + "-before.png"); sh(["sh","-c","echo \"$1 $2\" >> $3","sh","before",String(ok),shot+".log"]); });
                    }], [800, () => {
                        shotCard.actions[0].run();
                    }], [1200, () => {
                        console.log("SHOT list after " + NotifLink.list.count);
                        const shot = Quickshell.env("DRIFT_SHOT");
                        if (shot)
                            shotCard.grabToImage(r => { const ok = r.saveToFile(shot + "-after.png"); sh(["sh","-c","echo \"$1 $2\" >> $3","sh","after",String(ok),shot+".log"]); });
                    }], [800, () => {}]].concat(closing.steps()))
    }
}
