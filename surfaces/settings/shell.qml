import QtQuick
import "kit/qs"
import "kit/motion"
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "kit/qs/bar-geometry.js" as Geo
import "kit/qs/settings.js" as DS
import "parts/hypr/defaults.js" as HyprD
import "fit.js" as Fit

// drift · Settings: one window with every Drift settings page, started on demand by
// `drift settings [store id]` (drift-settings.service, app id drift-settings) and gone when the
// window closes. The page to open first is in $XDG_RUNTIME_DIR/drift/settings/open (written by
// `drift settings` before the start; a second line: words of a row on it); a running app gets
// `open` or `find` over IPC.
SurfaceShell {
    id: shell

    // Quits once every change is in settings.json (a Python writer may hold the lock right now);
    // the window goes at once.
    property bool quitting: false
    function quit() {
        if (quitting)
            return;
        quitting = true;
        if (unkept)
            keepSize();
        win.visible = false;
        DriftSettings.whenSaved(() => Qt.quit());
    }

    RuntimeDir {
        id: runDir
        name: "settings"
    }
    FileView {
        id: request
        // Not `file("open")`: that is empty until `ready`, and App reads this as it is made. Whoever
        // wrote it made the folder.
        path: runDir.dir + "/open"
        blockLoading: true
        printErrors: false
    }

    // The window's size (fit.js): what the user last gave it on a monitor of this size, and
    // never more than the work area of the monitor it opens on. It is shown once Hyprland's
    // monitors are read, or at the plain size if they cannot be.
    property var monitor: null
    // The size it opened with; { 0, 0 } once the user has given it another.
    property size openedAs: Qt.size(0, 0)
    property bool sized: true
    // A drag not kept yet: not at rest, or Hyprland has not said where the window is.
    property bool unkept: false
    HyprQuery {
        what: ["monitors"]
        running: true
        onDone: r => {
            shell.monitor = Fit.focused(r?.monitors);
            const s = Fit.size(shell.monitor, Geo.outerGap(DS.read(DriftSettings.store("driftHypr"), HyprD.defaults)), Fit.read(sizes.text()));
            shell.openedAs = Qt.size(s.width, s.height);
            win.implicitWidth = s.width;
            win.implicitHeight = s.height;
            win.visible = true;
        }
    }
    StateDir {
        id: stateDir
        part: "settings"
    }
    FileView {
        id: sizes
        path: stateDir.dir + "/window.json"
        blockLoading: true
        blockWrites: true
        atomicWrites: true
        printErrors: false
    }
    // A drag has come to rest: where the window is now, and whether its size is the user's.
    function windowSized() {
        if (quitting || !win.visible || (win.width === openedAs.width && win.height === openedAs.height))
            return;
        openedAs = Qt.size(0, 0);
        unkept = true;
        resized.restart();
    }
    Timer {
        id: resized
        interval: 300
        onTriggered: whereNow.run()
    }
    HyprQuery {
        id: whereNow
        what: ["clients", "monitors"]
        onDone: r => {
            const at = Fit.place(r?.clients, r?.monitors);
            if (!at || shell.quitting)
                return;
            shell.monitor = at.monitor;
            shell.sized = at.sized;
            shell.keepSize();
        }
    }
    function keepSize() {
        unkept = resized.running;
        if (sized && win.width > 0 && win.height > 0)
            sizes.setText(JSON.stringify(Fit.keep(Fit.read(sizes.text()), monitor, win.width, win.height)) + "\n");
    }

    // window-exempt: the settings app's own window: an app that the compositor opens and closes, not a layer
    FloatingWindow {
        id: win
        title: "Drift Settings"
        visible: false
        implicitWidth: Fit.WANT.width
        implicitHeight: Fit.WANT.height
        minimumSize: Qt.size(Fit.LEAST.width, Fit.LEAST.height)
        onWidthChanged: shell.windowSized()
        onHeightChanged: shell.windowSized()
        color: Ui.surface
        onClosed: shell.quit()

        App {
            id: app
            anchors.fill: parent
            onCloseRequested: shell.quit()
            onCurrentChanged: alive.kick()
            Component.onCompleted: {
                // The page on the first line, the words of a row on it on the second.
                const [first, words] = request.text().split("\n");
                // None named: the page it was closed on.
                reopenLast = (first ?? "").trim() === "";
                if (!reopenLast)
                    find(first.trim(), words ?? "");
                if (first)
                    request.setText("");
            }
        }

        // Page cross-fades and hover fades can stall on a still screen without it: a moment after
        // a new page, a hover, a press or Tab.
        KeepAlive {
            id: alive
            area: app
        }
    }

    // qs -c settings ipc call settings open driftTime
    SurfaceIpc {
        target: "settings"
        function open(page: string): void {
            app.open(page);
            Hyprland.dispatch('hl.dsp.focus({ window = "class:^drift-settings$" })');
        }
        // qs -c settings ipc call settings find driftHypr "gaps": that page, at the row the words find.
        function find(page: string, words: string): void {
            app.find(page, words);
            Hyprland.dispatch('hl.dsp.focus({ window = "class:^drift-settings$" })');
        }
        function close(): void {
            shell.quit();
        }
        // Also the page it shows and the row or card a search ringed on it.
        function state(): string {
            return JSON.stringify({
                target: "settings",
                mapped: win.visible,
                shown: win.visible,
                screen: win.screen?.name ?? "",
                page: app.current,
                row: app.revealed?.text || app.revealed?.title || ""
            });
        }
    }
}
