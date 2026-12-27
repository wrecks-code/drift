import QtQuick

import "draw.js" as Draw

// Drives in the HwIcon style of Performance Monitor: flat lit body, details as a dark wash.
// kind: "ssd" (M.2 stick), "hdd" (platter), "usb" (stick).
DrawnIcon {
    id: icon
    property string kind: "ssd"
    onKindChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const s = Math.min(width, height);
        const shade = Draw.shadeColor();
        ctx.fillStyle = litColor;
        ctx.strokeStyle = litColor;

        if (kind === "hdd") {
            Draw.rrect(ctx, 0.16 * s, 0.06 * s, 0.68 * s, 0.88 * s, 0.1 * s);
            ctx.fill();
            ctx.fillStyle = shade;
            ctx.beginPath();
            ctx.arc(0.5 * s, 0.42 * s, 0.25 * s, 0, 2 * Math.PI);
            ctx.fill();
            // Read arm from the corner towards the platter.
            ctx.strokeStyle = shade;
            ctx.lineWidth = Draw.stroke(s);
            ctx.lineCap = "round";
            ctx.beginPath();
            ctx.moveTo(0.7 * s, 0.82 * s);
            ctx.lineTo(0.56 * s, 0.55 * s);
            ctx.stroke();
            ctx.fillStyle = litColor;
            ctx.beginPath();
            ctx.arc(0.5 * s, 0.42 * s, 0.07 * s, 0, 2 * Math.PI);
            ctx.fill();
        } else if (kind === "usb") {
            Draw.rrect(ctx, 0.36 * s, 0.06 * s, 0.28 * s, 0.26 * s, 0.03 * s);
            ctx.fill();
            Draw.rrect(ctx, 0.26 * s, 0.3 * s, 0.48 * s, 0.64 * s, 0.1 * s);
            ctx.fill();
            ctx.fillStyle = shade;
            ctx.fillRect(0.41 * s, 0.13 * s, 0.07 * s, 0.07 * s);
            ctx.fillRect(0.52 * s, 0.13 * s, 0.07 * s, 0.07 * s);
            Draw.rrect(ctx, 0.38 * s, 0.48 * s, 0.24 * s, 0.24 * s, 0.04 * s);
            ctx.fill();
        } else {
            // M.2 stick: key notch on the left contacts, two chips, half-screw on the right.
            Draw.rrect(ctx, 0.04 * s, 0.32 * s, 0.92 * s, 0.36 * s, 0.05 * s);
            ctx.fill();
            ctx.fillStyle = shade;
            ctx.fillRect(0.04 * s, 0.38 * s, 0.1 * s, 0.24 * s);
            Draw.rrect(ctx, 0.2 * s, 0.4 * s, 0.26 * s, 0.2 * s, 0.03 * s);
            ctx.fill();
            Draw.rrect(ctx, 0.52 * s, 0.4 * s, 0.22 * s, 0.2 * s, 0.03 * s);
            ctx.fill();
            ctx.beginPath();
            ctx.arc(0.96 * s, 0.5 * s, 0.07 * s, Math.PI / 2, 3 * Math.PI / 2);
            ctx.fill();
        }
    }
}
