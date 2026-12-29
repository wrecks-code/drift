import QtQuick
import "../../kit/qs"
import "../../kit/bar"
import "../../kit/bar/draw.js" as Draw
import "../../kit/qs/look.js" as L
import "../../kit/motion/motion.js" as M

// Filled capsule with one punched-out icon per kind in use ("screen", "camera", "mic", "quiet": a struck-out microphone), in the
// flat style of the other drift icons. variant = light | word | colour | breathe. Host-free:
// colours and font from `look` (kit/qs/look.js). The word ("Rec", "Live", "Mic") is a BarText over
// the drawn capsule, so it takes the bar's font and stands on the bar's baseline; the ends
// take "Corner rounding" (Sizes.pill).
Item {
    id: g
    property var items: []
    property string word: ""
    property string variant: "light"
    property var look: ({})
    property color litColor: look.surfaceText
    readonly property real pillPad: look.pillGapS ?? 0 // grows with Settings → Bar → Size
    readonly property real pillIcon: height * 0.66
    readonly property real pillGap: look.pillGapXS ?? 0
    implicitWidth: {
        const n = items.length;
        let w = pillPad * 2 + n * pillIcon + Math.max(0, n - 1) * pillGap;
        if (variant === "word" && word !== "")
            w += pillGap * 1.4 + wordText.implicitWidth;
        return Math.ceil(w);
    }
    onItemsChanged: art.requestPaint()
    onVariantChanged: art.requestPaint()
    onLitColorChanged: art.requestPaint()
    onLookChanged: art.requestPaint()

    // On the lit capsule in the bar's own colour, as the marks cut out of it; on the red, as the
    // marks drawn on it. Centred on the capsule, which is centred in the pill: the bar's line.
    BarText {
        id: wordText
        visible: g.variant === "word" && g.word !== ""
        look: g.look
        x: g.pillPad + g.items.length * (g.pillIcon + g.pillGap) + g.pillGap * 0.4
        y: Math.round((g.height - height) / 2)
        color: g.variant === "colour" ? (g.look.onError ?? L.defaults.onError) : (g.look.surface ?? L.defaults.surface)
        text: g.word
    }

    SequentialAnimation on opacity {
        running: g.visible && g.variant === "breathe" && !M.reduced(g.look.motion) // "Reduce motion": a steady capsule
        loops: Animation.Infinite
        onRunningChanged: {
            if (!running)
                g.opacity = 1;
        }
        NumberAnimation {
            to: 0.35
            duration: 1200 // motion-exempt: the "breathe" pulse is a status, not a transition
            easing.type: Easing.InOutSine
        }
        NumberAnimation {
            to: 1
            duration: 1200 // motion-exempt: same pulse
            easing.type: Easing.InOutSine
        }
    }

    // The capsule and its marks, drawn; the word is not in it, so the canvas stays one drawing.
    Canvas {
        id: art
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        function mic(ctx, u) {
            Draw.mic(ctx, u, false);
        }

        function screen(ctx, u) {
            Draw.fillRRect(ctx, 0.02 * u, 0.12 * u, 0.96 * u, 0.62 * u, 0.08 * u);
            ctx.fillRect(0.43 * u, 0.73 * u, 0.14 * u, 0.12 * u);
            Draw.fillRRect(ctx, 0.24 * u, 0.84 * u, 0.52 * u, 0.09 * u, 0.045 * u);
        }

        function camera(ctx, u) {
            Draw.fillRRect(ctx, 0.02 * u, 0.24 * u, 0.64 * u, 0.52 * u, 0.1 * u);
            ctx.beginPath();
            ctx.moveTo(0.64 * u, 0.5 * u);
            ctx.lineTo(0.98 * u, 0.26 * u);
            ctx.lineTo(0.98 * u, 0.74 * u);
            ctx.closePath();
            ctx.fill();
        }

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const h = height, w = width;
            if (g.items.length === 0 || w <= 0)
                return;
            const colour = g.variant === "colour";
            ctx.fillStyle = colour ? g.look.error : g.litColor;
            Draw.fillRRect(ctx, 0, 0, w, h, Sizes.pill(h, g.look.corner));
            // In colour the marks are drawn on the red; otherwise they are cut out of the pill.
            if (colour) {
                ctx.save();
                ctx.fillStyle = g.look.onError;
                ctx.strokeStyle = g.look.onError;
                marks(ctx, w, h, true);
                ctx.restore();
            } else {
                Draw.cut(ctx, () => marks(ctx, w, h, false));
            }
        }

        // Cut out of the pill, the strike is what the cut leaves standing beside the line.
        function quiet(ctx, u, colour) {
            mic(ctx, u);
            const strike = (width, mode) => {
                ctx.save();
                ctx.globalCompositeOperation = mode;
                ctx.lineCap = "round";
                ctx.lineWidth = width * u;
                ctx.beginPath();
                ctx.moveTo(0.14 * u, 0.12 * u);
                ctx.lineTo(0.86 * u, 0.88 * u);
                ctx.stroke();
                ctx.restore();
            };
            if (colour) {
                ctx.strokeStyle = g.look.error;
                strike(0.26, "source-over");
                ctx.strokeStyle = g.look.onError;
                strike(0.1, "source-over");
            } else {
                ctx.strokeStyle = g.litColor;
                strike(0.26, "source-over");
                strike(0.1, "destination-out");
            }
        }

        function marks(ctx, w, h, colour) {
            let x = g.pillPad;
            for (const it of g.items) {
                ctx.save();
                ctx.translate(x, (h - g.pillIcon) / 2);
                if (it === "mic")
                    mic(ctx, g.pillIcon);
                else if (it === "quiet")
                    quiet(ctx, g.pillIcon, colour);
                else if (it === "camera")
                    camera(ctx, g.pillIcon);
                else
                    screen(ctx, g.pillIcon);
                ctx.restore();
                x += g.pillIcon + g.pillGap;
            }
        }
    }
}
