import QtQuick
import "../../kit"
import "../../kit/qs"

// One detail of a connection ({ label, value }): the label on the left, the value right-aligned in
// the mono font (addresses line up).
DriftRow {
    id: row
    required property var modelData
    // The page: the value takes at most half its width.
    property Item within: null

    width: parent?.width ?? 0
    text: modelData.label

    DriftLabel {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, (row.within?.width ?? row.width) / 2)
        horizontalAlignment: Text.AlignRight
        text: row.modelData.value
        color: Ui.surfaceVariantText
        font.family: Ui.monoFamily
        font.pixelSize: Ui.textS
    }
}
