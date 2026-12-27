import QtQuick
import Quickshell.Io
import "../../kit"
import "../../kit/qs"

// Sharing text with one paired machine (drift-clip-share), for the settings page. Unpaired: one
// machine shows a code, the other one takes it. The code is only ever in this window and in the
// helper's memory; a typed one goes to the helper on stdin. Closing the page ends a pairing that waits.
QtObject {
    id: share

    required property bool on
    readonly property string tool: Paths.tool("drift-clip-share")
    readonly property string paired: known.data?.paired ?? ""
    property bool connected: false
    property string code: ""
    property string showFailure: ""
    property string joinFailure: ""

    onOnChanged: {
        if (on)
            known.refresh();
        else
            showing.running = false;
    }

    readonly property DriftHelper known: DriftHelper {
        command: [share.tool, "status"]
        runAtStart: share.on
    }
    readonly property RuntimeDir runtime: RuntimeDir {
        name: "clip-share"
    }
    // Written by the service while it runs; it goes when the service ends, after an unpairing too.
    readonly property LiveFile state: LiveFile {
        path: share.runtime.file("status.json")
        onRead: text => {
            try {
                share.connected = JSON.parse(text).connected === true;
            } catch (e) {
                share.connected = false;
            }
        }
        onGone: {
            share.connected = false;
            if (share.on)
                share.known.refresh();
        }
    }

    function heard(line) {
        let m = {};
        try {
            m = JSON.parse(line);
        } catch (e) {}
        if (m.code)
            code = m.code;
        if (m.paired)
            known.refresh();
        return m.failed ?? "";
    }

    readonly property Process showing: Process {
        command: [share.tool, "show"]
        stdout: SplitParser {
            onRead: line => share.showFailure = share.heard(line)
        }
        onRunningChanged: if (!running)
            share.code = ""
    }
    readonly property Process joining: Process {
        property string typed: ""
        command: [share.tool, "join"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => share.joinFailure = share.heard(line)
        }
        onStarted: {
            write(typed + "\n");
            typed = "";
        }
    }
    function join(text) {
        if (text.trim() === "" || joining.running)
            return;
        joinFailure = "";
        joining.typed = text.trim();
        joining.running = true;
    }
}
