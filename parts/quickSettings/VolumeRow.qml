import QtQuick
import "../../kit/qs"
import "../../kit/bar/units.js" as Units

// One volume in a list of the output or input page: a round button with the app's or device's picture that mutes it, the name
// and the value in words over a slider. Muted reads as a crossed-out speaker on the picture, the
// word and a faint bar, not as a colour. The picture is an app icon (`appIcon`) or, without
// `app`, the symbol `iconName`.
Item {
    id: row

    property string name: ""
    property bool app: false
    property string appIcon: ""
    property string iconName: "volume_up"
    property string mutedIcon: "volume_off"
    // 0..maximum (1 = 100%).
    property real value: 0
    property real maximum: 1
    property bool muted: false

    signal moved(real value)
    signal muteTapped

    implicitHeight: Math.max(button.height, column.implicitHeight)
    height: implicitHeight

    IconButton {
        id: button
        size: "l"
        anchors.verticalCenter: parent.verticalCenter
        iconName: row.app ? "" : row.muted ? row.mutedIcon : row.iconName
        text: (row.muted ? "Unmute " : "Mute ") + row.name
        tipAlign: Qt.AlignLeft
        enabled: row.enabled
        onClicked: row.muteTapped()

        AppIcon {
            visible: row.app
            anchors.centerIn: parent
            size: Sizes.iconXL
            source: row.appIcon
            name: row.name
            opacity: row.muted ? Colours.disabledLevel : 1
        }
        Rectangle {
            visible: row.app && row.muted
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: Sizes.iconM
            height: width
            radius: Sizes.circle(height)
            color: Colours.surfaceHighest

            MaterialIcon {
                anchors.centerIn: parent
                name: row.mutedIcon
                size: Sizes.iconS
            }
        }
    }

    Column {
        id: column
        anchors.left: button.right
        anchors.leftMargin: Sizes.spaceM
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter

        Item {
            width: parent.width
            height: title.height

            PopoutText {
                id: title
                role: "body"
                width: parent.width - percent.width - Sizes.spaceS
                elide: Text.ElideRight
                text: row.name
            }
            PopoutText {
                id: percent
                role: "quiet"
                anchors.right: parent.right
                anchors.baseline: title.baseline
                text: row.muted ? "Muted" : Units.percent(row.value * 100)
                font.weight: row.muted ? Font.Bold : Font.Normal
                font.features: ({ "tnum": 1 })
            }
        }
        PopoutSlider {
            width: parent.width
            value: row.value
            maximum: row.maximum
            dim: row.muted
            live: row.enabled
            accessibleName: row.name
            onMoved: v => row.moved(v)
        }
    }
}
