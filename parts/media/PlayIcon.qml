import QtQuick

// The pill's drawn icon: two bars while it plays (a click pauses), a triangle while it is paused
// (a click plays). Filled like the other drawn bar icons, in `litColor`.
Canvas {
    id: c

    property bool playing: false
    property color litColor: "transparent"

    onPlayingChanged: requestPaint()
    onLitColorChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        ctx.fillStyle = c.litColor;
        const s = Math.min(width, height);
        const ox = (width - s) / 2, oy = (height - s) / 2;
        if (c.playing) {
            const w = s * 0.24, h = s * 0.66, top = oy + (s - h) / 2;
            ctx.fillRect(ox + s * 0.2, top, w, h);
            ctx.fillRect(ox + s * 0.56, top, w, h);
        } else {
            ctx.beginPath();
            ctx.moveTo(ox + s * 0.26, oy + s * 0.16);
            ctx.lineTo(ox + s * 0.84, oy + s * 0.5);
            ctx.lineTo(ox + s * 0.26, oy + s * 0.84);
            ctx.closePath();
            ctx.fill();
        }
    }
}
