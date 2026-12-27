import QtQuick

// A popout's buttons: one row at the bottom, after what the popout shows (WIDGETS.md:
// "actions as buttons at the bottom"), the space of a section above them. Holds PillButtons.
Item {
    default property alias buttons: row.data

    width: parent ? parent.width : 0
    implicitHeight: row.implicitHeight + Sizes.spaceS
    visible: row.visibleChildren.length > 0

    Row {
        id: row
        y: Sizes.spaceS
        spacing: Sizes.spaceSM
    }
}
