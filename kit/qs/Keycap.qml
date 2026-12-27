import QtQuick

// One key as a cap: a raised tile, a lip under it in the outline colour, the label in the
// UI font. The Keys settings page (parts/keys/KeyCaps.qml) and the power menu's key hints.
Item {
    id: k

    property string text: ""

    readonly property real implicitCapWidth: Math.max(height, label.implicitWidth + 2 * Sizes.spaceS)

    objectName: "keycap"
    width: implicitCapWidth
    implicitWidth: implicitCapWidth
    height: label.implicitHeight + Sizes.spaceXS + 4
    implicitHeight: height
    Accessible.role: Accessible.StaticText
    Accessible.name: text

    // The lip: the cap stands on it, 2 px higher.
    Rectangle {
        anchors.fill: parent
        radius: Sizes.radiusS
        color: Colours.outlineVariant
    }
    Rectangle {
        width: parent.width
        height: parent.height - 2
        radius: Sizes.radiusS
        color: Colours.surfaceHighest
        border.width: 1
        border.color: Colours.outlineVariant

        Text {
            id: label
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: k.text
            color: Colours.text
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
            font.weight: Font.Medium
        }
    }
}
