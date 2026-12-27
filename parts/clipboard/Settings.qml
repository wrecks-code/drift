import QtQuick
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

// Only what is specific to the clipboard picker; motion and look are shared (Appearance).
DriftPage {
    id: page
    store: "driftClipboard"
    defaults: D.defaults

    // drift-clip-store reads the number (written by drift apply) on every copy: nothing to reload.
    readonly property DriftApply applier: DriftApply { page: page }

    DriftCard {
        title: "Behaviour"
        DriftToggle { page: page; key: "enterPastes"; description: "Enter copies the entry and pastes it into the window you came from" }
        DriftToggle { page: page; key: "keyHints"; description: "A line of key hints at the foot of the picker" }
        DriftToggle { page: page; key: "leaveOutPasswords"; description: "What a password manager copies stays out of the history" }
        DriftSegments { page: page; key: "maxItems"; description: "Entries in the history; the oldest go when a new one comes in" }
        // The picker on this monitor as set now.
        DriftAction { command: ["qs", "-c", "clipboard", "ipc", "call", "clipboard", "openOnMonitor", page.Screen.name]; iconName: "visibility"; text: "Show"; description: "Opens the picker on this monitor; Escape closes it" }
    }

    readonly property Sharing share: Sharing {
        on: page.v("sharing") === true
    }
    // The page shows its failure.
    readonly property DriftHelper shareHelper: share.known

    DriftCard {
        objectName: "shareCard"
        title: "Another machine"

        DriftToggle {
            page: page
            key: "sharing"
            description: "Text you copy on one can be pasted on the other"
        }
        DriftRow {
            objectName: "sharePaired"
            visible: page.share.on && page.share.paired !== ""
            iconName: page.share.connected ? "link" : "link_off"
            iconColor: page.share.connected ? Ui.primary : Ui.surfaceVariantText
            text: page.share.paired
            description: page.share.connected ? "Connected" : "Not connected"

            DriftRemoveButton {
                what: "Unpair"
                anchors.verticalCenter: parent.verticalCenter
                onConfirmed: page.share.known.change([page.share.tool, "unpair"])
            }
        }
        DriftRow {
            objectName: "shareShow"
            visible: page.share.on && page.share.known.loaded && page.share.paired === ""
            text: page.share.code !== "" ? "Type this on the other machine" : "Show a code"
            description: page.share.code !== "" ? "" : page.share.showFailure !== "" ? page.share.showFailure : "To type on the other machine"

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: page.share.showing.running ? "Cancel" : "Show"
                onClicked: {
                    page.share.showFailure = "";
                    page.share.showing.running = !page.share.showing.running;
                }
            }

            below: Column {
                width: parent?.width ?? 0

                DriftLabel {
                    objectName: "shareCode"
                    visible: page.share.code !== ""
                    width: parent.width
                    text: page.share.code
                    font.family: Ui.monoFamily
                    font.pixelSize: Ui.textXL
                }
            }
        }
        DriftFieldRow {
            objectName: "shareJoin"
            visible: page.share.on && page.share.known.loaded && page.share.paired === "" && !page.share.showing.running
            text: "Code from the other machine"
            error: page.share.joinFailure
            pickIcon: "link"
            pickTip: "Pair"
            onPickRequested: page.share.join(value)
            onAccepted: text => page.share.join(text)
        }
    }

    DriftCard {
        title: "Look"
        DriftSizeRow { page: page; key: "size"; description: "Small also hides the filter row until you need it" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftStyle" }
    }
}
