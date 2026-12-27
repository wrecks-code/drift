import QtQuick
import Quickshell
import Quickshell.Io
import "power.js" as P
import "notify.js" as Notify

// The power actions this machine offers right now (power.js): Lock only with a locker installed.
// Hibernate only where logind says it can. `refresh()` asks again (a new package, a new swap). `run(a)` runs an action that needs no hold (Lock,
// Suspend) and tells the user in a notification when the system refuses it (power.js `failure`);
// the power menu, the launcher and Quick Settings all use it. `run(a, true)`: past logind's
// inhibitors (the power menu's "… anyway").
Scope {
    id: root

    property bool hyprlock: false
    property bool hibernate: false
    readonly property var actions: P.list({
        hyprlock: hyprlock,
        hibernate: hibernate
    })

    function refresh() {
        locker.running = true;
        hibernation.running = true;
    }

    readonly property bool busy: runner.running

    function run(a, anyway) {
        runner.start(a, !!anyway);
    }

    // The exit code and both outputs can arrive in any order: judged once it has all three.
    Process {
        id: runner
        property var action: null
        property int code: -1
        property int streams: 0
        function start(a, anyway) {
            if (running)
                return;
            action = a;
            code = -1;
            streams = 0;
            command = P.command(a, anyway);
            running = true;
        }
        function judge() {
            if (code < 0 || streams < 2 || !action)
                return;
            if (code !== 0) {
                const f = P.failure(action, code, runErr.text + "\n" + runOut.text);
                console.warn("power: " + action.id + " failed (" + code + "): " + f.body);
                Quickshell.execDetached(Notify.args({ icon: action.themeIcon ?? "dialog-error", summary: f.title, body: f.body }));
            }
            action = null;
        }
        stdout: StdioCollector {
            id: runOut
            onStreamFinished: {
                runner.streams++;
                runner.judge();
            }
        }
        stderr: StdioCollector {
            id: runErr
            onStreamFinished: {
                runner.streams++;
                runner.judge();
            }
        }
        onExited: c => {
            runner.code = c;
            runner.judge();
        }
    }

    Process {
        id: hibernation
        running: true
        command: P.CAN_HIBERNATE
        stdout: StdioCollector {
            onStreamFinished: root.hibernate = P.canHibernate(text)
        }
    }

    Process {
        id: locker
        running: true
        // DRIFT_LOCKER: the tests name a locker this machine doesn't have.
        command: ["sh", "-c", "command -v \"${DRIFT_LOCKER:-hyprlock}\""]
        onExited: code => root.hyprlock = code === 0
    }
}
