import QtQuick
import "../../kit/bar"

// drift · Network Traffic's flat drawn arrows, in the HwIcon/moon style. Every variant tells down from up by shape, not colour.
DrawnIcon {
    id: icon
    property string direction: "down"
    property string variant: "tray"
    onDirectionChanged: requestPaint()
    onVariantChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const s = Math.min(width, height);
        const down = direction === "down";
        // Draw everything pointing down, then mirror for up.
        if (!down) {
            ctx.translate(0, s);
            ctx.scale(1, -1);
        }
        ctx.fillStyle = litColor;
        ctx.strokeStyle = litColor;
        ctx.lineCap = "round";
        ctx.lineJoin = "round";
        ctx.lineWidth = Math.max(1.5, s * 0.13);

        function head(tipY, baseY, half) {
            ctx.beginPath();
            ctx.moveTo(0.5 * s, tipY * s);
            ctx.lineTo((0.5 - half) * s, baseY * s);
            ctx.lineTo((0.5 + half) * s, baseY * s);
            ctx.closePath();
            ctx.fill();
        }
        function shaft(fromY, toY) {
            ctx.beginPath();
            ctx.moveTo(0.5 * s, fromY * s);
            ctx.lineTo(0.5 * s, toY * s);
            ctx.stroke();
        }

        if (variant === "tray") {
            // Arrow into a tray for download; mirrored it leaves the tray, so the line stays at the bottom.
            if (!down) {
                ctx.setTransform(1, 0, 0, 1, 0, 0);
                shaft(0.7, 0.42);
                head(0.08, 0.42, 0.3);
            } else {
                shaft(0.1, 0.38);
                head(0.72, 0.38, 0.3);
            }
            ctx.beginPath();
            ctx.moveTo(0.18 * s, 0.88 * s);
            ctx.lineTo(0.82 * s, 0.88 * s);
            ctx.stroke();
        } else if (variant === "arrow") {
            shaft(0.1, 0.52);
            head(0.9, 0.5, 0.32);
        } else if (variant === "chevron") {
            ctx.lineWidth = Math.max(1.5, s * 0.15);
            ctx.beginPath();
            ctx.moveTo(0.2 * s, 0.2 * s);
            ctx.lineTo(0.5 * s, 0.5 * s);
            ctx.lineTo(0.8 * s, 0.2 * s);
            ctx.moveTo(0.2 * s, 0.5 * s);
            ctx.lineTo(0.5 * s, 0.8 * s);
            ctx.lineTo(0.8 * s, 0.5 * s);
            ctx.stroke();
        }
    }
}
