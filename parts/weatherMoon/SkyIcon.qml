import QtQuick
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw

// Small flat sky objects in the moon's style: lit body, details as a dark wash.
DrawnIcon {
    property string kind: "planet"
    onKindChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const s = Math.min(width, height);
        const c = s / 2;
        const shade = Draw.shadeColor();
        ctx.fillStyle = litColor;
        ctx.strokeStyle = litColor;
        const disc = r => {
            ctx.beginPath();
            ctx.arc(c, c, r * s, 0, 2 * Math.PI);
            ctx.fill();
        };
        const spot = (x, y, r) => {
            ctx.beginPath();
            ctx.arc(x * s, y * s, r * s, 0, 2 * Math.PI);
            ctx.fill();
        };

        if (kind === "saturn") {
            const ring = (from, to) => {
                ctx.save();
                ctx.translate(c, c);
                ctx.rotate(-0.4);
                ctx.scale(1, 0.32);
                ctx.lineWidth = s * 0.16;
                ctx.beginPath();
                ctx.arc(0, 0, 0.42 * s, from, to);
                ctx.stroke();
                ctx.restore();
            };
            ring(Math.PI, 2 * Math.PI);
            disc(0.24);
            ring(0, Math.PI);
            ctx.fillStyle = shade;
            ctx.fillRect(c - 0.24 * s, c - 0.05 * s, 0.48 * s, 0.07 * s);
        } else if (kind === "jupiter") {
            disc(0.36);
            ctx.save();
            ctx.beginPath();
            ctx.arc(c, c, 0.36 * s, 0, 2 * Math.PI);
            ctx.clip();
            ctx.fillStyle = shade;
            ctx.fillRect(0, c - 0.16 * s, s, 0.09 * s);
            ctx.fillRect(0, c + 0.06 * s, s, 0.09 * s);
            spot(0.6, 0.6, 0.06);
            ctx.restore();
        } else if (kind === "mars") {
            disc(0.3);
            ctx.fillStyle = shade;
            spot(0.42, 0.42, 0.09);
            spot(0.6, 0.58, 0.07);
        } else if (kind === "venus" || kind === "mercury") {
            disc(kind === "venus" ? 0.32 : 0.24);
            ctx.fillStyle = shade;
            ctx.save();
            ctx.beginPath();
            ctx.arc(c, c, (kind === "venus" ? 0.32 : 0.24) * s, 0, 2 * Math.PI);
            ctx.clip();
            spot(0.72, 0.62, 0.22);
            ctx.restore();
        } else if (kind === "iss") {
            ctx.fillRect(0.06 * s, 0.3 * s, 0.3 * s, 0.4 * s);
            ctx.fillRect(0.64 * s, 0.3 * s, 0.3 * s, 0.4 * s);
            ctx.fillRect(0.36 * s, 0.46 * s, 0.28 * s, 0.08 * s);
            ctx.fillRect(0.42 * s, 0.36 * s, 0.16 * s, 0.28 * s);
            ctx.fillStyle = shade;
            for (const x of [0.06, 0.64]) {
                ctx.fillRect(x * s + 0.09 * s, 0.3 * s, 0.03 * s, 0.4 * s);
                ctx.fillRect(x * s + 0.18 * s, 0.3 * s, 0.03 * s, 0.4 * s);
            }
        } else if (kind === "meteor") {
            ctx.beginPath();
            ctx.moveTo(0.12 * s, 0.88 * s);
            ctx.lineTo(0.64 * s, 0.26 * s);
            ctx.lineTo(0.74 * s, 0.36 * s);
            ctx.closePath();
            ctx.fill();
            spot(0.72, 0.28, 0.14);
        } else if (kind === "eclipse") {
            disc(0.34);
            ctx.fillStyle = Draw.shadeColor(2); // the eclipsed part: twice the shading
            ctx.save();
            ctx.beginPath();
            ctx.arc(c, c, 0.34 * s, 0, 2 * Math.PI);
            ctx.clip();
            spot(0.66, 0.42, 0.3);
            ctx.restore();
        } else {
            disc(0.34);
            ctx.fillStyle = shade;
            spot(0.42, 0.4, 0.1);
            spot(0.6, 0.56, 0.08);
            spot(0.4, 0.64, 0.06);
        }
    }
}
