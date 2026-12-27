import QtQuick

// The one empty, loading or error state of a list: an icon, one line that names what is
// missing ("No notifications", "No matches", "Measuring …") and, where the user can fix it, a
// button (`actionText`, `clicked`) instead of a command to type. Centred in the width it is given.
Column {
    id: e

    property string iconName: "inbox"
    property string text: ""
    property string actionText: ""
    property real maxTextWidth: Sizes.readable
    signal clicked

    spacing: Sizes.spaceS

    MaterialIcon {
        anchors.horizontalCenter: parent.horizontalCenter
        name: e.iconName
        size: Sizes.iconXL
        color: Colours.textDisabled
    }
    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(implicitWidth, e.maxTextWidth, e.width > 0 ? e.width : e.maxTextWidth)
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: e.text
        textFormat: Text.PlainText
        color: Colours.textSecondary
        font.family: DriftSettings.font
        font.pixelSize: Sizes.textS
    }
    PillButton {
        visible: e.actionText !== ""
        anchors.horizontalCenter: parent.horizontalCenter
        text: e.actionText
        onClicked: e.clicked()
    }
}
