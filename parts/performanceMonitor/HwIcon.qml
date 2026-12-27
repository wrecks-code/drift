import QtQuick
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw

// Flat, filled hardware icons in the same style as driftWeatherMoon's moon: lit body, details as a dark wash.
DrawnIcon {
    id: icon
    property string kind: "cpu"

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        ctx.fillRule = Qt.WindingFill;
        const s = Math.min(width, height);
        const lit = litColor;
        const shade = Draw.shadeColor();
        ctx.fillStyle = lit;
        ctx.strokeStyle = lit;

        if (kind === "cpu") {
            ctx.lineWidth = Draw.stroke(s);
            ctx.lineCap = "round";
            ctx.beginPath();
            for (const p of [0.36, 0.5, 0.64]) {
                ctx.moveTo(p * s, 0.08 * s); ctx.lineTo(p * s, 0.2 * s);
                ctx.moveTo(p * s, 0.8 * s); ctx.lineTo(p * s, 0.92 * s);
                ctx.moveTo(0.08 * s, p * s); ctx.lineTo(0.2 * s, p * s);
                ctx.moveTo(0.8 * s, p * s); ctx.lineTo(0.92 * s, p * s);
            }
            ctx.stroke();
            Draw.rrect(ctx, 0.2 * s, 0.2 * s, 0.6 * s, 0.6 * s, 0.1 * s);
            ctx.fill();
            ctx.fillStyle = shade;
            Draw.rrect(ctx, 0.36 * s, 0.36 * s, 0.28 * s, 0.28 * s, 0.05 * s);
            ctx.fill();
        } else if (kind === "gpu") {
            ctx.fillRect(0.24 * s, 0.7 * s, 0.4 * s, 0.12 * s);
            Draw.rrect(ctx, 0.04 * s, 0.2 * s, 0.92 * s, 0.54 * s, 0.08 * s);
            ctx.fill();
            ctx.fillStyle = shade;
            ctx.beginPath();
            ctx.arc(0.62 * s, 0.47 * s, 0.19 * s, 0, 2 * Math.PI);
            ctx.fill();
            Draw.rrect(ctx, 0.14 * s, 0.32 * s, 0.16 * s, 0.3 * s, 0.03 * s);
            ctx.fill();
            ctx.fillStyle = lit;
            ctx.beginPath();
            ctx.arc(0.62 * s, 0.47 * s, 0.06 * s, 0, 2 * Math.PI);
            ctx.fill();
        } else if (kind === "ram") {
            ctx.fillRect(0.08 * s, 0.66 * s, 0.36 * s, 0.12 * s);
            ctx.fillRect(0.5 * s, 0.66 * s, 0.42 * s, 0.12 * s);
            Draw.rrect(ctx, 0.04 * s, 0.26 * s, 0.92 * s, 0.44 * s, 0.06 * s);
            ctx.fill();
            ctx.fillStyle = shade;
            for (const x of [0.12, 0.33, 0.54, 0.75]) {
                Draw.rrect(ctx, x * s, 0.35 * s, 0.14 * s, 0.24 * s, 0.03 * s);
                ctx.fill();
            }
        }
    }
}
