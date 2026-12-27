import QtQuick
import Quickshell.Widgets
import "../motion/motion.js" as M

// One row of a list you pick from: the launcher's results, the clipboard history, the power
// menu and the settings side list. A picture (`iconName`, `iconSource`, or a `leading` of its own,
// `leadingSize` wide), a text, an optional second line (`description`), and `trailing` at the right end (a
// key, a chevron, "Off").
//
// Picked reads one way everywhere (Colours.qml): the selected fill, a bar at the start edge, the
// title in DemiBold and a filled icon in the text colour; not colour alone. `size` xs, s, m or l
// sets the height (Sizes.rowXS/S/M/L), `zoom` a surface's own scale.
//
// The row does not pick itself. `clicked` and `pointerMoved` (window coordinates, for a selection
// that follows the pointer only once the pointer really moved) tell the list. `hoverFill` lights the
// row under the pointer too (a list whose selection does not follow it). A row with presses of its
// own sets `interactive: false` and lays its MouseArea in its children; `below` holds what is drawn
// on the fill, under the content (the power menu's hold).
Item {
    id: row

    property string text: ""
    property string description: ""
    property string iconName: ""
    property url iconSource: ""
    property bool selected: false
    property string size: "l"
    property real zoom: 1
    property bool hoverFill: false
    property bool interactive: true
    property real leadingSize: size === "l" ? Sizes.iconL : Sizes.iconM
    property real textSize: Sizes.textM
    property real textScale: 1
    property real textOpacity: 1
    property int descriptionElide: Text.ElideMiddle
    property color textColor: Colours.text
    property color quietColor: Colours.textSecondary
    property string fontFamily: DriftSettings.font
    property int renderType: Text.QtRendering
    property real radius: Sizes.radiusM * zoom
    property alias leading: leadBox.data
    property alias trailing: trailBox.data
    property alias below: underBox.data
    readonly property alias textItem: titleText
    readonly property alias descriptionItem: subText
    readonly property alias color: bg.color
    readonly property bool hovered: area.containsMouse
    readonly property bool pressed: area.pressed

    signal clicked(var mouse)
    signal pointerMoved(point p)

    height: Math.round((size === "xs" ? Sizes.rowXS : size === "s" ? Sizes.rowS : size === "m" ? Sizes.rowM : Sizes.rowL) * zoom)

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: row.radius
        color: Colours.fill(row.selected, row.hoverFill && area.pressed, row.hoverFill && area.containsMouse)
        Behavior on color {
            enabled: M.STATE_FADE_MS > 0
            ColorAnimation {
                duration: M.stateMs(DriftSettings.motion)
            }
        }
    }

    Item {
        id: underBox
        anchors.fill: parent
    }

    Rectangle {
        objectName: "selectionBar"
        x: Sizes.spaceXXS * row.zoom
        anchors.verticalCenter: parent.verticalCenter
        width: Sizes.spaceXS * row.zoom
        height: row.selected ? Math.round(row.height / 2) : 0
        visible: height > 0
        radius: Sizes.pill(width)
        color: row.textColor
        Behavior on height {
            NumberAnimation {
                duration: M.moveMs(DriftSettings.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.microCurve(DriftSettings.motion)
            }
        }
    }

    Item {
        id: leadBox
        x: Sizes.spaceL * row.zoom
        anchors.verticalCenter: parent.verticalCenter
        width: row.leadingSize * row.zoom
        height: width

        // An app's picture, or its first letter (the title's) when it has none.
        AppIcon {
            id: picture
            anchors.centerIn: parent
            size: parent.width
            source: row.iconSource
            name: row.text
            visible: row.iconSource != ""
        }
        MaterialIcon {
            anchors.centerIn: parent
            visible: row.iconName !== "" && !picture.visible
            name: row.iconName
            size: row.leadingSize * row.zoom
            filled: row.selected
            color: row.selected ? row.textColor : row.quietColor
        }
    }

    Column {
        x: leadBox.x + leadBox.width + Sizes.spaceM * row.zoom
        width: (trailBox.width > 0 ? trailBox.x - Sizes.spaceS * row.zoom : row.width - Sizes.spaceL * row.zoom) - x
        anchors.verticalCenter: parent.verticalCenter
        spacing: Sizes.spaceXXS * row.zoom

        Text {
            id: titleText
            width: parent.width / scale
            scale: row.textScale
            transformOrigin: Item.Left
            elide: Text.ElideRight
            maximumLineCount: 1
            text: row.text
            textFormat: Text.PlainText
            color: row.textColor
            opacity: row.textOpacity
            renderType: row.renderType
            font.family: row.fontFamily
            font.pixelSize: row.textSize * row.zoom
            font.weight: row.selected ? Font.DemiBold : Font.Medium
        }
        Text {
            id: subText
            visible: text !== ""
            width: parent.width
            elide: row.descriptionElide
            maximumLineCount: 1
            text: row.description
            textFormat: Text.PlainText
            color: row.quietColor
            renderType: row.renderType
            font.family: row.fontFamily
            font.pixelSize: Sizes.textS * row.zoom
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        enabled: row.interactive
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: mouse => row.pointerMoved(mapToItem(null, mouse.x, mouse.y))
        onClicked: mouse => row.clicked(mouse)
    }

    // After the row's own mouse area, so a trail of buttons takes its clicks.
    Row {
        id: trailBox
        anchors.right: parent.right
        anchors.rightMargin: Sizes.spaceL * row.zoom
        anchors.verticalCenter: parent.verticalCenter
        spacing: Sizes.spaceS * row.zoom
    }
}
