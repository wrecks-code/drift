import QtQuick
import Quickshell
import Quickshell.Io
import qs.notifications

// The bar reloading while drift-notifications goes away at the same moment (`drift update` does
// both). Started by shell.qml as a Quickshell of its own, over a stand-in hub in another
// process, because the bug needs a peer that closes after the new generation has loaded: the old
// generation's Socket then reports PeerClosed into a NotifLink that is already gone.
// Generation 1 connects, closes the hub and reloads; generation 2 ends the run. The parent reads
// this process's log for "NotifLink" warnings.
ShellRoot {
    Item {
        id: t
        readonly property string dir: Quickshell.env("DRIFT_RELOAD_DIR")
        // Read by the bar's side of the link, as the bar does.
        readonly property bool linked: NotifLink.connected

        Component {
            id: procComp
            Process {
                onExited: destroy()
            }
        }
        function sh(cmd) {
            procComp.createObject(t, { command: ["sh", "-c", cmd], running: true });
        }
        Process {
            id: gen
            command: ["sh", "-c", "if [ -e " + t.dir + "/gen2 ]; then echo two; else touch " + t.dir + "/gen2; echo one; fi"]
            stdout: StdioCollector {
                id: genOut
                onStreamFinished: t.start(String(genOut.text).trim())
            }
        }
        function start(g) {
            if (g === "one") {
                // Its pid, not its name: a name matches the hub of another run of the suite.
                sh("echo $$ >" + dir + "/hub.pid; exec python3 -c 'import socket, sys, time; s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen(); c = s.accept()[0]; time.sleep(60)' " + dir + "/hub.sock");
                step.interval = 2500;
                step.fn = () => {
                    console.log("RELOAD-TEST linked before: " + NotifLink.connected);
                    sh("kill $(cat " + dir + "/hub.pid)");
                    Quickshell.reload(false);
                };
            } else {
                step.interval = 1500;
                step.fn = () => {
                    console.log("RELOAD-TEST done");
                    Qt.exit(0);
                };
            }
            step.start();
        }
        Timer {
            id: step
            property var fn: null
            onTriggered: fn()
        }
        Component.onCompleted: gen.running = true
    }
}
