import QtQuick
import Quickshell
import Quickshell.Io

// The one `drift apply` that follows settings.json: on every change of the file, whoever
// made it (a settings page, a restore, a hand edit, the CLI), once the store rests. `--if-changed`
// leaves it at that when no setting an apply reads changed, so the bar and the settings app may
// both run one (the apply lock takes them one after the other). What it said lands in
// state/apply/problems.json, which every page's DriftApply shows.
QtObject {
    id: root

    readonly property string drift: Paths.tool("drift")
    // The store as last seen: set once, not bound, or it would follow the store before the
    // watch below compares.
    property string seen: ""
    Component.onCompleted: seen = JSON.stringify(DriftSettings.stored)
    // A change came while a run was going: one more run after it.
    property bool again: false
    // The settings shared between machines: `drift settings sync` 30 s after the store
    // rests, and once after start (the session's). Only the bar's runs it; without a repo set up
    // the sync says so and does nothing.
    property bool syncs: false
    readonly property Timer syncLater: Timer {
        interval: 30000
        running: root.syncs
        onTriggered: {
            if (root.syncProc.running)
                restart();
            else
                root.syncProc.running = true;
        }
    }
    readonly property Process syncProc: Process {
        command: [root.drift, "settings", "sync", "-q"]
    }

    readonly property var watch: Connections {
        target: DriftSettings
        function onStoredChanged() {
            const now = JSON.stringify(DriftSettings.stored);
            if (now !== root.seen) {
                root.seen = now;
                root.later.restart();
                if (root.syncs)
                    root.syncLater.restart();
            }
        }
    }
    // A slider drag writes a few times a second: apply once the store rests.
    readonly property Timer later: Timer {
        interval: 400
        onTriggered: {
            if (root.proc.running)
                root.again = true;
            else
                root.proc.running = true;
        }
    }
    readonly property Process proc: Process {
        command: [root.drift, "apply", "--reload", "--if-changed", "-q"]
        onExited: {
            if (root.again) {
                root.again = false;
                root.later.restart();
            }
        }
    }
}
