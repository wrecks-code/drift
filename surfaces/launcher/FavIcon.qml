import QtQuick
import Quickshell
import Quickshell.Widgets
import "kit/qs"
import "kit/motion"
import "kit/motion/motion.js" as M

// One most-used app on the empty pill (Launcher.qml). Space for the full zoom is reserved, so the
// row doesn't move; the selected one grows, like the dock (no bar under it).
Item {
    id: fi
    required property var l
    required property var modelData
    required property int index
    property real size: Sizes.appIconXL
    // Row above the pill: each icon comes and goes on its own (Drift motion, Cascade order =
    // index). Inside/below the pill the container animates instead.
    property bool animated: false
    property bool shown: true
    readonly property bool sel: index === fi.l.favSel
    property real zf: sel ? Config.zoom : 1
    Behavior on zf {
        NumberAnimation {
            duration: M.moveMs(Config.motion)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: M.microCurve(Config.motion)
        }
    }
    width: size * Config.zoom
    height: size * Config.zoom

    Appear {
        id: ap
        shown: fi.shown
        cfg: Config.motion
        index: fi.index + 1
        unit: fi.l.s
    }
    // Clicked: the others fade with the panel, this one pulses and flies off: what was
    // picked shows, instead of the row re-sorting under the cursor.
    readonly property bool launching: animated && fi.l.launchingId === fi.modelData.id
    onLaunchingChanged: launching ? pulse.start() : pulse.reset()
    LaunchPulse {
        id: pulse
        cfg: Config.motion
        onDone: fi.l.launchDone()
    }

    opacity: launching ? pulse.o : animated ? ap.o : 1
    // The faded-out neighbours keep their slot during a launch: a Row drops invisible children,
    // which slid the clicked icon to the row's centre.
    visible: !animated || ap.present || fi.l.launchingId !== ""

    AppIcon {
        anchors.horizontalCenter: parent.horizontalCenter
        y: (fi.width - fi.size * Config.zoom) / 2 + (fi.animated && !fi.launching ? ap.lift : 0)
        size: fi.size * Config.zoom
        scale: fi.zf / Config.zoom * (fi.launching ? pulse.s : fi.animated ? ap.s : 1)
        source: IconFiles.path(fi.modelData.icon)
        name: fi.modelData.name ?? ""
        fontFamily: fi.l.font
    }
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: mouse => {
            if (fi.l.shown && fi.l.pointerMoved(mapToItem(null, mouse.x, mouse.y))) {
                fi.l.browsing = false;
                fi.l.favSel = fi.index;
            }
        }
        onClicked: mouse => {
            if (!fi.l.shown)
                return;
            fi.l.browsing = false;
            fi.l.favSel = fi.index;
            fi.l.activate((mouse.modifiers & Qt.ControlModifier) !== 0);
        }
    }
}
