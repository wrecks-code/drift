import QtQuick
import "qs"

// Removing something that cannot be got back, one way on every page: the bin; a click
// turns it into "Remove?" with a bin of its own colour for a few seconds, a second click removes
// (`confirmed`), and a wait or a click elsewhere puts it back. `what` names the bin ("Forget").
Row {
    id: root

    property string what: "Remove"
    property bool asking: false
    signal confirmed

    spacing: Ui.spaceXS

    DriftLabel {
        anchors.verticalCenter: parent.verticalCenter
        visible: root.asking
        text: "Remove?"
        color: Ui.error
        font.pixelSize: Ui.textS
    }

    DriftIconButton {
        id: bin
        anchors.verticalCenter: parent.verticalCenter
        iconName: root.asking ? "delete_forever" : "delete"
        iconColor: root.asking ? Ui.error : Ui.surfaceVariantText
        text: root.asking ? "Click again to " + root.what.toLowerCase() : root.what
        onClicked: {
            if (!root.asking) {
                root.asking = true;
                back.restart();
                return;
            }
            root.asking = false;
            back.stop();
            root.confirmed();
        }
    }

    Timer {
        id: back
        interval: 4000
        onTriggered: root.asking = false
    }
}
