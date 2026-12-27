import QtQuick

// The Drift logo (docs/media/logo/: drift-mark.svg, with `wordmark` drift-logo.svg) drawn in one
// colour on its 48 grid, so it follows the theme: a ring with water inside and, beside it, "drift".
// The settings app's header and its Version row show it.
Canvas {
    id: logo

    property color color: Colours.text
    property bool wordmark: false

    // Set the height; the width follows it (the mark is square, with the wordmark 156 by 48).
    implicitHeight: Sizes.iconXL
    // size-exempt: the logo's drawn proportions (156 by 48 with the word, 48 by 48 without)
    implicitWidth: height * (wordmark ? 156 : 48) / 48
    renderStrategy: Canvas.Cooperative
    onColorChanged: requestPaint()
    onWordmarkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    function stroke(ctx, draw) {
        ctx.beginPath();
        draw();
        ctx.stroke();
    }

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const k = height / 48;
        ctx.scale(k, k);
        ctx.strokeStyle = color;
        ctx.fillStyle = color;
        ctx.lineWidth = 5;
        ctx.lineCap = "round";
        ctx.lineJoin = "round";

        // The mark: the ring, and the water inside it under one slow wave.
        stroke(ctx, () => ctx.arc(24, 24, 19.5, 0, 2 * Math.PI));
        ctx.save();
        ctx.beginPath();
        ctx.arc(24, 24, 14.5, 0, 2 * Math.PI);
        ctx.clip();
        ctx.beginPath();
        ctx.moveTo(0, 27);
        for (let i = 0; i < 4; i++)
            ctx.quadraticCurveTo(i * 12 + 6, i % 2 ? 32 : 22, i * 12 + 12, 27);
        ctx.lineTo(48, 48);
        ctx.lineTo(0, 48);
        ctx.closePath();
        ctx.fill();
        ctx.restore();

        if (!wordmark)
            return;
        // "drift" in strokes of the same weight, 62 units to the right.
        ctx.translate(62, 0);
        stroke(ctx, () => { // d
            ctx.arc(12.5, 30, 10, 0, 2 * Math.PI);
            ctx.moveTo(22.5, 8);
            ctx.lineTo(22.5, 40);
        });
        stroke(ctx, () => { // r
            ctx.moveTo(32.5, 40);
            ctx.lineTo(32.5, 30);
            ctx.arc(42.5, 30, 10, Math.PI, 1.5 * Math.PI, false);
        });
        stroke(ctx, () => { // i
            ctx.moveTo(52.5, 20);
            ctx.lineTo(52.5, 40);
        });
        stroke(ctx, () => { // f
            ctx.moveTo(65.5, 40);
            ctx.lineTo(65.5, 16);
            ctx.arc(73.5, 16, 8, Math.PI, 1.5 * Math.PI, false);
        });
        stroke(ctx, () => { // the crossbar f and t share
            ctx.moveTo(60.5, 20);
            ctx.lineTo(91.5, 20);
        });
        stroke(ctx, () => { // t
            ctx.moveTo(83.5, 10);
            ctx.lineTo(83.5, 32);
            ctx.arc(91.5, 32, 8, Math.PI, 0.5 * Math.PI, true);
        });
        ctx.beginPath(); // the dot of the i
        ctx.arc(52.5, 11, 3, 0, 2 * Math.PI);
        ctx.fill();
    }
}
