import QtQuick
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw
import "../../kit/qs/palette.js" as P

// HwIcon's graphics card, its body filled from the bottom by `fraction` (VRAM use); the rest stays dim.
DrawnIcon {
    id: icon
    property real fraction: 0
    property color dimColor: Qt.alpha(litColor, P.states.track)
    onFractionChanged: requestPaint()
    onDimColorChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const s = Math.min(width, height);
        const f = Math.max(0, Math.min(1, fraction));
        const top = 0.2 * s, h = 0.54 * s;
        ctx.fillStyle = litColor;
        ctx.fillRect(0.24 * s, 0.7 * s, 0.4 * s, 0.12 * s);
        ctx.fillStyle = dimColor;
        Draw.rrect(ctx, 0.04 * s, top, 0.92 * s, h, 0.08 * s);
        ctx.fill();
        ctx.save();
        ctx.beginPath();
        ctx.rect(0, top + h * (1 - f), s, h * f + 1);
        ctx.clip();
        ctx.fillStyle = litColor;
        Draw.rrect(ctx, 0.04 * s, top, 0.92 * s, h, 0.08 * s);
        ctx.fill();
        ctx.restore();
        ctx.fillStyle = Draw.shadeColor();
        ctx.beginPath();
        ctx.arc(0.62 * s, 0.47 * s, 0.19 * s, 0, 2 * Math.PI);
        ctx.fill();
        Draw.rrect(ctx, 0.14 * s, 0.32 * s, 0.16 * s, 0.3 * s, 0.03 * s);
        ctx.fill();
    }
}
