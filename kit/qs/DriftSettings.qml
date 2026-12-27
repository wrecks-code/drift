pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "settings.js" as DS
import "ui-defaults.js" as UI
import "store.js" as Store
import "palette.js" as P
import "region-dates.js" as Dates

// Everything the Quickshell parts, the bar widgets and the settings pages of Drift read, in one
// place: the parts' stores, "Reduce motion" (Appearance) and the theme colours
// (~/.config/drift/colors.json: a fixed palette, matugen's roles). All live: every writer (this one
// and the Python side) replaces the file atomically (a new file renamed over it), and the watches
// survive that (tests/qml/settings.qml).
//
// The settings store: ~/.config/drift/settings.json, an object keyed by store id plus "$version"
// (the migration stamp: kept as read).
// Every Drift process reads it and every page of the settings app writes it through `set()`. A
// missing file is an empty store; the first `set()` creates it. A file that is there but cannot be
// read or does not parse is never written over: `problem` says why (the settings app shows it).
Singleton {
    id: root

    readonly property string home: Paths.home

    readonly property string driftPath: Paths.config + "/settings.json"
    // `drift settings keep <text>` keeps the file as it was before a write
    // (~/.local/state/drift/settings/, `drift settings restore` puts one back).
    readonly property string drift: Paths.tool("drift")
    // When this process last handed a version to it: a slider drag keeps the state before it, not
    // every step (drift keeps at most one a minute anyway; this spares the process per step).
    property real keptAt: 0

    readonly property string lockPath: Paths.config + "/.lock"

    // What every part reads: the last good parse of the file (empty while it is missing), with the
    // values set() still waits to write on top.
    property var stores: ({})
    // The last good parse of the file itself.
    property var stored: ({})
    // Why changes are not saved right now ("" when they are): the file does not parse or cannot be read.
    property string problem: ""
    readonly property string broken: "settings.json has an error (a hand edit?), so changes are not saved. Fix the file, or put a good version back with `drift settings restore`."
    readonly property string unreadable: "settings.json cannot be read, so changes are not saved. `drift doctor` says why."
    // Values set() took and has not written yet: while a Python writer holds the lock, or while a
    // value row is being dragged (`editing`): [[id, key, value], …].
    property var pending: []
    property real waitingSince: 0
    // Value rows being dragged right now (`beginEditing()` / `endEditing()`): their steps show at
    // once and reach the file at most every `editWriteMs`, and once more at the end.
    property int editing: 0
    readonly property int editWriteMs: 100
    // The changes this process made, for Ctrl+Z in the settings app, newest last, at most
    // `historyLimit`: { changes: [[id, key, before, after], …], label }. `before` undefined: the key
    // was unset. A drag (`beginEditing` … `endEditing`) is one entry. `recorded(entry)` follows a new one.
    property var undoStack: []
    property var redoStack: []
    readonly property int historyLimit: 50
    property var dragEntry: null
    property bool replaying: false
    signal recorded(var entry)
    // Whole-file writes this process made (the tests count them: one per change).
    property int writes: 0
    readonly property bool reduceMotion: stores.driftStyle?.reduceMotion === true || stores.driftStyle?.reduceMotion === "true"
    property var theme: ({})

    // The one read path for a store's settings, live: bind
    // `DS.read(DriftSettings.store(id), D.defaults)` to get them typed. Old ids and renamed,
    // moved or removed keys (part.json `migrations`) are `drift migrate`'s job, not this store's.
    function store(id) {
        return stores[id] ?? {};
    }

    // Store one value (as the page's row gives it) in ~/.config/drift/settings.json: the whole
    // object is written again, atomically, from the file as it is right now, so a write from
    // another process is never lost. false when nothing could be written (`problem` says why).
    function set(id, key, value) {
        return setMany([[id, key, value]]);
    }

    // Several values in one write ([[id, key, value], …]): a reset of several keys, a widget moved
    // between bar zones. Watchers never see the state between them.
    function setMany(changes) {
        if (!replaying)
            record(changes);
        const next = pending.filter(([i, k]) => !changes.some(([ci, ck]) => ci === i && ck === k));
        pending = next.concat(changes);
        if (editing > 0) {
            stores = withPending(stored);
            if (!editTimer.running)
                editTimer.start();
            return problem === "";
        }
        return flush();
    }

    // A drag of a value row starts and ends: between the two, set() writes at most every
    // `editWriteMs`, and the version kept is the state before the drag.
    function beginEditing() {
        editing++;
    }
    function endEditing() {
        editing = Math.max(0, editing - 1);
        if (editing === 0) {
            dragEntry = null;
            editTimer.stop();
            flush();
        }
    }

    // Calls `done(lost)` once every value set() took (here and in DriftSession) is in its file;
    // the settings app waits for it before it quits. `lost` is true when a write was given
    // up (a file that does not parse or cannot be read, or a lock that never came free).
    function whenSaved(done) {
        editing = 0;
        editTimer.stop();
        flush();
        DriftSession.flush();
        const since = Date.now();
        const poll = Qt.createQmlObject("import QtQuick; Timer { interval: 50; repeat: true; running: true }", root);
        poll.triggered.connect(() => {
            const left = pending.length + Object.keys(DriftSession.pending).length;
            if (left === 0 || Date.now() - since > Store.lockWaitMs + 1000) {
                poll.stop();
                poll.destroy();
                const lost = left > 0 || problem !== "" || DriftSession.problem !== "";
                if (lost)
                    console.warn("drift: a settings change was not saved: " + (problem || DriftSession.problem || "the lock stayed held"));
                done(lost);
            }
        });
    }

    // Writes what set() took, merged into the file as it is now. Waits while a Python writer
    // holds the lock (kit/qs/store.js).
    function flush() {
        if (pending.length === 0)
            return true;
        if (Store.lockHeld(root, lockPath)) {
            if (waitingSince === 0 || Date.now() - waitingSince < Store.lockWaitMs) {
                if (waitingSince === 0)
                    waitingSince = Date.now();
                stores = withPending(stored);
                retry.restart();
                return true;
            }
            console.warn("drift: the settings lock stayed held for " + Store.lockWaitMs / 1000 + " s, writing anyway");
        }
        waitingSince = 0;
        // Read the file itself first: a missed watch event must not let it overwrite newer values
        // with an old copy (with two copies of this singleton in one process, Quickshell 0.3.2,
        // only one of them heard the file change). A fresh reader: the watching
        // one answers reload() a moment later, so a second set() right after the first (a layout
        // edit that changes two zones, a reset of several keys) would undo the first.
        const now = Store.readNow(root, driftPath);
        let base = {};
        // The file's stamp: the migration step `drift migrate` brought it to. Kept as read;
        // only `drift migrate` raises it (bin/drift_lib/settings.py, stamp_of).
        let stamp = 1;
        if (now.failed)
            return refuse(unreadable, "");
        if (now.text.trim() !== "") {
            base = parse(now.text, driftPath);
            if (base === undefined)
                return refuse(broken, now.text);
            const v = base["$version"];
            if (Number.isInteger(v) && v >= 1)
                stamp = v;
            delete base["$version"];
        }
        stored = base;
        stores = withPending(base);
        pending = [];
        problem = "";
        write(now.text, JSON.stringify(Object.assign({ "$version": stamp }, stores), null, 2) + "\n");
        return true;
    }

    // `store` with the values set() still waits to write on top; undefined unsets a key (an undo
    // back to a key that was not there).
    function withPending(store) {
        const next = Object.assign({}, store);
        for (const [id, key, value] of pending) {
            const group = Object.assign({}, next[id] ?? {});
            if (value === undefined)
                delete group[key];
            else
                group[key] = value;
            next[id] = group;
        }
        return next;
    }

    // One change into the history: the values before it as everything reads them now.
    // Steps of a drag go into the drag's one entry; a change to the same value is none.
    function record(changes) {
        const items = changes.map(([id, key, value]) => [id, key, stores[id]?.[key], value]);
        if (editing > 0 && dragEntry !== null) {
            for (const item of items) {
                const had = dragEntry.changes.find(c => c[0] === item[0] && c[1] === item[1]);
                if (had)
                    had[3] = item[3];
                else
                    dragEntry.changes.push(item);
            }
            return;
        }
        if (items.every(c => JSON.stringify(c[2]) === JSON.stringify(c[3])))
            return;
        const entry = { changes: items, label: "" };
        if (editing > 0)
            dragEntry = entry;
        undoStack = undoStack.concat([entry]).slice(-historyLimit);
        redoStack = [];
        recorded(entry);
    }

    // Ctrl+Z / Ctrl+Shift+Z: the last change put back, or made again, through the same
    // write as any other (lock, version kept). The entry, or null when there is none.
    function undo() {
        return replay(undoStack, false);
    }
    function redo() {
        return replay(redoStack, true);
    }
    function replay(from, forward) {
        if (from.length === 0)
            return null;
        const entry = from[from.length - 1];
        if (forward) {
            redoStack = redoStack.slice(0, -1);
            undoStack = undoStack.concat([entry]);
        } else {
            undoStack = undoStack.slice(0, -1);
            redoStack = redoStack.concat([entry]);
        }
        replaying = true;
        setMany(entry.changes.map(c => [c[0], c[1], forward ? c[3] : c[2]]));
        replaying = false;
        return entry;
    }

    // Nothing written: the values go back to the file's last good ones, and text that does not
    // parse is kept (`drift settings keep` puts it beside the versions as broken-<date>-<time>.txt).
    function refuse(why, text) {
        pending = [];
        waitingSince = 0;
        problem = why;
        stores = stored;
        if (text !== "")
            Quickshell.execDetached([drift, "settings", "keep", "--", text]);
        console.warn("drift: " + why);
        return false;
    }

    // The one place the file is written: `before` is its text as read just now. A write that
    // changes it keeps `before` as a version first (the text goes along, so the order of the two
    // processes does not matter).
    function write(before, after) {
        if (before === after)
            return;
        if (before !== "" && Date.now() - keptAt >= 60000) {
            keptAt = Date.now();
            Quickshell.execDetached([drift, "settings", "keep", "--", before]);
        }
        writer.setText(after);
        // When each key changed, for the sync between machines: dated after the write lands.
        Quickshell.execDetached([drift, "settings", "stamp"]);
        writes++;
    }

    // Motion config for Appear / motion.js, "Reduce motion" included.
    readonly property var motion: Object.assign({}, stores.driftStyle ?? {}, { reduceMotion: reduceMotion })

    // Shared look (Appearance → Look), defaults from parts/style/defaults.js (linked
    // here as ui-defaults.js).
    readonly property var uiConf: DS.read(stores.driftStyle ?? {}, UI.defaults)
    readonly property string panelStyle: uiConf.panelColor
    readonly property real panelOpacity: uiConf.panelOpacity / 100
    readonly property real cornerScale: uiConf.cornerRounding / 100
    readonly property bool shadow: uiConf.shadow
    // "Darken the screen behind panels", 0..1: what every panel that takes over a monitor
    // (launcher, overview, clipboard, power menu, password prompts) lays over the screen.
    // The switcher comes and goes with a key held, so it takes a lighter share.
    readonly property real dim: uiConf.dim / 100
    readonly property real dimLight: dim * 0.4
    // Text of every Drift surface.
    readonly property string font: uiConf.font
    // Numbers and codes that must not jump (a PIN, a clock in a list, a code to compare).
    readonly property string monoFont: uiConf.monoFont
    // The one language of weekday and month names (drift · Region & Location, "Language of dates"):
    // the system's, or English whatever the system says. Every date in Drift uses it.
    readonly property var dateLocale: Dates.locale(stores.driftRegion)
    // The one time format (Region & Location → Time format): 12 h or 24 h for every time Drift
    // shows. kit/bar/clock.js reads it (an unknown value is 24 h); `timeLook` is what Clock.time takes
    // outside a bar widget (which has both in its `look`).
    readonly property string timeFormat: stores.driftRegion?.timeFormat ?? ""
    readonly property var timeLook: ({ timeFormat: timeFormat, locale: dateLocale })
    // The panel colour is a palette role: "dark" the surface (the bar's own colour), "theme" the
    // surface container one step lighter.
    readonly property color panelBase: P.role(theme, panelStyle === "theme" ? "surface_container" : "surface")
    readonly property color panel: Qt.alpha(panelBase, panelOpacity)
    // Same panel, a touch more solid for small things on busy backgrounds (tooltips, menus).
    readonly property color panelSolid: Qt.alpha(panelBase, Math.min(1, panelOpacity + 0.04))

    function parse(text, what) {
        try {
            const j = JSON.parse(text);
            if (j && typeof j === "object" && !Array.isArray(j))
                return j;
        } catch (e) {}
        console.warn("drift: cannot parse " + what + ", keeping the last values");
        return undefined;
    }
    function takeDrift(text) {
        const j = parse(text, driftPath);
        if (j === undefined) {
            problem = broken;
            return;
        }
        delete j["$version"];
        stored = j;
        stores = withPending(j);
        problem = "";
    }

    // Loaded blocking, so the first read already has the stored values (no flash of defaults
    // in the bar). Only its watch is used after that: a change is read by a fresh blocking reader
    // (`take()`), never by reload(). Quickshell's reload() starts a read and then replaces the
    // file watcher, dropping the old one's unread events: a change in between (settings.json
    // removed right after a write, on a busy machine) was never reported, the store kept the old
    // values. Without reload() the one watcher lives on (Quickshell adds the path
    // again itself after a rename or a removal), and the read comes after its event.
    FileView {
        id: driftFile
        path: root.driftPath
        blockLoading: true
        // live-exempt: the settings store's own reader, LiveFile's way plus the writes it holds back
        watchChanges: true
        printErrors: false
        onFileChanged: root.take()
    }

    // The store as the file is now. Gone: an empty store. There but unreadable: the last values stay.
    function take() {
        const now = Store.readNow(root, driftPath);
        if (now.failed) {
            problem = unreadable;
        } else if (!now.exists) {
            stored = {};
            stores = withPending({});
            problem = "";
        } else {
            takeDrift(now.text);
        }
    }

    Timer {
        id: retry
        interval: 100
        onTriggered: root.flush()
    }

    // While a value row is dragged: one write per `editWriteMs` at most.
    Timer {
        id: editTimer
        interval: root.editWriteMs
        onTriggered: root.flush()
    }

    // text() waits for the blocking load, so the first read has the stored values.
    Component.onCompleted: {
        const drift = driftFile.text();
        if (drift !== "")
            takeDrift(drift);
    }

    FileView {
        id: writer
        path: root.driftPath
        preload: false
        atomicWrites: true
        blockWrites: true
        printErrors: false
    }

    // ~/.config/drift must exist for the first write (a fresh machine).
    Process {
        running: true
        command: ["mkdir", "-p", Paths.config]
    }

    LiveFile {
        path: Paths.config + "/colors.json"
        onRead: text => {
            try {
                const j = JSON.parse(text);
                root.theme = j.colors?.[j.mode] ?? j.colors?.dark ?? {};
            } catch (e) {
                console.warn("drift: cannot parse colors.json", e);
            }
        }
    }
}
