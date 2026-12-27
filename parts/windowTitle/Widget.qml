import QtQuick
import "../../kit/qs"

// drift · Window Title in the Drift bar: the focused window on this monitor; a click focuses it.
TitlePill {
    id: root

    property var bar: null

    readonly property AppInfo barApps: AppInfo {}
    readonly property Focused focusedData: Focused {
        conf: root.conf
        screen: root.bar?.screen ?? null
        apps: root.barApps
        onWanted: root.ask()
    }
    focused: focusedData

    // Hyprland's own monitors and clients, where Quickshell's objects miss a window. An
    // ask while one is open is asked again after it, so the answer is never older than the event.
    property bool askAgain: false
    function ask() {
        if (hyprQuery.running)
            askAgain = true;
        else
            hyprQuery.run();
    }
    HyprQuery {
        id: hyprQuery
        what: ["monitors", "clients"]
        running: true
        onDone: r => {
            if (r)
                root.focusedData.hypr = r;
            if (root.askAgain) {
                root.askAgain = false;
                hyprQuery.run();
            }
        }
    }

    function activate() {
        focusedData.activate();
    }
}
