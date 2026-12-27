import QtQuick
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw

// Weather icon drawn to match the bar icons: clear, cloudy, rain, snow, storm, fog; day and night.
DrawnIcon {
    id: icon
    property string kind: "cloud"
    property bool isDay: true
    onKindChanged: requestPaint()
    onIsDayChanged: requestPaint()

    // Each part is filled on its own: overlapping subpaths in one path leave holes.
    function cloud(ctx, s, oy, paint) {
        for (const c of [[0.30, 0.62, 0.17], [0.50, 0.48, 0.23], [0.72, 0.60, 0.17]]) {
            ctx.beginPath();
            ctx.arc(c[0] * s, oy + c[1] * s, c[2] * s, 0, 2 * Math.PI);
            paint();
        }
        ctx.beginPath();
        ctx.rect(0.30 * s, oy + 0.55 * s, 0.42 * s, 0.24 * s);
        paint();
    }

    function sun(ctx, cx, cy, r) {
        ctx.beginPath();
        ctx.arc(cx, cy, r, 0, 2 * Math.PI);
        ctx.fill();
        ctx.lineWidth = Math.max(1, r * 0.32);
        ctx.lineCap = "round";
        ctx.beginPath();
        for (let i = 0; i < 8; i++) {
            const a = i * Math.PI / 4;
            ctx.moveTo(cx + Math.cos(a) * r * 1.45, cy + Math.sin(a) * r * 1.45);
            ctx.lineTo(cx + Math.cos(a) * r * 1.85, cy + Math.sin(a) * r * 1.85);
        }
        ctx.stroke();
    }

    function sparkle(ctx, cx, cy, r) {
        ctx.beginPath();
        ctx.moveTo(cx, cy - r);
        ctx.quadraticCurveTo(cx, cy, cx + r, cy);
        ctx.quadraticCurveTo(cx, cy, cx, cy + r);
        ctx.quadraticCurveTo(cx, cy, cx - r, cy);
        ctx.quadraticCurveTo(cx, cy, cx, cy - r);
        ctx.fill();
    }

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        ctx.fillRule = Qt.WindingFill;
        const s = Math.min(width, height);
        ctx.fillStyle = litColor;
        ctx.strokeStyle = litColor;

        if (kind === "clear") {
            if (isDay) {
                sun(ctx, s / 2, s / 2, s * 0.2);
            } else {
                sparkle(ctx, s * 0.42, s * 0.45, s * 0.3);
                sparkle(ctx, s * 0.78, s * 0.2, s * 0.14);
            }
            return;
        }

        const shifted = kind !== "cloud" && kind !== "partly";
        const oy = shifted ? -0.14 * s : 0;

        if (kind === "partly") {
            if (isDay)
                sun(ctx, s * 0.34, s * 0.32, s * 0.13);
            else
                sparkle(ctx, s * 0.3, s * 0.28, s * 0.2);
            // Cut a gap around the cloud so it reads as in front of the sun.
            Draw.cut(ctx, () => {
                ctx.lineWidth = s * 0.12;
                cloud(ctx, s, 0.04 * s, () => { ctx.fill(); ctx.stroke(); });
            });
            cloud(ctx, s, 0.04 * s, () => ctx.fill());
            return;
        }

        cloud(ctx, s, oy, () => ctx.fill());
        // Shade the cloud's belly like the moon's maria.
        ctx.save();
        ctx.globalCompositeOperation = "source-atop";
        ctx.fillStyle = Draw.shadeColor();
        ctx.fillRect(0, oy + 0.68 * s, s, s);
        ctx.restore();

        ctx.lineCap = "round";
        ctx.lineWidth = Draw.stroke(s);
        if (kind === "rain") {
            ctx.beginPath();
            for (const x of [0.34, 0.52, 0.70]) {
                ctx.moveTo(x * s, 0.78 * s);
                ctx.lineTo((x - 0.06) * s, 0.94 * s);
            }
            ctx.stroke();
        } else if (kind === "snow") {
            for (const p of [[0.34, 0.82], [0.52, 0.92], [0.70, 0.82]]) {
                ctx.beginPath();
                ctx.arc(p[0] * s, p[1] * s, s * 0.06, 0, 2 * Math.PI);
                ctx.fill();
            }
        } else if (kind === "fog") {
            ctx.beginPath();
            ctx.moveTo(0.22 * s, 0.82 * s);
            ctx.lineTo(0.78 * s, 0.82 * s);
            ctx.moveTo(0.32 * s, 0.95 * s);
            ctx.lineTo(0.68 * s, 0.95 * s);
            ctx.stroke();
        } else if (kind === "thunder") {
            ctx.beginPath();
            ctx.moveTo(0.56 * s, 0.70 * s);
            ctx.lineTo(0.40 * s, 0.88 * s);
            ctx.lineTo(0.52 * s, 0.88 * s);
            ctx.lineTo(0.44 * s, 1.00 * s);
            ctx.lineTo(0.66 * s, 0.80 * s);
            ctx.lineTo(0.54 * s, 0.80 * s);
            ctx.closePath();
            ctx.fill();
        }
    }
}
