import QtQuick
import "../motion"
import "../motion/motion.js" as M

// A level across a whole card (timefill.frag), drained from the right to the left as `level` goes
// from 1 to 0: a notification's time left, the OSD's level, a timer, a hold. One of
// three looks (drift · Notifications "Time left as"):
// "water" calm water up to a gentle waterline, "light" a soft light brightest at its edge, "tint" a
// plain tint with a blurred edge. Water's wave rolls on a clock of its own while it shows,
// also on a level that does not change (the OSD): one roll in `rollMs`, stopped while hidden (its
// window too) and with "Reduce motion". `phase` adds to it (a rise's half wave). Drawn under the
// card's content in the text colour at the hover level (the edge at the selected level), so text
// reads the same on both sides.
ShaderEffect {
    id: timeFill

    property string kind: "water"
    // The share of the time left, 0..1.
    property real level: 1
    // Added to the wave's own roll, in radians.
    property real phase: 0
    property real radius: 0
    // How far the edge reaches to either side of its line (light and tint; water's wave reaches
    // half of it, a calm line that reads as the level).
    property real amp: Sizes.spaceSM
    // At 1 the edge stands its reach past the right side (the card is full), at 0 past the left.
    readonly property real line: Math.max(0, Math.min(1, level)) * (width + 2 * amp) - amp
    readonly property vector2d size: Qt.vector2d(width, height)
    readonly property real look: kind === "light" ? 1 : kind === "tint" ? 2 : 0
    // The fill and its edge.
    property color body: Colours.hover
    property color rim: Colours.selected
    // The motion settings ("Reduce motion" holds the wave still).
    property var cfg: DriftSettings.motion

    // The wave's own roll: only for water that shows, in a window that shows.
    readonly property bool shows: kind === "water" && visible && level > 0 && Window.visibility !== Window.Hidden
    readonly property bool rolling: shows && !M.reduced(cfg)
    property real roll: 0
    // One roll of the wave: calm, but plainly moving.
    readonly property int rollMs: 4000
    readonly property real wave: phase + roll
    // By the clock, so the copies on two monitors roll as one (a popup that crosses from one to the other).
    FrameAnimation {
        running: timeFill.rolling
        onTriggered: timeFill.roll = Date.now() % timeFill.rollMs / timeFill.rollMs * 2 * Math.PI
    }
    // The window keeps painting while the wave rolls (a still screen gets no frames otherwise).
    KeepAlive {
        running: timeFill.rolling
    }

    fragmentShader: Qt.resolvedUrl("timefill.frag.qsb")
}
