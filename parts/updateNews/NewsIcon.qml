import QtQuick
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw

// drift · Update News's icons, flat and filled like Weather & Moon and Performance Monitor: lit
// body, details as a dark wash. kind: "box" (news), "attention", "restart".
DrawnIcon {
    property string kind: "box"
    onKindChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const s = Math.min(width, height);
        const shade = Draw.shadeColor();
        ctx.fillStyle = litColor;
        ctx.strokeStyle = litColor;

        if (kind === "box") {
            // Parcel: body, a darker lid band and the tape strip.
            Draw.rrect(ctx, 0.14 * s, 0.34 * s, 0.72 * s, 0.56 * s, 0.07 * s);
            ctx.fill();
            Draw.rrect(ctx, 0.06 * s, 0.14 * s, 0.88 * s, 0.22 * s, 0.06 * s);
            ctx.fill();
            ctx.fillStyle = shade;
            ctx.fillRect(0.06 * s, 0.33 * s, 0.88 * s, 0.05 * s);
            Draw.rrect(ctx, 0.36 * s, 0.48 * s, 0.28 * s, 0.09 * s, 0.04 * s);
            ctx.fill();
        } else if (kind === "restart") {
            ctx.lineWidth = Math.max(1.5, s * 0.13);
            ctx.lineCap = "round";
            ctx.beginPath();
            ctx.arc(0.5 * s, 0.54 * s, 0.32 * s, -0.35 * Math.PI, 1.25 * Math.PI);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(0.5 * s, 0.04 * s);
            ctx.lineTo(0.78 * s, 0.2 * s);
            ctx.lineTo(0.52 * s, 0.38 * s);
            ctx.closePath();
            ctx.fill();
        } else if (kind === "attention") {
            ctx.beginPath();
            ctx.arc(0.5 * s, 0.5 * s, 0.44 * s, 0, 2 * Math.PI);
            ctx.fill();
            ctx.fillStyle = shade;
            Draw.rrect(ctx, 0.43 * s, 0.22 * s, 0.14 * s, 0.36 * s, 0.05 * s);
            ctx.fill();
            ctx.beginPath();
            ctx.arc(0.5 * s, 0.72 * s, 0.08 * s, 0, 2 * Math.PI);
            ctx.fill();
        }
    }
}
