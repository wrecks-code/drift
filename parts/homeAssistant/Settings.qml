import QtQuick
import Quickshell.Io
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

// Home Assistant's notifications on this desktop. The address and the token typed here go to the
// helper on stdin and from there into the keyring; the page keeps neither.
DriftPage {
    id: page
    store: "driftHomeAssistant"
    defaults: D.defaults

    readonly property string tool: Paths.tool("drift-home-assistant")
    readonly property DriftHelper known: DriftHelper {
        command: [page.tool, "status"]
    }
    readonly property string name: known.data?.name ?? ""
    property string failure: ""

    // Written by the service: { connected, problem }; gone while it does not run.
    property var state: ({})
    readonly property RuntimeDir runtime: RuntimeDir {
        name: "home-assistant"
    }
    readonly property LiveFile stateFile: LiveFile {
        path: page.runtime.file("status.json")
        onRead: text => {
            try {
                page.state = JSON.parse(text);
            } catch (e) {
                page.state = {};
            }
        }
        onGone: page.state = {}
    }

    readonly property Process connecting: Process {
        property string typed: ""
        command: [page.tool, "connect"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                page.failure = JSON.parse(line).failed ?? "";
                if (page.failure === "")
                    token.value = "";
            }
        }
        onStarted: {
            write(typed + "\n");
            typed = "";
        }
        onRunningChanged: {
            if (!running)
                page.known.refresh();
        }
    }
    function signIn() {
        if (connecting.running)
            return;
        failure = "";
        connecting.typed = JSON.stringify({ url: address.value, token: token.value });
        connecting.running = true;
    }

    DriftCard {
        objectName: "haCard"

        DriftRow {
            objectName: "haDevice"
            visible: page.name !== ""
            iconName: page.state.connected ? "link" : "link_off"
            iconColor: page.state.connected ? Ui.primary : Ui.surfaceVariantText
            text: page.state.connected ? "Connected" : "Not connected"
            description: page.state.problem || (page.known.data?.service ?? "")

            DriftRemoveButton {
                what: "Disconnect"
                anchors.verticalCenter: parent.verticalCenter
                onConfirmed: page.known.change([page.tool, "disconnect"])
            }
        }
        DriftToggle {
            objectName: "haCall"
            page: page
            key: "call"
            visible: page.name !== ""
            description: "In one or not, muted or not; automations can mute you"
        }
        DriftFieldRow {
            id: address
            objectName: "haAddress"
            visible: page.known.loaded && page.name === ""
            text: "Address"
            placeholderText: "https://example.com"
            onAccepted: page.signIn()
        }
        DriftFieldRow {
            id: token
            objectName: "haToken"
            visible: address.visible
            text: "Access token"
            description: "In Home Assistant: your profile, Security, Long-lived access tokens"
            error: page.failure
            kind: "secret"
            onAccepted: page.signIn()
        }
        DriftRow {
            objectName: "haConnect"
            visible: address.visible
            text: "Connect"
            description: "The token goes into the keyring"

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: page.connecting.running ? "Connecting" : "Connect"
                enabled: !page.connecting.running && address.value !== "" && token.value !== ""
                onClicked: page.signIn()
            }
        }
    }
}
