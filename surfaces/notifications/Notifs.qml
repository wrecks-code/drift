pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Notifications
import "kit/qs"
import "kit/services" as K
import "kit/services/notifications.js" as N
import "kit/bar/clock.js" as Clock
import "kit/qs/monitors.js" as Mon
import "kit/qs/hypr.js" as Hypr
import "kit/qs/plain.js" as Plain
import "popups.js" as P
import "quiet.js" as Q
import "parts/notifications"

// drift · Notifications (drift-notifications, its own process, so a bar restart loses nothing):
// what the notification server (NotifServer) received, the popups showing, the list under the
// bell (also the history, kept in ~/.local/state/drift/notifications/), do not disturb. The Drift
// bar draws the bell and the list from what NotifHub hands it. Settings: drift · Notifications
// (Config.conf).
Singleton {
    id: root

    readonly property var conf: Config.conf
    readonly property int maxPopups: 4
    // The list under the bell keeps this many at most, and nothing older than "Keep for".
    readonly property int historyMax: 100

    // The list under the bell, newest first, and the popups showing or leaving, newest on top:
    // { key } rows; the entries themselves are in `byKey`.
    readonly property ListModel list: ListModel {}
    readonly property ListModel popups: ListModel {}
    property var byKey: ({})
    property int unread: 0

    // The list or do not disturb changed: NotifHub tells the bar.
    signal changed

    // Where popups go: "Show on" (conf.monitors, kit/qs/monitors.js), worked out with Hyprland's
    // list each time one comes; each popup keeps its monitors (entry.screens). `focusedMonitor`:
    // the focused one as Hyprland said then. `overlay`: a popup is allowed over a fullscreen
    // window, so the popups go on the overlay layer (Hyprland hides Top under fullscreen).
    property string focusedMonitor: ""
    // A lone model name, as stored before "Show on", still means that monitor (`drift migrate`
    // turns the known ones into a list).
    readonly property var showOn: typeof conf.monitors === "string" && !Mon.MODES.includes(conf.monitors) ? [conf.monitors] : conf.monitors
    property bool overlay: false

    // ---- do not disturb ----

    property bool dnd: false
    // Turns itself off at this time (ms); 0 = until switched off.
    property real dndUntil: 0
    // A shared screen holds them back too, until the share ends or "Show notifications anyway"
    // (the toggle while it holds them, the button in the list).
    readonly property bool screenShared: conf.dndWhileSharing && K.Privacy.screen.length > 0
    property bool showWhileSharing: false
    onScreenSharedChanged: if (!screenShared)
        showWhileSharing = false
    readonly property bool sharing: screenShared && !showWhileSharing
    // Quiet hours: on by the schedule; switched off inside them, it stays off until they end
    // (`quietSkipEnd` is the end of the span it was switched off in).
    readonly property var quietSpan: Q.span(now, conf.quietHours, conf.quietFrom, conf.quietTo)
    property real quietSkipEnd: 0
    readonly property bool quiet: quietSpan !== null && quietSkipEnd !== quietSpan.end
    readonly property bool dndActive: dnd || sharing || quiet
    readonly property string dndStatus: dnd ? (dndUntil > 0 ? "Until " + Clock.time(dndUntil, DriftSettings.timeLook) : "On") : quiet ? "Quiet hours until " + Clock.time(quietSpan.end, DriftSettings.timeLook) : sharing ? "While sharing the screen" : "Off"

    // What it held back stays in the list: nothing pops up when it ends.
    function setDnd(on, until) {
        dnd = on;
        dndUntil = on ? (until ?? 0) : 0;
        saveState();
    }
    onDndActiveChanged: changed()
    // Off means off: while sharing holds them back it lets them through too, instead of turning
    // the real one on under it.
    function toggleDnd() {
        if (!dndActive) {
            setDnd(true);
            return;
        }
        showWhileSharing = screenShared;
        if (quiet)
            quietSkipEnd = quietSpan.end;
        if (dnd)
            setDnd(false);
        else
            saveState();
    }
    function showAnyway() {
        showWhileSharing = screenShared;
    }
    function dndFor(minutes) {
        setDnd(true, now + minutes * 60000);
    }
    function dndUntilMorning() {
        setDnd(true, N.nextMorning(now));
    }

    // Ages in the list, the timed do not disturb.
    property real now: Date.now()
    Timer {
        running: true
        repeat: true
        interval: 30000
        onTriggered: {
            root.now = Date.now();
            if (root.dnd && root.dndUntil > 0 && root.now >= root.dndUntil)
                root.setDnd(false);
            root.prune();
        }
    }

    K.ServiceRef {
        service: K.Privacy
        modules: ["screen"]
        active: root.conf.dndWhileSharing
    }
    K.ServiceRef {
        service: K.Media
        active: root.conf.sound && root.conf.quietWhileMedia
    }
    K.ServiceRef {
        service: K.SystemSounds
        active: root.conf.sound
    }

    // ---- what the server hands in ----

    function entry(key) {
        return byKey[key] ?? null;
    }
    function entries(model) {
        const out = [];
        for (let i = 0; i < model.count; i++) {
            const e = byKey[model.get(i).key];
            if (e)
                out.push(e);
        }
        return out;
    }
    function info(n) {
        return { appName: n.appName, shownName: AppLookup.shownName(n.appName), desktopEntry: n.desktopEntry, summary: n.summary, body: n.body };
    }

    function receive(n) {
        n.tracked = true;
        const p = N.policy(conf.rules, info(n), n.urgency);
        if (p.drop) {
            n.dismiss();
            return;
        }
        // The same words again while the first still shows: only its time starts over.
        const twin = entries(popups).find(e => e.popupShown && e.live && N.sameAs(e, info(n)));
        if (twin) {
            twin.popupGen++;
            n.dismiss();
            return;
        }
        const popup = N.showPopup(p, dndActive, conf.dndAllowCritical);
        const inList = p.center && !n.transient;
        if (!popup && !inList) {
            n.dismiss();
            return;
        }
        const hints = Plain.copy(n, "hints") ?? {};
        const tag = N.stackTag(hints);
        const old = tag ? entries(list).concat(entries(popups)).find(e => e.live && e.tag === tag && e.appName === n.appName) : null;
        if (old)
            remove(old.key);
        const e = entryComp.createObject(root, {
            key: Date.now() + "-" + n.id,
            time: Date.now(),
            urgency: p.urgency,
            inList: inList,
            kept: inList && p.history,
            tag: tag,
            withdraws: hints["x-drift-withdraw"] === true,
            n: n
        });
        fill(e);
        byKey[e.key] = e;
        watch(e);
        if (inList) {
            list.insert(0, { key: e.key });
            prune();
            countUnread();
            save();
        }
        if (popup) {
            playSound(n, p.urgency);
            request(e);
        }
    }

    // Everything the cards draw, from the live notification.
    function fill(e) {
        const n = e.n;
        e.appName = n.appName || n.desktopEntry || "";
        e.summary = n.summary;
        e.body = n.body;
        e.actions = N.actions(n.actions);
        e.canReply = !!n.hasInlineReply;
        e.replyHint = n.inlineReplyPlaceholder || "";
        e.progress = N.progress(Plain.copy(n, "hints"));
        e.timeoutMs = N.timeoutMs([P.lowTimeout(conf.timeoutNormalSeconds), conf.timeoutNormalSeconds, conf.timeoutCriticalSeconds], e.urgency, n.expireTimeout, conf.appTimeouts);
        const themed = N.imageIconName(n.image);
        e.appIcon = N.appIconUrl(n.appIcon) || (themed ? IconFiles.path(themed) : "") || (n.appIcon ? IconFiles.path(n.appIcon) : "") || apps.app(n.desktopEntry || n.appName).icon;
        e.image = N.imageUrl(n.image);
    }

    // A replaced notification (same id, new words or progress) updates in place, moves to the top
    // of the list and shows again; its own popup only starts its time over.
    function watch(e) {
        const n = e.n;
        e.refresh = () => root.replaced(e);
        const later = () => Qt.callLater(e.refresh);
        for (const sig of [n.summaryChanged, n.bodyChanged, n.imageChanged, n.appIconChanged, n.actionsChanged, n.hintsChanged, n.expireTimeoutChanged, n.hasInlineReplyChanged])
            sig.connect(later);
        n.closed.connect(reason => root.ended(e, reason));
        e.timedOut.connect(() => root.hide(e.key, false));
    }

    function replaced(e) {
        if (!e.n || !byKey[e.key])
            return;
        fill(e);
        const i = indexOf(list, e.key);
        if (i > 0)
            list.move(i, 0, 1);
        if (i >= 0) {
            e.read = false;
            countUnread();
            save();
        }
        if (e.popupShown)
            e.popupGen++;
        else if (N.showPopup(N.policy(conf.rules, info(e.n), e.urgency), dndActive, conf.dndAllowCritical))
            request(e);
    }

    // The app closed it, or it was answered: nothing can be done with it any more.
    function ended(e, reason) {
        if (!byKey[e.key])
            return;
        e.n = null;
        if (e.withdraws && reason === NotificationCloseReason.CloseRequested) {
            remove(e.key);
            return;
        }
        e.actions = [];
        e.canReply = false;
        setReplying(e.key, false);
        if (e.inList)
            changed();
        if (e.popupShown)
            leave(e);
        else if (!e.inList && indexOf(popups, e.key) < 0)
            forget(e);
    }

    // ---- popups ----

    // While a list is open (in any bar) it shows everything itself: popups leave, and none come
    // on top of it. NotifHub counts the open lists of every bar it serves.
    property int listsOpen: 0
    function setListsOpen(n) {
        const more = n > listsOpen;
        listsOpen = Math.max(0, n);
        if (more)
            for (const e of entries(popups))
                leave(e);
    }

    // A popup asks Hyprland first: the focused monitor, and whether a fullscreen window covers the
    // one it would go to. Held back there (it waits in the list), unless the settings let it over.
    property var waiting: []
    function request(e) {
        waiting = waiting.concat([e.key]);
        if (!Flight.flying)
            hypr.run();
    }
    HyprQuery {
        id: hypr
        what: ["monitors", "clients"]
        onDone: r => root.place(r)
    }
    // The monitors the popups go to ("Show on"), as Hyprland knows them, and whether a fullscreen
    // window (fullscreen mode 2 or 3; 1 is maximized) is on a monitor's workspace.
    ShowOn {
        id: pick
        value: root.showOn
    }
    function targets(r) {
        const ms = r?.monitors ?? [];
        pick.monitors = ms;
        pick.focused = focusedMonitor;
        return pick.names.map(name => ms.find(m => m.name === name) ?? { name: name });
    }
    function fullscreenOn(r, m) {
        return !!m && (r?.clients ?? []).some(c => c.workspace?.id === m.activeWorkspace?.id && (c.fullscreen ?? 0) >= 2);
    }
    // Each waiting popup shows on every target monitor it may: held back where a fullscreen window
    // is (unless the settings let it over), and with no monitor left it waits in the list. One that
    // is not in the list (transient, a "popup only" rule) and cannot show now is done: closed and
    // forgotten, not kept for days in a long game.
    function place(r) {
        focusedMonitor = Hypr.focused(Hyprland.focusedMonitor?.name, r?.monitors) || focusedMonitor;
        const ms = targets(r).map(m => ({ name: m.name, fs: fullscreenOn(r, m) }));
        const keys = waiting;
        waiting = [];
        for (const k of keys) {
            const e = byKey[k];
            if (!e || e.popupShown)
                continue;
            const over = N.overFullscreen(conf.overFullscreen, e.urgency);
            const on = e.live && listsOpen === 0 ? ms.filter(m => !m.fs || over) : [];
            if (on.length > 0)
                show(e, atHome(on.map(m => m.name)), on.some(m => m.fs));
            else if (!e.inList)
                popupGone(k);
        }
    }
    // ---- the stack at "Bottom centre" comes along to the monitor you change to (Flight) ----

    readonly property bool comesAlong: P.place(conf.position, 0).deck && conf.follow && Mon.mode(showOn) === "focused"
    // The stack is one: a popup that comes while it still stands on the monitor before joins it there.
    function atHome(names) {
        if (!comesAlong)
            return names;
        if (entries(popups).some(x => x.popupShown) && Flight.screenOf(Flight.home)) {
            if (Flight.home !== names[0])
                along.restart();
            return [Flight.home];
        }
        Flight.home = names[0];
        return names;
    }
    // Not while the pointer is on it or a reply is open.
    property bool pointerOn: false
    function pointed(on) {
        pointerOn = on;
        if (!on)
            along.restart();
    }
    // A moment on the new monitor first: a pointer that only crosses one takes nothing along.
    Timer {
        id: along
        interval: 220
        onTriggered: if (root.comesAlong && root.popups.count > 0)
            way.run()
    }
    Connections {
        target: Config
        function onFocusedChanged() {
            along.restart();
        }
    }
    HyprQuery {
        id: way
        what: ["monitors", "clients"]
        onDone: r => root.comeAlong(r)
    }
    function comeAlong(r) {
        const to = targets(r)[0];
        const shown = entries(popups).filter(x => x.popupShown);
        if (!to || !comesAlong || shown.length === 0 || Flight.flying || pointerOn || replyingKey !== "" || to.name === Flight.home)
            return;
        // A fullscreen window there keeps it where it is, unless every popup may show over one.
        if (fullscreenOn(r, to) && !shown.every(x => N.overFullscreen(conf.overFullscreen, x.urgency)))
            return;
        if (fullscreenOn(r, to))
            overlay = true;
        Flight.fly(to.name);
    }
    Connections {
        target: Flight
        function onPathChanged() {
            if (root.comesAlong)
                for (const x of root.entries(root.popups))
                    if (x.popupShown)
                        x.screens = Flight.path;
        }
        function onLanded() {
            for (const x of root.entries(root.popups))
                if (x.popupShown)
                    x.screens = [Flight.home];
        }
        function onFlyingChanged() {
            if (Flight.flying)
                return;
            if (root.waiting.length > 0)
                hypr.run();
            along.restart();
        }
    }

    // Grouped by app (drift · Notifications → Group by app, off by default): once an app's
    // popups would stand for N.GROUP_FROM or more, the new one takes the place of the app's
    // shown ones and counts them. Not one with a reply field open.
    readonly property bool grouping: conf.groupApps
    function show(e, screens, overFullscreen) {
        if (overFullscreen)
            overlay = true;
        const same = grouping && e.appName !== "" ? entries(popups).filter(x => x !== e && x.popupShown && x.appName === e.appName && x.key !== replyingKey) : [];
        if (same.reduce((n, x) => n + 1 + x.popupMore, 1 + e.popupMore) >= N.GROUP_FROM)
            for (const x of same) {
                e.popupMore += 1 + x.popupMore;
                x.popupMore = 0;
                leave(x);
            }
        const shown = entries(popups).filter(x => x.popupShown);
        for (let i = shown.length - 1; i >= maxPopups - 1; i--)
            leave(shown[i]);
        const at = indexOf(popups, e.key);
        if (at > 0)
            popups.move(at, 0, 1);
        else if (at < 0)
            popups.insert(0, { key: e.key });
        e.screens = screens;
        e.leftMs = e.timeoutMs;
        e.popupShown = true;
    }
    // The popup's time is up, or it was closed: it leaves (and stays in the list, read if closed).
    function hide(key, seen) {
        const e = byKey[key];
        if (!e)
            return;
        e.popupMore = 0;
        setReplying(key, false);
        if (seen && !e.read) {
            e.read = true;
            countUnread();
            save();
        }
        leave(e);
    }
    // The popup leaves on every monitor at once (one notification, however many copies).
    function leave(e) {
        e.popupShown = false;
        Qt.callLater(() => root.settle(e.key));
    }
    // A copy of a popup came in (NotifStack, one per monitor) or has left.
    function presence(key, present) {
        const e = byKey[key];
        if (!e)
            return;
        e.copies = Math.max(0, e.copies + (present ? 1 : -1));
        settle(key);
    }
    // Gone once it is hidden and no copy is drawn any more.
    function settle(key) {
        const e = byKey[key];
        if (!e || (!e.popupShown && e.copies === 0))
            popupGone(key);
    }
    function popupGone(key) {
        const i = indexOf(popups, key);
        if (i >= 0)
            popups.remove(i, 1);
        if (popups.count === 0)
            overlay = false;
        const e = byKey[key];
        if (e && !e.popupShown && !e.inList) {
            if (e.n)
                e.n.expire();
            forget(e);
        }
    }

    // ---- the list ----

    function indexOf(model, key) {
        for (let i = 0; i < model.count; i++)
            if (model.get(i).key === key)
                return i;
        return -1;
    }
    function countUnread() {
        unread = entries(list).filter(e => !e.read).length;
        changed();
    }
    function markAllRead() {
        for (const e of entries(list))
            e.read = true;
        countUnread();
        save();
    }

    // A click on the card or one of its buttons. The app decides what happens; the card is read.
    function invoke(key, id) {
        const e = byKey[key];
        const a = e?.n?.actions.find(a => a.identifier === id);
        if (!e)
            return;
        if (a)
            a.invoke();
        hide(key, true);
    }

    // A popup's reply field is open: its window takes the keyboard (NotifPopups) and its time
    // holds until the field closes.
    property string replyingKey: ""
    function setReplying(key, on) {
        const was = byKey[replyingKey];
        if (on) {
            if (was && replyingKey !== key)
                was.holds = Math.max(0, was.holds - 1);
            if (replyingKey !== key && byKey[key])
                byKey[key].holds++;
            replyingKey = key;
        } else if (replyingKey === key) {
            if (was)
                was.holds = Math.max(0, was.holds - 1);
            replyingKey = "";
        }
    }
    // The text goes to the app (NotificationReplied on the bus); the card is read and its popup
    // leaves. Empty text sends nothing.
    function reply(key, text) {
        const e = byKey[key];
        const t = String(text ?? "").trim();
        if (!e || t === "" || !e.n || !e.canReply)
            return false;
        setReplying(key, false);
        e.n.sendInlineReply(t);
        hide(key, true);
        return true;
    }

    // A popup's count: the list under the bell on that monitor, where the app's group is.
    // The bar opens it on its global shortcut, as Super+N does.
    function openList(screen) {
        const name = screen || focusedMonitor;
        if (name !== "")
            Hyprland.dispatch(`hl.dsp.global("driftbar:notifications-${name}")`);
    }

    // Gone from the list (and from the app, if it still listens).
    function remove(key) {
        const e = byKey[key];
        if (!e)
            return;
        const i = indexOf(list, key);
        if (i >= 0)
            list.remove(i, 1);
        e.inList = false;
        e.kept = false;
        if (e.n)
            e.n.dismiss();
        if (indexOf(popups, key) >= 0)
            leave(e);
        else
            forget(e);
        countUnread();
        save();
    }
    function clearAll() {
        for (const e of entries(list))
            remove(e.key);
    }
    function forget(e) {
        if (!byKey[e.key])
            return;
        if (e.image.indexOf("file://" + cacheDir + "/") === 0)
            Quickshell.execDetached(["rm", "-f", e.image.substring(7)]);
        delete byKey[e.key];
        e.destroy();
    }

    // The list keeps historyMax entries for conf.historyDays days.
    function prune() {
        const keep = N.prune(entries(list), historyMax, conf.historyDays, Date.now()).map(e => e.key);
        for (const e of entries(list))
            if (!keep.includes(e.key))
                remove(e.key);
    }
    onConfChanged: Qt.callLater(prune)
    // "Keep the list after a restart" off empties the file at once; on writes it again.
    readonly property bool keepAfterRestart: conf.keepAfterRestart
    onKeepAfterRestartChanged: save()

    // ---- sound ----

    function playSound(n, urgency) {
        const h = Plain.copy(n, "hints") ?? {};
        if (!conf.sound || h["suppress-sound"])
            return;
        if (conf.quietWhileMedia && K.Media.players.some(p => p.isPlaying))
            return;
        const own = String(h["sound-file"] ?? "");
        K.SystemSounds.play(own.indexOf("/") === 0 ? own : urgency === 2 ? "/usr/share/sounds/freedesktop/stereo/message-new-instant.oga" : K.SystemSounds.message);
    }

    // ---- pictures ----

    readonly property string cacheDir: Paths.cache + "/notifications"
    // Pictures of chats and codes: a folder only the user can open.
    Process {
        running: true
        command: ["sh", "-c", "mkdir -p \"$1\" && chmod 700 \"$1\"", "sh", root.cacheDir]
    }
    // Raw picture data only lives as long as the notification, and only in this process: the popup
    // that drew it saves it, so the history and the bar's list have it (one held back by do not
    // disturb or a fullscreen window shows there without it).
    // A file in the runtime folder (a screenshot's preview) is gone within the hour: kept too.
    function keepImage(e, item) {
        const passing = e?.image.indexOf("image://qsimage/") === 0 || (Paths.runtime !== "" && e?.image.indexOf("file://" + Paths.runtime) === 0);
        if (!e || !e.inList || !passing)
            return;
        const path = cacheDir + "/" + e.key + ".png";
        item.grabToImage(r => {
            if (r.saveToFile(path)) {
                e.image = "file://" + path;
                root.save();
            }
        });
    }

    // ---- kept on disk: the list and do not disturb ----

    StateDir {
        id: state
        part: "notifications"
    }
    // The history holds chat text and one-time codes: the folder 0700, its files 0600 before they
    // are read or written (an atomic rewrite keeps the mode).
    property bool secured: false
    Process {
        running: state.ready
        command: ["sh", "-c", "umask 077; cd \"$1\" && chmod 700 . && touch history.json state.json && chmod 600 history.json state.json", "sh", state.dir]
        onExited: root.secured = true
    }
    FileView {
        id: historyFile
        path: root.secured ? state.file("history.json") : ""
        printErrors: false
        atomicWrites: true
        onLoaded: root.restore(text())
        onLoadFailed: root.restore("[]")
    }
    FileView {
        id: stateFile
        path: root.secured ? state.file("state.json") : ""
        printErrors: false
        atomicWrites: true
        onLoaded: {
            try {
                const s = JSON.parse(text());
                root.dnd = !!s.dnd;
                root.dndUntil = Number(s.dndUntil) || 0;
                root.quietSkipEnd = Number(s.quietSkipEnd) || 0;
            } catch (e) {}
        }
    }
    property bool restored: false
    function restore(text) {
        if (restored)
            return;
        restored = true;
        let saved = [];
        try {
            saved = JSON.parse(text);
        } catch (e) {}
        if (!conf.keepAfterRestart)
            saved = [];
        for (const s of N.prune(Array.isArray(saved) ? saved : [], historyMax, conf.historyDays, Date.now())) {
            if (byKey[s.key])
                continue;
            const e = entryComp.createObject(root, Object.assign({}, s, { inList: true, kept: true, image: s.image || "" }));
            byKey[e.key] = e;
            list.append({ key: e.key });
        }
        countUnread();
        sweepPictures();
    }
    // Pictures no entry names any more (an entry left out by the history's limits, a critical one,
    // the list not kept after a restart) are removed once the history is read; only forget()
    // removes one later.
    function sweepPictures() {
        const keep = Object.keys(byKey).map(k => k + ".png");
        sweeper.command = ["sh", "-c", 'cd "$1" 2>/dev/null || exit 0; shift; for f in *.png; do [ -e "$f" ] || continue; case " $* " in *" $f "*) ;; *) rm -f -- "$f" ;; esac; done', "sh", cacheDir].concat(keep);
        sweeper.running = true;
    }
    Process {
        id: sweeper
    }
    // Not before the file was read (or found missing): never write a short list over it.
    Timer {
        id: saveTimer
        interval: 500
        onTriggered: {
            if (!root.restored)
                restart();
            else
                historyFile.setText(JSON.stringify(N.onDisk(root.entries(root.list), root.conf.keepAfterRestart)) + "\n");
        }
    }
    function save() {
        changed();
        if (secured)
            saveTimer.restart();
    }
    function saveState() {
        if (secured)
            stateFile.setText(JSON.stringify({ dnd: dnd, dndUntil: dndUntil, quietSkipEnd: quietSkipEnd }) + "\n");
    }

    readonly property AppInfo apps: AppInfo {}
    // Loads the desktop entries at the start: the first notification's rule may name its app as shown.
    readonly property int entryCount: DesktopEntries.applications.values.length
    Component {
        id: entryComp
        NotifEntry {}
    }
}
