import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"
import "parts/quickSettings"

// Headless test: Quick Settings' power page and the runner behind Lock and Suspend.
// Reboot, Log out and Power off hand the power menu's shortcut up and run nothing; Lock and
// Suspend are handed to whoever runs them, and a refusal there is a notification. systemctl,
// loginctl, hyprctl and notify-send are stand-ins that only log (tests/qml/power/stub).
ShellRoot {
    Item {
        id: t

        property var shortcuts: []
        property var asked: []
        property int closed: 0
        readonly property string home: Quickshell.env("HOME")

        TestRun {
            id: run
        }
        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        function rows() {
            const out = [];
            const walk = o => {
                if (!o)
                    return;
                if (o.clicked !== undefined && o.text !== undefined && o.modelData !== undefined)
                    out.push(o);
                for (const c of (o.children || []))
                    walk(c);
            };
            walk(page);
            return out;
        }
        function row(name) {
            return rows().find(r => r.text === name);
        }
        FileView {
            id: log
            path: t.home + "/calls.log"
            printErrors: false
        }
        function lines() {
            log.reload();
            log.waitForJob();
            return log.text().split("\n").filter(l => l !== "");
        }

        width: 400
        height: 600

        PowerPage {
            id: page
            width: 400
            screenName: "TEST-1"
            onMenuRequested: s => t.shortcuts = t.shortcuts.concat([s])
            onRunRequested: a => t.asked = t.asked.concat([a.id])
            onCloseRequested: t.closed++
        }
        PowerActions {
            id: acts
        }

        Process {
            id: prep
            running: true
            command: ["sh", "-c", 'd=$(dirname "$(command -v systemctl)"); cp "$d/systemctl" "$d/notify-send"']
        }

        // Each step waits for what it checks: the stand-in in place, the runner done, the notification.
        Component.onCompleted: run.steps([[() => !prep.running && t.row("Reboot") !== undefined, () => {
                    for (const [name, id] of [["Log out", "logout"], ["Reboot", "reboot"], ["Power off", "poweroff"]]) {
                        t.row(name)?.clicked();
                        t.check(name + " asks for the power menu on its monitor", t.shortcuts[t.shortcuts.length - 1] === "driftpower:select-" + id + "-TEST-1", t.shortcuts);
                    }
                    t.check("those three ran nothing themselves", t.asked.length === 0 && t.lines().filter(l => !l.startsWith("notify-send")).length === 0, t.lines());
                    t.row("Suspend")?.clicked();
                    t.check("Suspend is handed to the runner, no menu", t.asked.join() === "suspend" && t.shortcuts.length === 3, t.asked);
                    t.check("every click closes the popout", t.closed === 4, t.closed);
                    acts.run(acts.actions.find(a => a.id === "suspend"));
                }], [() => !acts.busy && t.lines().some(l => l.startsWith("systemctl ")), () => {
                    t.check("a good suspend notifies nothing", !t.lines().some(l => l.startsWith("notify-send")), t.lines());
                    Quickshell.execDetached(["sh", "-c", `echo 'Call to Suspend failed: Access denied' > "$HOME/fail-systemctl"`]);
                }], [() => failFile.exists(), () => {
                    acts.run(acts.actions.find(a => a.id === "suspend"));
                }], [() => t.lines().some(l => l.startsWith("notify-send ")), () => {
                    const n = t.lines().filter(l => l.startsWith("notify-send "));
                    t.check("a refused suspend is a notification", n.length === 1 && n[0].includes("Could not suspend") && n[0].includes("Not allowed"), n);
                }]])
        FileView {
            id: failFile
            path: t.home + "/fail-systemctl"
            printErrors: false
            function exists() {
                reload();
                waitForJob();
                return text() !== "";
            }
        }
    }
}
