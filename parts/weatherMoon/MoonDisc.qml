import QtQuick
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw
import "../../kit/qs/palette.js" as P

// The moon at a given phase angle, lit part in litColor; maria optional.
DrawnIcon {
    id: disc
    property real angle: 0
    property color darkColor: Qt.alpha(litColor, P.states.track)
    property bool maria: false
    // Main maria of the near side, as [x, y, radius] in disc radii (north up).
    readonly property var mariaSpots: [[-0.30, -0.42, 0.22], [0.14, -0.36, 0.15], [0.30, -0.06, 0.18], [0.64, -0.28, 0.11], [-0.56, 0.02, 0.27], [-0.22, 0.40, 0.15], [0.54, 0.18, 0.11]]
    onAngleChanged: requestPaint()
    onDarkColorChanged: requestPaint()

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const r = Math.min(width, height) / 2 - 1;
        const cx = width / 2;
        const cy = height / 2;
        ctx.beginPath();
        ctx.arc(cx, cy, r, 0, 2 * Math.PI);
        ctx.fillStyle = darkColor;
        ctx.fill();

        // Lit limb is a half circle; the terminator is a half ellipse with x-radius r·cos(phase).
        const waxing = angle < 180;
        const tx = (waxing ? 1 : -1) * r * Math.cos(angle * Math.PI / 180);
        ctx.beginPath();
        ctx.arc(cx, cy, r, -Math.PI / 2, Math.PI / 2, !waxing);
        for (let i = 0; i <= 48; i++) {
            const th = Math.PI / 2 - Math.PI * i / 48;
            ctx.lineTo(cx + tx * Math.cos(th), cy + r * Math.sin(th));
        }
        ctx.closePath();
        ctx.fillStyle = litColor;
        ctx.fill();

        if (maria) {
            ctx.save();
            ctx.clip();
            ctx.fillStyle = Draw.shadeColor();
            for (const m of mariaSpots) {
                ctx.beginPath();
                ctx.arc(cx + m[0] * r, cy + m[1] * r, m[2] * r, 0, 2 * Math.PI);
                ctx.fill();
            }
            ctx.restore();
        }
    }
}
