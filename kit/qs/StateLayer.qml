import QtQuick
import "../motion/motion.js" as M

// The state of a row, tile, segment or button as a layer over whatever it rests on: the
// text colour at the hover, pressed or selected level (Colours.fill's maths), with the parent's
// corners. One model everywhere: surfaces use Colours.fill on their own background, settings pages
// Ui.fill or this layer where the item has a colour of its own (a card's row, a tile). States change
// at once (motion.js STATE_FADE_MS), like every Colours.fill: a quick sweep of the pointer leaves no trail.
//
//   Rectangle { color: Ui.rowColor; radius: Ui.radiusM
//       StateLayer { hovered: area.containsMouse; pressed: area.pressed }
//       MouseArea { id: area; anchors.fill: parent; hoverEnabled: true } }
Rectangle {
    id: layer
    property bool hovered: false
    property bool pressed: false
    property bool selected: false
    // The layer's colour: the text on what is below (Ui.onPrimary on a primary segment).
    property color tint: Colours.text
    readonly property real level: (selected ? Colours.selectedLevel : pressed ? Colours.pressedLevel : hovered ? Colours.hoverLevel : 0)
                                  + (selected && hovered && !pressed ? Colours.hoverLevel : 0)

    anchors.fill: parent
    visible: color.a > 0
    color: Qt.alpha(tint, level)
    Behavior on color {
        enabled: M.STATE_FADE_MS > 0
        ColorAnimation {
            duration: M.stateMs(DriftSettings.motion)
        }
    }
    radius: parent?.radius ?? 0
    topLeftRadius: parent?.topLeftRadius ?? radius
    topRightRadius: parent?.topRightRadius ?? radius
    bottomLeftRadius: parent?.bottomLeftRadius ?? radius
    bottomRightRadius: parent?.bottomRightRadius ?? radius
}
