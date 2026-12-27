import QtQuick
import "qs"

// A row with a switch; clicking anywhere on the row flips it.
DriftRow {
    id: root

    property bool checked: false
    property bool toggling: false
    // The user's change: the one signal every value row has.
    signal edited(bool value)

    clickable: true
    Accessible.role: Accessible.CheckBox
    Accessible.checkable: true
    Accessible.checked: checked
    onClicked: {
        if (enabled && !toggling)
            edited(!checked);
    }

    DriftSwitch {
        anchors.verticalCenter: parent.verticalCenter
        activeFocusOnTab: false
        checked: root.checked
        enabled: root.enabled
        toggling: root.toggling
        onToggled: value => root.edited(value)
    }
}
