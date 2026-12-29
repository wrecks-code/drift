import QtQuick
import Quickshell.Io
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

// drift · Voice Call: the plugin Discord needs, and whose faces the pill shows. Show (full, compact,
// expand on hover) comes from the Behaviour card the app adds (part.json "display").
DriftPage {
    id: page
    store: "driftVoiceCall"
    defaults: D.defaults

    readonly property string address: "http://127.0.0.1:47816/"
    property bool connected: false
    property bool running: false

    readonly property RuntimeDir dir: RuntimeDir {
        name: "discord-call"
    }
    readonly property LiveFile status: LiveFile {
        path: page.dir.file("status.json")
        onRead: text => {
            page.running = true;
            page.connected = JSON.parse(text).connected === true;
        }
        onGone: page.running = page.connected = false
    }
    readonly property Process copier: Process {
        command: ["wl-copy", "--", page.address]
    }

    DriftCard {
        title: "Discord"

        DriftRow {
            width: parent?.width ?? 0
            iconName: page.connected ? "check_circle" : "link_off"
            text: page.connected ? "Connected" : "Not connected"
            description: page.connected ? "" : page.running ? "Discord is closed, or the plugin is not on" : "Voice Call is not in the bar"
        }
        DriftRow {
            width: parent?.width ?? 0
            visible: !page.connected
            iconName: "extension"
            text: page.address
            description: "The plugin's address for Shelter, which Legcord has built in"

            DriftIconButton {
                iconName: "content_copy"
                text: "Copy"
                anchors.verticalCenter: parent.verticalCenter
                onClicked: page.copier.running = true
            }
        }
    }

    DriftCard {
        title: "Look"
        DriftSelect { page: page; key: "faces"; description: "Next to your microphone; who talks has a ring" }
        DriftSlider { page: page; key: "most"; visible: page.v("faces") === "everyone"; description: "Whoever talks is always among them" }
    }
}
