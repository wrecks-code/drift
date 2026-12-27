import QtQuick

// A prompt's or dialog's buttons: one row at the right, Cancel (or the safe way out) first,
// then the main button. Every button is size "l" and as wide as the widest, at least
// Sizes.dialogButton, so the power menu, the password prompt and the Wi-Fi and Bluetooth prompts
// show the same buttons in the same place. Holds PillButtons.
Item {
    id: dialog
    default property alias buttons: row.data
    readonly property real each: Math.max(Sizes.dialogButton, ...row.visibleChildren.map(b => b.fits ?? 0))

    width: parent ? parent.width : 0
    // No `visible` of its own from its buttons: visibleChildren counts effective visibility,
    // so under a hidden ancestor (Overlay's box before a request) it hid itself for good. A row of
    // hidden buttons is 0 high anyway.
    implicitHeight: row.implicitHeight

    Row {
        id: row
        anchors.right: parent.right
        spacing: Sizes.spaceS
        onChildrenChanged: dialog.fit()
    }
    function fit() {
        for (const b of row.children) {
            if (b.fits === undefined)
                continue;
            b.size = "l";
            b.width = Qt.binding(() => dialog.each);
        }
    }
    Component.onCompleted: fit()
}
