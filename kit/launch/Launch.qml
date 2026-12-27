pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "launch.js" as L
import "../qs/notify.js" as Notify

// How every Drift surface starts an app: in its own systemd scope (app-drift-<app>-<rand>.scope),
// outside the surface's cgroup, so restarting the surface can't kill what it started
// (it once took a running game with it).
Singleton {
    id: launch

    // systemd-run older than 254 (Ubuntu 22.04: 249) rejects --expand-environment; asked once at
    // start, assumed present until the answer comes.
    property bool noExpand: true

    Process {
        running: true
        command: ["systemd-run", "--version"]
        stdout: StdioCollector {
            onStreamFinished: noExpand = L.supportsNoExpand(text)
        }
    }

    // Launch.app(entry | "entry.id" | ["cmd", "arg"], name?, failed?) -> whether anything was started.
    // A start that fails in its first second gives a notification and calls `failed()` (the dock
    // stops its bounce).
    function app(target, name, failed) {
        const cmd = L.command(target, Math.random().toString(36).slice(2, 8), name, noExpand);
        if (!cmd) {
            console.warn("launch: nothing to start for", JSON.stringify(target));
            return false;
        }
        watcher.createObject(launch, {
            command: L.watched(cmd),
            target: target,
            failed: failed ?? null
        });
        return true;
    }

    Component {
        id: watcher

        Process {
            property var target
            property var failed

            running: true
            onExited: code => {
                if (code !== 0) {
                    console.warn("launch:", JSON.stringify(target), "ended with", code, "in its first second");
                    const [summary, body] = L.failure(target, code);
                    Quickshell.execDetached(Notify.args({ icon: "dialog-error", summary: summary, body: body }));
                    if (failed)
                        failed();
                }
                destroy();
            }
        }
    }
}
