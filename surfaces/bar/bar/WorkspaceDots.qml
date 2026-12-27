import QtQuick
import "../kit/motion"
import "../kit/motion/motion.js" as M
import "../kit/qs"
import "workspaces.js" as W

// The bar's own widget "workspaces": the workspaces of this monitor as dots, the active one a
// longer pill (shape, not colour). Only there while the monitor has more than one; a click on a
// dot goes to that workspace.
DriftReveal {
    id: reveal

    property var bar: null
    readonly property var list: Workspaces.forMonitor(bar?.screen?.name ?? "")

    shown: W.shown(list)
    cfg: BarLook.look.motion

    // One row per workspace id (kit/qs KeyedModel): a workspace Hyprland makes or removes
    // grows in or shrinks away, and the other dots keep their delegates, so the active one slides.
    KeyedModel {
        id: dots
        source: reveal.list
        key: ws => ws.id
    }

    Row {
        Repeater {
            model: dots

            // One DriftReveal per dot, as the tray's items: a workspace grows in and shrinks
            // away in the chosen motion style; the row goes once its dot has left.
            delegate: DriftReveal {
                id: cell
                required property string key
                required property bool leaving
                readonly property var ws: dots.values[key] ?? ({ id: 0, active: false })
                // The dots there when the reveal comes stand at once; a later one grows in.
                property bool arrived: !reveal.present
                shown: arrived && !leaving
                cfg: BarLook.look.motion
                onGone: if (leaving)
                    dots.done(key)
                Timer {
                    running: true
                    interval: 1
                    onTriggered: cell.arrived = true
                }

                Item {
                    implicitWidth: dot.width + Sizes.spaceS
                    implicitHeight: BarLook.pillHeight

                    // Hover is the kit's state layer around the dot (STANDARDS rule 2), not a
                    // brighter dot: that is how the active one looks.
                    Item {
                        anchors.centerIn: dot
                        width: dot.width + Sizes.spaceS
                        height: dot.height + Sizes.spaceS
                        StateLayer {
                            hovered: hover.hovered
                            tint: BarLook.look.surfaceText
                            radius: Sizes.pill(parent.height, BarLook.look.corner)
                        }
                    }

                    Rectangle {
                        id: dot
                        anchors.centerIn: parent
                        // size-exempt: the workspace dot and the active one's pill, the bar's own marks
                        width: cell.ws.active && !cell.leaving ? 22 : 8
                        height: Sizes.spaceS
                        radius: Sizes.pill(height, BarLook.look.corner)
                        color: BarLook.look.textColor
                        opacity: cell.ws.active ? 1 : Colours.quietLevel

                        // The active pill grows and the last one shrinks; at once with "Reduce motion".
                        Behavior on width {
                            enabled: !M.reduced(BarLook.look.motion)
                            NumberAnimation {
                                duration: M.moveMs(BarLook.look.motion)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: M.microCurve(BarLook.look.motion)
                            }
                        }
                        Behavior on opacity {
                            NumberAnimation {
                                duration: M.microMs(BarLook.look.motion)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: M.microCurve(BarLook.look.motion)
                            }
                        }
                    }

                    HoverHandler {
                        id: hover
                        cursorShape: Qt.PointingHandCursor
                    }

                    TapHandler {
                        onTapped: Workspaces.focus(cell.ws.id)
                    }
                }
            }
        }
    }
}
