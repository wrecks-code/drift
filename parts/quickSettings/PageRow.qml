import QtQuick
import "../../kit/qs"

// A row on a Quick Settings page (a network, a device, an output): the kit's two-line PopoutRow
// with something drawn in front (`leading`), the name, a line under it, and an optional
// button at the end. The one in use is filled and bold (`current`), so it reads without colour; a
// tick marks it where there is no button. Up and Down move to the row before or after. A row that
// can't be clicked (`clickable: false`) is a plain one; its button still works.
PopoutRow {
    id: row

    property bool current: false
    property string button: ""

    signal buttonClicked

    minHeight: Sizes.controlL
    pad: 0
    radius: Sizes.radiusS
    selected: current
    Keys.onUpPressed: nextItemInFocusChain(false)?.forceActiveFocus(Qt.BacktabFocusReason)
    Keys.onDownPressed: nextItemInFocusChain(true)?.forceActiveFocus(Qt.TabFocusReason)

    trailing: row.button !== "" ? buttonPart : row.current ? tickPart : null

    Component {
        id: buttonPart
        PillButton {
            text: row.button
            onClicked: row.buttonClicked()
        }
    }
    Component {
        id: tickPart
        MaterialIcon {
            name: "check"
            size: Sizes.iconM
        }
    }
}
