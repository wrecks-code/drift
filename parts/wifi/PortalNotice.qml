import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit/services"
import "../../kit/launch"
import "../../kit/services/network.js" as N
import "../../kit/qs/notify.js" as Notify

// The captive portal notice (hotel, train): when NetworkManager's connectivity check lands on a
// sign-in page, one notification "Sign in to <network>"; a click on it (or its button) opens the
// page in the default browser. Once per network while it stays behind its portal. Run once, by
// the Drift bar (SecretPrompt.qml); Quick Settings' Wi-Fi page has the same as a row. The
// notification goes through the freedesktop interface (kit/qs/notify.js), like any app's.
Item {
    id: root

    // What to judge ({ portal, portalName, portalCommand }): the Network service; the headless
    // test hands in a fake one.
    property var source: Network
    // The command that shows the notification and prints the action clicked; what opens the page.
    property var command: m => Notify.args({ icon: "network-wireless", actions: { default: "Open", open: "Sign in" }, summary: m.summary, body: m.body })
    // In its own scope (Launch.app): the browser outlives a restart of the bar.
    property var open: cmd => Launch.app(cmd, "portal")

    property var state: ({
            notified: ""
        })
    // What went out, newest last; for the test.
    property var sent: []

    function check() {
        const r = N.portalStep(state, !!source?.portal, source?.portalName ?? "");
        state = r.state;
        if (r.send)
            send(source.portalName);
    }
    function send(name) {
        const m = N.portalMessage(name);
        sent = sent.concat([name]);
        proc.createObject(root, {
            command: command(m)
        }).running = true;
    }

    readonly property bool portal: !!source?.portal
    readonly property string name: source?.portalName ?? ""
    onPortalChanged: check()
    onNameChanged: check()
    Component.onCompleted: check()

    Component {
        id: proc
        Process {
            stdout: SplitParser {
                onRead: line => {
                    // A click while the portal is still there (an old notice after signing in does nothing).
                    if ((line.trim() === "default" || line.trim() === "open") && root.portal)
                        root.open(root.source.portalCommand);
                }
            }
            onExited: destroy()
        }
    }
}
