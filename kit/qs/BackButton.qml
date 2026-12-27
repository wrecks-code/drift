import QtQuick

// The one way back: an arrow in a round button (IconButton); with `text`, the arrow
// and the name of where it leads in a pill ("Widgets" on a widget's settings page). Quick Settings'
// pages and the settings app use it; a menu's back row is a MenuRow with `back` (the same arrow).
IconButton {
    id: b

    size: "l"
    iconName: text === "" ? "arrow_back" : ""
    iconSize: Sizes.iconL
    tip: text === "" ? "Back" : ""
    width: text === "" ? height : row.implicitWidth + 2 * Sizes.spaceM
    radius: text === "" ? Sizes.circle(height) : Sizes.pill(height)
    Accessible.name: text === "" ? "Back" : "Back to " + text

    Row {
        id: row
        visible: b.text !== ""
        anchors.centerIn: parent
        spacing: Sizes.spaceSM

        MaterialIcon {
            name: "arrow_back"
            size: Sizes.iconL
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            textFormat: Text.PlainText
            text: b.text
            color: Colours.text
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
            font.weight: Font.Medium
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
