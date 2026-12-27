import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "kit/qs"
import "kit/launch"
import "desktop.js" as D
import "kit/qs/notify.js" as Notify

// The desktop menu's state without a window: where the right click was, whether it was on
// the empty desktop (one ask of Hyprland, desktop.js), and what a row runs once the menu has gone.
SurfaceState {
    id: root
    clickAppid: "driftdesktop"

    // The click, on its monitor.
    property point at: Qt.point(0, 0)
    // The panel's place and size on its monitor, for a right click on it (which moves nothing).
    property rect panelBox: Qt.rect(0, 0, 0, 0)

    // A right click, from the Hyprland bind: ask what is under the pointer, then answer().
    function askHyprland() {
        ask.run();
    }
    function openAt(name, x, y) {
        at = Qt.point(x, y);
        root.open(name);
    }
    // A right click: on the empty desktop the menu opens (or moves) there; elsewhere an open one closes.
    function answer(hit) {
        const b = root.panelBox;
        if (root.wanted && hit && hit.monitor === root.screenName && hit.x >= b.x && hit.x < b.x + b.width && hit.y >= b.y && hit.y < b.y + b.height)
            return;
        if (hit)
            openAt(hit.monitor, hit.x, hit.y);
        else if (root.wanted)
            root.close("a right click elsewhere");
    }

    // A row: the menu leaves and lets the keyboard go, then it runs.
    function keepWallpaper() {
        run(() => keep.running = true);
    }
    function run(fn) {
        root.closeThen(fn);
    }
    function launch(argv, name) {
        run(() => Launch.app(argv, name));
    }
    function settings(page) {
        launch([Paths.tool("drift"), "settings"].concat(page ? [page] : []), "settings");
    }

    HyprQuery {
        id: ask
        what: ["cursorpos", "monitors", "clients", "layers"]
        onDone: r => root.answer(D.emptyAt(r))
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (root.wanted && ["workspacev2", "activespecialv2", "openwindow"].includes(event.name))
                root.close(event.name);
        }
    }

    // "Keep this wallpaper": the script prints where it saved the picture.
    Process {
        id: keep
        command: [Paths.tool("drift-wallpaper"), "keep"]
        stdout: StdioCollector {
            id: kept
        }
        onExited: code => {
            const path = kept.text.trim();
            if (code === 0 && path !== "")
                Quickshell.execDetached(Notify.args({ icon: path, summary: "Wallpaper kept", body: "Saved as " + path.split("/").pop() }));
            else
                Quickshell.execDetached(Notify.args({ icon: "dialog-error", summary: "Wallpaper not kept", body: "There is no picture to keep" }));
        }
    }
}
