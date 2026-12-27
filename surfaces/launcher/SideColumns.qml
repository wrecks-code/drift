import QtQuick
import Quickshell
import Quickshell.Widgets
import "kit/motion"
import "kit/qs"
import "kit/motion/motion.js" as M

// Landing: windows of the screens to the left and right, at those edges. One column per screen,
// the nearest towards the middle (as the screens stand). `l` = the launcher.
Repeater {
    id: sides
    required property var l

    model: [-1, 1]
    Row {
        id: sideRow
        required property int modelData
        readonly property int side: modelData
        readonly property var wins: l.mode === "landing" ? (side < 0 ? l.sideWindows.left : l.sideWindows.right) : []
        readonly property int cols: wins.reduce((n, c) => Math.max(n, c.col + 1), 0)
        visible: l.mode === "landing"
        layoutDirection: side < 0 ? Qt.RightToLeft : Qt.LeftToRight
        x: side < 0 ? 36 * l.s : parent.width - width - 36 * l.s
        anchors.verticalCenter: parent.verticalCenter
        spacing: Sizes.spaceXL * l.s
        Repeater {
            model: sideRow.cols
            Column {
                id: sideCol
                required property int index
                anchors.verticalCenter: parent.verticalCenter
                spacing: Sizes.spaceL * l.s
                // One card per window address (kit/qs KeyedModel): a window that opens or
                // closes on that screen adds or takes its own card, the others stay and do not play in again.
                KeyedModel {
                    id: cards
                    source: sideRow.wins.filter(c => c.col === sideCol.index)
                    key: c => c.address
                    keepLeaving: false
                }
                Repeater {
                    model: cards
                    SideCard {
                        required property string key
                        // A new row is in the model a moment before its value: then the source's own entry.
                        modelData: cards.values[key] ?? cards.source.find(c => c.address === key)
                        l: sides.l
                        side: sideRow.side
                        col: sideCol.index
                    }
                }
            }
        }
    }
}
