import QtQuick
import "qs"
import "motion/motion.js" as M

// One row of a DriftReorderList: a drag handle in front, the row lifted while it moves.
DriftRow {
    id: root

    required property var reorderList
    required property int index
    property bool reorderEnabled: true
    readonly property bool dragging: reorderList.draggingIndex === index
    readonly property int position: reorderList.order.indexOf(index)

    paintBackground: true
    rowColor: Ui.rowColor
    topRadius: dragging || (position === 0 && reorderList.firstInGroup) ? Ui.groupOuterRadius : Ui.groupInnerRadius
    bottomRadius: dragging || (position === reorderList.count - 1 && reorderList.lastInGroup) ? Ui.groupOuterRadius : Ui.groupInnerRadius
    z: dragging ? 100 : 0
    scale: dragging ? 1.01 : 1
    y: dragging ? reorderList.dragY : reorderList.yAt(position)
    Keys.onPressed: event => {
        if (!reorderEnabled || !(event.modifiers & Qt.ControlModifier))
            return;
        if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            reorderList.move(index, event.key === Qt.Key_Up ? -1 : 1);
            event.accepted = true;
        }
    }

    Behavior on y {
        enabled: root.reorderList.animateLayout && !root.dragging
        NumberAnimation {
            duration: M.moveMs(Ui.motion)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: M.microCurve(Ui.motion)
        }
    }

    leading: [
        Item {
            id: handle
            visible: root.reorderEnabled
            width: Ui.iconL
            height: Ui.iconL
            anchors.verticalCenter: parent?.verticalCenter
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: "Move " + root.text + " (Ctrl+Up / Ctrl+Down)"
            Keys.onUpPressed: root.reorderList.move(root.index, -1)
            Keys.onDownPressed: root.reorderList.move(root.index, 1)

            StateLayer {
                hovered: drag.containsMouse
                pressed: drag.pressed
                radius: Ui.pill(height)
            }
            DriftIcon {
                anchors.centerIn: parent
                name: "drag_indicator"
                color: Ui.surfaceVariantText
            }

            MouseArea {
                id: drag
                anchors.fill: parent
                anchors.margins: -Ui.spaceS
                hoverEnabled: true
                preventStealing: true
                enabled: root.reorderList.count > 1
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                function at(mouse) {
                    return mapToItem(root.reorderList, mouse.x, mouse.y).y;
                }
                onPressed: mouse => root.reorderList.begin(root.index, at(mouse))
                onPositionChanged: mouse => {
                    if (pressed)
                        root.reorderList.dragTo(at(mouse));
                }
                onReleased: root.reorderList.finish()
                onCanceled: root.reorderList.cancel()
            }
            FocusRing {
                radius: Ui.radiusS
            }
        }
    ]
}
