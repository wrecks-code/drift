import QtQuick
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw
import "../../kit/qs/palette.js" as P

// The bell, drawn in the moon's style: lit body, shaded rim; struck through when muted, a dot
// (in front, with a gap) for unread notifications; only its outline while the notifications are not
// running (`away`).
DrawnIcon {
    property bool unread: false
    property bool muted: false
    property bool away: false
    property color dotColor: P.roles.error
    onUnreadChanged: requestPaint()
    onMutedChanged: requestPaint()
    onAwayChanged: requestPaint()
    onDotColorChanged: requestPaint()

    // Each part is filled on its own: overlapping subpaths in one path leave holes.
    function bell(ctx, s) {
        ctx.beginPath();
        ctx.moveTo(0.14 * s, 0.76 * s);
        ctx.lineTo(0.23 * s, 0.65 * s);
        ctx.lineTo(0.23 * s, 0.46 * s);
        ctx.bezierCurveTo(0.23 * s, 0.27 * s, 0.36 * s, 0.17 * s, 0.5 * s, 0.17 * s);
        ctx.bezierCurveTo(0.64 * s, 0.17 * s, 0.77 * s, 0.27 * s, 0.77 * s, 0.46 * s);
        ctx.lineTo(0.77 * s, 0.65 * s);
        ctx.lineTo(0.86 * s, 0.76 * s);
        ctx.closePath();
        ctx.fill();
        ctx.beginPath();
        ctx.arc(0.5 * s, 0.15 * s, 0.06 * s, 0, 2 * Math.PI);
        ctx.fill();
        ctx.beginPath();
        ctx.arc(0.5 * s, 0.79 * s, 0.10 * s, 0, Math.PI, false);
        ctx.closePath();
        ctx.fill();
    }

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const s = Math.min(width, height);
        ctx.fillStyle = muted ? Qt.alpha(litColor, P.states.disabled) : litColor;
        bell(ctx, s);
        if (away) {
            // Hollow: the body cut out, a rim left of the outline.
            Draw.cut(ctx, () => {
                ctx.translate(0.5 * s, 0.47 * s);
                ctx.scale(0.72, 0.72);
                ctx.translate(-0.5 * s, -0.47 * s);
                bell(ctx, s);
            });
            return;
        }
        // Shade the rim like the moon's maria.
        Draw.shade(ctx, 0, 0.62 * s, s, s);

        if (muted)
            Draw.slash(ctx, s, litColor);

        // Cut a gap around the dot so it reads as in front of the bell.
        if (unread) {
            Draw.cut(ctx, () => {
                ctx.beginPath();
                ctx.arc(0.80 * s, 0.22 * s, 0.21 * s, 0, 2 * Math.PI);
                ctx.fill();
            });
            ctx.fillStyle = dotColor;
            ctx.beginPath();
            ctx.arc(0.80 * s, 0.22 * s, 0.14 * s, 0, 2 * Math.PI);
            ctx.fill();
        }
    }
}
