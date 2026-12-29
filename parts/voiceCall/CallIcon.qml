import QtQuick
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw

// The user in the call: the microphone, struck through while muted; the headphones struck through
// while deafened.
DrawnIcon {
    property string silence: ""
    onSilenceChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        const s = Math.min(width, height);
        ctx.reset();
        ctx.fillStyle = litColor;
        ctx.strokeStyle = litColor;
        if (silence === "deaf") {
            ctx.lineWidth = Draw.stroke(s);
            ctx.beginPath();
            ctx.arc(0.5 * s, 0.52 * s, 0.34 * s, Math.PI, 0, false);
            ctx.stroke();
            Draw.fillRRect(ctx, 0.10 * s, 0.50 * s, 0.22 * s, 0.36 * s, 0.08 * s);
            Draw.fillRRect(ctx, 0.68 * s, 0.50 * s, 0.22 * s, 0.36 * s, 0.08 * s);
        } else {
            Draw.mic(ctx, s, true);
        }
        if (silence !== "")
            Draw.slash(ctx, s, litColor);
    }
}
