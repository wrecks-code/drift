pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "store.js" as Store

// Drift's runtime state that isn't a setting: ~/.local/state/drift/session.json (wallpaper and its
// rotation, hidden tray icons, hidden audio devices, the last media player and
// brightness device, the weather location). Written by the settings pages and the parts through
// `set()`, read by the services and by drift-wallpaper. `drift migrate` imported it once from the old shell.
Singleton {
    id: root

    property string path: Paths.state + "/session.json"
    readonly property string lockPath: Paths.config + "/.lock"
    // Values set() took while a Python writer held the lock (kit/qs/store.js), written once it is free.
    property var pending: ({})
    property real waitingSince: 0

    property var values: ({})
    // Why session.json is not taken or not written ("" when all is well): a file that does
    // not parse, or holds something else than an object, keeps the last values; the settings app
    // shows it, the bar sends a notice when it is so at start (StoreNotice).
    property string problem: ""
    readonly property string broken: "session.json has an error, so the wallpaper, hidden tray icons and audio devices keep their last values and changes are not saved. Fix or remove ~/.local/state/drift/session.json."
    readonly property string unreadable: "session.json cannot be read, so changes to the wallpaper, hidden tray icons and audio devices are not saved."
    // Once the state folder exists; nothing is written before.
    property bool ready: false
    readonly property bool writable: ready

    function value(key, fallback) {
        const v = values[key];
        return v === undefined || v === null ? fallback : v;
    }

    // One value into session.json, merged into the file as it is now. false when nothing could be
    // written (the file is there but cannot be read or does not parse).
    function set(key, v) {
        return setMany({ [key]: v });
    }

    // Several values in one write ({ key: value, … }).
    function setMany(changes) {
        if (!writable)
            return false;
        pending = Object.assign({}, pending, changes);
        return flush();
    }

    function flush() {
        const keys = Object.keys(pending);
        if (keys.length === 0)
            return true;
        if (Store.lockHeld(root, lockPath) && (waitingSince === 0 || Date.now() - waitingSince < Store.lockWaitMs)) {
            if (waitingSince === 0)
                waitingSince = Date.now();
            values = Object.assign({}, values, pending);
            retry.restart();
            return true;
        }
        waitingSince = 0;
        const changes = pending;
        pending = {};
        // The file itself first, not the copy in memory: `drift migrate` may have created or filled
        // it while this process ran. A reader of its own: `file.reload()` can still hand back the
        // old text while a load the watch started is under way. No blockAllReads on `file`: it hid
        // deleted files from the watch.
        const now = Store.readNow(root, root.path);
        let base = {};
        if (now.failed) {
            console.warn("DriftSession: session.json cannot be read, nothing written");
            problem = unreadable;
            return false;
        }
        if (now.text.trim() !== "") {
            try {
                base = JSON.parse(now.text);
            } catch (e) {
                base = null;
            }
            if (!base || typeof base !== "object" || Array.isArray(base)) {
                console.warn("DriftSession: session.json unreadable, nothing written");
                problem = broken;
                return false;
            }
        }
        values = Object.assign(base, changes);
        file.write(JSON.stringify(values, null, 2) + "\n");
        return true;
    }

    // The common picture (no `monitor`), or one monitor's own (`monitor`: its key from
    // kit/qs/monitors.js; "" as `picture` drops it). Own pictures show while drift · Wallpaper is on
    // "One per monitor"; drift-wallpaper follows session.json.
    function setWallpaper(picture, monitor) {
        if (!monitor)
            return set("wallpaperPath", picture);
        const own = Object.assign({}, value("monitorWallpapers", {}));
        if (picture)
            own[monitor] = picture;
        else
            delete own[monitor];
        return set("monitorWallpapers", own);
    }

    // A monitor's own picture, or "" when it has none.
    function wallpaperOf(monitor) {
        const own = value("monitorWallpapers", {});
        return typeof own[monitor] === "string" ? own[monitor] : "";
    }

    // "Next picture" for DriftAction.command: drift-wallpaper's rotation (on awww).
    readonly property var nextWallpaperCommand: [Paths.tool("drift-wallpaper"), "next"]

    // Read now and on every change by a fresh reader; gone: nothing changes.
    LiveFile {
        id: file
        path: root.path
        onRead: text => root.takeText(text)
        onUnreadableChanged: if (unreadable)
            root.problem = root.unreadable
    }

    // Only a plain object is taken: `null` or a number parses too, and values[key] then throws in
    // every binding that reads the session. An empty file (being replaced) changes nothing.
    function takeText(t) {
        if (t.trim() === "")
            return;
        let j = null;
        try {
            j = JSON.parse(t);
        } catch (e) {}
        if (j && typeof j === "object" && !Array.isArray(j)) {
            values = j;
            problem = "";
        } else {
            console.warn("DriftSession: session.json is not an object, keeping the last values");
            problem = broken;
        }
    }

    Timer {
        id: retry
        interval: 100
        onTriggered: root.flush()
    }

    Process {
        running: true
        command: ["mkdir", "-p", root.path.replace(/\/[^/]*$/, "")]
        onExited: root.ready = true
    }
}
