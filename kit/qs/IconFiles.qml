pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import "iconfiles.js" as Files

// The image source for an app icon, shared by everything that shows one. Mostly
// Quickshell.iconPath, the icon theme through Qt. For an icon whose large picture Qt never picks
// (iconfiles.js: only in a scaled hicolor folder like 256x256@2, or in one the hicolor index.theme
// does not list) and that the icon theme has no own picture for, the file itself, so it is drawn
// sharp at any size instead of a small picture scaled up. The same for the icon of an app installed
// while this process runs: Qt does not find it any more (iconfiles.js). Read once when first used
// and again when the installed apps change (a new app brings its icons); an icon that comes after
// its app is waited for, by inotify and only until a minute passes without one.
Singleton {
    id: root

    // icon name -> the larger file
    property var files: ({})
    property bool again: false
    // The icon names of the installed apps at the last read; null before there are any.
    property var known: null
    // New apps' icons Qt has no picture for, and those of them that have no file yet either.
    property var late: []
    property var awaited: []

    // Like Quickshell.iconPath(name, fallback): the icon's source, the fallback icon's when the
    // theme has none.
    function source(name, fallback) {
        const f = files[name];
        return f ? "file://" + f : Quickshell.iconPath(name ?? "", fallback ?? "");
    }

    // A desktop entry's Icon= (a theme name or a path) as a source, a generic app icon when the theme
    // has none; "" for no icon.
    function entrySource(icon) {
        return !icon ? "" : icon.startsWith("/") ? "file://" + icon : source(icon, "application-x-executable");
    }

    // Like Quickshell.iconPath(name, true): "" when there is no such icon.
    function path(name) {
        const f = files[name];
        return f ? "file://" + f : Quickshell.iconPath(name ?? "", true);
    }

    function read() {
        if (list.running || check.running) {
            again = true;
            return;
        }
        list.running = true;
    }

    Component.onCompleted: read()

    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() {
            root.read();
        }
    }

    Process {
        id: list
        command: ["sh", "-c", Files.listScript]
        onRunningChanged: root.done()
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.split("\n");
                const larger = Files.larger(lines);
                const names = Object.keys(larger);
                const theme = Quickshell.env("QS_ICON_THEME") ?? "";
                const missed = root.missed(lines);
                if (names.length === 0 || theme === "") {
                    root.files = Object.assign(larger, missed);
                    return;
                }
                check.missed = missed;
                check.larger = larger;
                check.command = ["sh", "-c", Files.themeScript, "sh", theme].concat(names);
                check.running = true;
            }
        }
    }

    Process {
        id: check
        property var larger: ({})
        property var missed: ({})
        stdout: StdioCollector {
            onStreamFinished: {
                const out = Object.assign({}, check.larger);
                for (const name of text.split("\n"))
                    delete out[name];
                root.files = Object.assign(out, check.missed);
            }
        }
        onRunningChanged: root.done()
    }

    // The files of new apps' icons Qt has none for; one without a file is waited for. Only a new name
    // is asked for: asking Qt for every app's icon holds the surface up (0.8 ms each).
    function missed(lines) {
        const icons = [...new Set(DesktopEntries.applications.values.map(a => a.icon).filter(i => i && !i.startsWith("/")))];
        const fresh = known === null ? [] : icons.filter(i => !known.includes(i) && Quickshell.iconPath(i, true) === "");
        late = late.filter(i => icons.includes(i) && !fresh.includes(i)).concat(fresh);
        const out = Files.found(lines, late);
        awaited = late.filter(i => !out[i] && (awaited.includes(i) || fresh.includes(i)));
        if (icons.length > 0)
            known = icons;
        if (awaited.length === 0)
            watch.running = false;
        else if (!watch.running)
            watch.start();
        else if (awaited.some(i => !watch.names.includes(i)))
            // Its end starts one for all of them.
            watch.running = false;
        return out;
    }

    Process {
        id: watch
        property var names: []
        function start() {
            names = root.awaited;
            command = ["sh", "-c", Files.watchScript, "sh", Files.watchFor(names)];
            running = true;
        }
        // What came before the watch stood is not told: one more look.
        stderr: SplitParser {
            onRead: line => {
                if (line.startsWith("Watches established"))
                    root.read();
            }
        }
        // 0: something came; 2: nothing did for a minute; anything else but our own stop: no watch here.
        onExited: (code, status) => {
            if (code === 0 || root.awaited.some(i => !names.includes(i)))
                settled.restart();
            else
                root.awaited = [];
        }
    }
    // A picture is there before it is written to its end, and an app brings it in several sizes.
    Timer {
        id: settled
        interval: 300
        onTriggered: root.read()
    }

    // A read asked for while one ran: once both steps are over.
    function done() {
        if (again && !list.running && !check.running) {
            again = false;
            Qt.callLater(read);
        }
    }
}
