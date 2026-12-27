import QtQuick
import "kit"
import "kit/qs"
import "kit/motion"

// A part's settings on another part's page (part.json `pageOn`): its name as a heading, with
// the switch of a part that can be off, what it is, then the rows of its own Settings.qml. The side
// list has it as one section of the page.
Column {
    id: guest

    required property var shell
    required property var entry
    // What the side list and the scrolling need of a section (App.qml `sections`).
    readonly property string title: entry?.name ?? ""
    readonly property alias page: loader.item
    readonly property bool failed: loader.status === Loader.Error
    signal loaded

    width: parent?.width ?? 0
    topPadding: Ui.spaceL
    spacing: Ui.spaceL

    Item {
        width: parent.width
        height: words.height

        Column {
            id: words
            x: Ui.spaceS
            width: parent.width - 2 * Ui.spaceS - (toggle.visible ? toggle.width + Ui.spaceL : 0)
            spacing: Ui.spaceXS

            DriftLabel {
                width: parent.width
                text: guest.title
                font.pixelSize: Ui.textXL
                wrapMode: Text.WordWrap
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            DriftLabel {
                objectName: "guestNote"
                width: Math.min(parent.width, Ui.textMaxWidth)
                text: guest.shell.switches.words(guest.entry) || (guest.entry?.what ?? "")
                wrapMode: Text.WordWrap
                font.pixelSize: Ui.textS
                color: Ui.surfaceVariantText
            }
        }
        DriftSwitch {
            id: toggle
            objectName: "guestSwitch"
            visible: !!guest.entry?.optional
            anchors.right: parent.right
            // On the line of the rows' switches under it.
            anchors.rightMargin: Ui.spaceL + Ui.spaceXS
            anchors.verticalCenter: parent.verticalCenter
            checked: !guest.shell.switches.isOff(guest.entry?.part)
            enabled: guest.shell.switches.busy !== guest.entry?.part
            text: guest.title
            onToggled: on => guest.shell.switches.setPart(guest.entry.part, on)
        }
    }

    Fold {
        width: parent.width
        open: guest.failed || guest.shell.switches.failed(guest.entry)
        cfg: Ui.motion

        DriftCard {
            DriftNote {
                kind: "error"
                text: guest.failed ? "These settings could not be loaded; `drift doctor` says why." : guest.shell.switches.error
            }
        }
    }

    Loader {
        id: loader
        width: parent.width
        source: guest.entry?.pageUrl ?? ""
        onLoaded: {
            item.width = Qt.binding(() => loader.width);
            item.together = true;
            guest.loaded();
        }
    }
}
