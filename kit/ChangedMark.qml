import QtQuick
import "qs"

// The dot after a changed setting's name (DriftRow, DriftField): there or not there, so it reads
// without colour. It gives way to the row's reset button while that shows.
Rectangle {
    required property var row
    objectName: "changedMark"
    width: Ui.spaceSM
    height: width
    radius: Ui.circle(width)
    color: Ui.primary
    opacity: row.resetShown ? 0 : 1
}
