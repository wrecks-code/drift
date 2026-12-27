import QtQuick
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw

// drift · Running Tasks's icons, told apart by their outline alone: an hourglass (running), a speech
// bubble with a question mark (waiting), a disc with a tick (done), a triangle (failed).
DrawnIcon {
    property string kind: "running"
    onKindChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const s = Math.min(width, height);
        ctx.fillStyle = litColor;
        ctx.lineWidth = Math.max(1.5, 0.11 * s);
        ctx.lineCap = "round";
        ctx.lineJoin = "round";

        if (kind === "running") {
            Draw.rrect(ctx, 0.16 * s, 0.06 * s, 0.68 * s, 0.13 * s, 0.05 * s);
            ctx.fill();
            Draw.rrect(ctx, 0.16 * s, 0.81 * s, 0.68 * s, 0.13 * s, 0.05 * s);
            ctx.fill();
            ctx.beginPath();
            ctx.moveTo(0.24 * s, 0.24 * s);
            ctx.lineTo(0.76 * s, 0.24 * s);
            ctx.lineTo(0.55 * s, 0.5 * s);
            ctx.lineTo(0.76 * s, 0.76 * s);
            ctx.lineTo(0.24 * s, 0.76 * s);
            ctx.lineTo(0.45 * s, 0.5 * s);
            ctx.closePath();
            ctx.fill();
        } else if (kind === "waiting") {
            Draw.rrect(ctx, 0.04 * s, 0.06 * s, 0.92 * s, 0.7 * s, 0.16 * s);
            ctx.fill();
            ctx.beginPath();
            ctx.moveTo(0.2 * s, 0.7 * s);
            ctx.lineTo(0.2 * s, 0.97 * s);
            ctx.lineTo(0.5 * s, 0.7 * s);
            ctx.closePath();
            ctx.fill();
            Draw.cut(ctx, () => {
                ctx.beginPath();
                ctx.arc(0.5 * s, 0.29 * s, 0.11 * s, -Math.PI, 0.35 * Math.PI);
                ctx.lineTo(0.5 * s, 0.48 * s);
                ctx.stroke();
                ctx.beginPath();
                ctx.arc(0.5 * s, 0.64 * s, 0.065 * s, 0, 2 * Math.PI);
                ctx.fill();
            });
        } else if (kind === "done") {
            ctx.beginPath();
            ctx.arc(0.5 * s, 0.5 * s, 0.44 * s, 0, 2 * Math.PI);
            ctx.fill();
            Draw.cut(ctx, () => {
                ctx.beginPath();
                ctx.moveTo(0.3 * s, 0.52 * s);
                ctx.lineTo(0.45 * s, 0.67 * s);
                ctx.lineTo(0.71 * s, 0.36 * s);
                ctx.stroke();
            });
        } else {
            ctx.beginPath();
            ctx.moveTo(0.5 * s, 0.06 * s);
            ctx.lineTo(0.97 * s, 0.92 * s);
            ctx.lineTo(0.03 * s, 0.92 * s);
            ctx.closePath();
            ctx.fill();
            Draw.cut(ctx, () => {
                ctx.beginPath();
                ctx.moveTo(0.5 * s, 0.38 * s);
                ctx.lineTo(0.5 * s, 0.59 * s);
                ctx.stroke();
                ctx.beginPath();
                ctx.arc(0.5 * s, 0.77 * s, 0.065 * s, 0, 2 * Math.PI);
                ctx.fill();
            });
        }
    }
}
