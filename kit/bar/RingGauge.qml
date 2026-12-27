import QtQuick
import "../qs/palette.js" as P

// Ring gauge (Disk Space, VRAM): a faint full circle, filled clockwise from the top by `fraction`.
Canvas {
    id: ring
    property real fraction: 0
    property color fillColor: P.roles.on_surface
    property color trackColor: Qt.alpha(fillColor, P.states.track)
    renderStrategy: Canvas.Cooperative
    // The size follows Settings → Bar → Size: drawn again, crisp.
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()
    onFractionChanged: requestPaint()
    onFillColorChanged: requestPaint()
    onTrackColorChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const s = Math.min(width, height);
        const lw = Math.max(2, s * 0.2);
        const r = (s - lw) / 2;
        const cx = width / 2, cy = height / 2;
        ctx.lineWidth = lw;
        ctx.strokeStyle = trackColor;
        ctx.beginPath();
        ctx.arc(cx, cy, r, 0, 2 * Math.PI);
        ctx.stroke();
        const f = Math.max(0, Math.min(1, fraction));
        if (f <= 0)
            return;
        ctx.strokeStyle = fillColor;
        ctx.lineCap = f < 1 ? "round" : "butt";
        ctx.beginPath();
        ctx.arc(cx, cy, r, -Math.PI / 2, -Math.PI / 2 + f * 2 * Math.PI);
        ctx.stroke();
    }
}
