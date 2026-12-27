import QtQuick
import "qs"
import "motion/motion.js" as M

// A vertical scrollbar for a Flickable, there only while the content does not fit. A thin track
// the full height and a wider pill on it: its length is the share in view, its place is where
// you are (shape and position, not colour). Drag the pill, click the track to move a page, or
// turn the wheel over it. Place it beside the content, not over it: it takes `width`.
// Two looks: the settings app's (a 12 px strip with its track) and `slim`, for a list in a
// surface or popout (8 px, no track, a thinner pill), in the panel's padding when it has room.
Item {
    id: sb

    required property Flickable flickable
    property bool slim: false
    // Held by the mouse (dragging the pill or paging on the track).
    readonly property bool pressed: area.pressed
    readonly property bool needed: flickable.contentHeight > flickable.height + 0.5
    readonly property real range: Math.max(0, flickable.contentHeight - flickable.height)

    width: slim ? 8 : 12
    visible: needed
    Accessible.role: Accessible.ScrollBar
    Accessible.name: "Scroll"

    function scrollTo(y) {
        glide.stop();
        flickable.cancelFlick();
        flickable.contentY = Math.max(0, Math.min(range, y)) + flickable.originY;
    }

    // The one way a list brings its picked row into view: to `y` (from the content's top)
    // with the move token, a jump with "Reduce motion".
    function glideTo(y) {
        const to = Math.max(0, Math.min(range, y)) + flickable.originY;
        if (Math.abs(to - flickable.contentY) < 0.5)
            return;
        flickable.cancelFlick();
        glide.to = to;
        glide.restart();
    }
    // Ends a glide on its way: the list it was for has changed (a settings page left).
    function stopGlide() {
        glide.stop();
    }
    // Scrolls just enough that the band `top`..`top + height` (from the content's top) is in view,
    // `margin` beside it; nothing when it is.
    function reveal(top, height, margin) {
        const m = margin ?? 0;
        const at = flickable.contentY - flickable.originY;
        if (top - m < at)
            glideTo(top - m);
        else if (top + height + m > at + flickable.height)
            glideTo(top + height + m - flickable.height);
    }
    NumberAnimation {
        id: glide
        target: sb.flickable
        property: "contentY"
        duration: M.moveMs(DriftSettings.motion)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: M.microCurve(DriftSettings.motion)
    }

    Rectangle {
        id: track
        anchors.horizontalCenter: parent.horizontalCenter
        visible: !sb.slim
        width: 2
        height: parent.height
        radius: 1
        color: Colours.outlineVariant
    }

    Rectangle {
        id: thumb
        readonly property real share: sb.flickable.contentHeight > 0 ? sb.flickable.height / sb.flickable.contentHeight : 1
        readonly property real at: sb.range > 0 ? (sb.flickable.contentY - sb.flickable.originY) / sb.range : 0
        readonly property bool active: area.pressed || area.containsMouse
        anchors.horizontalCenter: parent.horizontalCenter
        width: sb.slim ? (active ? 8 : 4) : (active ? 10 : 6)
        height: Math.max(32, Math.min(sb.height, sb.height * share))
        y: Math.round((sb.height - height) * Math.max(0, Math.min(1, at)))
        radius: Ui.pill(width)
        color: active ? Colours.textSecondary : Colours.outline
        Behavior on width {
            NumberAnimation {
                duration: M.moveMs(DriftSettings.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.microCurve(DriftSettings.motion)
            }
        }
    }

    MouseArea {
        id: area
        // A little wider than the bar, so it is easy to hit.
        anchors.fill: parent
        anchors.leftMargin: -Ui.spaceXS
        anchors.rightMargin: -Ui.spaceXS
        hoverEnabled: true
        preventStealing: true
        property real grab: -1

        onPressed: mouse => {
            if (mouse.y >= thumb.y && mouse.y <= thumb.y + thumb.height) {
                grab = mouse.y - thumb.y;
            } else {
                grab = -1;
                sb.scrollTo(sb.flickable.contentY - sb.flickable.originY + (mouse.y < thumb.y ? -1 : 1) * sb.flickable.height * 0.9);
            }
        }
        onPositionChanged: mouse => {
            if (pressed && grab >= 0 && sb.height > thumb.height)
                sb.scrollTo((mouse.y - grab) / (sb.height - thumb.height) * sb.range);
        }
        onReleased: grab = -1
        onWheel: wheel => {
            sb.scrollTo(sb.flickable.contentY - sb.flickable.originY - wheel.angleDelta.y);
        }
    }
}
