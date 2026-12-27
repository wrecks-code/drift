import QtQuick
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw

// Graphics memory chip in the HwIcon style: wide lit body, pins top and bottom, dark wash details.
DrawnIcon {
    id: icon

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const s = Math.min(width, height);
        ctx.fillStyle = litColor;
        ctx.strokeStyle = litColor;
        ctx.lineWidth = Draw.stroke(s);
        ctx.lineCap = "round";
        ctx.beginPath();
        for (const p of [0.24, 0.42, 0.58, 0.76]) {
            ctx.moveTo(p * s, 0.14 * s); ctx.lineTo(p * s, 0.26 * s);
            ctx.moveTo(p * s, 0.74 * s); ctx.lineTo(p * s, 0.86 * s);
        }
        ctx.stroke();
        Draw.rrect(ctx, 0.08 * s, 0.26 * s, 0.84 * s, 0.48 * s, 0.08 * s);
        ctx.fill();
        ctx.fillStyle = Draw.shadeColor();
        ctx.beginPath();
        ctx.arc(0.24 * s, 0.5 * s, 0.07 * s, 0, 2 * Math.PI);
        ctx.fill();
        Draw.rrect(ctx, 0.4 * s, 0.38 * s, 0.4 * s, 0.24 * s, 0.04 * s);
        ctx.fill();
    }
}
