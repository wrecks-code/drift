.pragma library
.import "../qs/palette.js" as P

// Canvas helpers for drawn bar icons: shapes, and the one shading, cut, slash and line weight
// every drawn icon shares.

// Rounded-rectangle path (begun and closed; fill or stroke it yourself).
function rrect(ctx, x, y, w, h, r) {
    ctx.beginPath();
    ctx.moveTo(x + r, y);
    ctx.arcTo(x + w, y, x + w, y + h, r);
    ctx.arcTo(x + w, y + h, x, y + h, r);
    ctx.arcTo(x, y + h, x, y, r);
    ctx.arcTo(x, y, x + w, y, r);
    ctx.closePath();
}

function fillRRect(ctx, x, y, w, h, r) {
    rrect(ctx, x, y, w, h, r);
    ctx.fill();
}

// The size of a drawn icon in the bar, px: a little under the bar's icon measure (`look.iconSize`,
// which follows Settings → Bar → Size), so it sits with the Material ones; `small` for a second
// icon beside a first (the restart under news, a traffic arrow).
function iconSize(look, small) {
    return Math.round((look && look.iconSize ? look.iconSize : 26) * (small ? 0.85 : 0.95));
}

// The weight of a drawn line for an icon `s` px tall: Material Symbols' regular weight (2 px at
// 24 px), never under 1 px.
function stroke(s) {
    return Math.max(1, s / 12);
}

// The colour of shading inside a drawn icon, laid over its lit colour; `times` deepens it (an
// eclipse's shadow is twice the shading).
// The one drawn shading inside an icon.
function shadeColor(times) {
    return Qt.alpha(P.roles.shadow, P.states.shade * (times === undefined ? 1 : times));
}

// Shades what is drawn already inside the rectangle, and nothing outside it.
function shade(ctx, x, y, w, h) {
    ctx.save();
    ctx.globalCompositeOperation = "source-atop";
    ctx.fillStyle = shadeColor();
    ctx.fillRect(x, y, w, h);
    ctx.restore();
}

// Takes what `draw()` fills or strokes out of what is drawn already.
function cut(ctx, draw) {
    ctx.save();
    ctx.globalCompositeOperation = "destination-out";
    ctx.fillStyle = "#000"; // colour-exempt: destination-out only takes the alpha
    ctx.strokeStyle = "#000"; // colour-exempt: as above
    draw();
    ctx.restore();
}

// The strike of a muted or off icon `s` px wide: a gap cut, then the line in `colour`.
function slash(ctx, s, colour) {
    const line = () => {
        ctx.beginPath();
        ctx.moveTo(0.16 * s, 0.12 * s);
        ctx.lineTo(0.84 * s, 0.88 * s);
        ctx.stroke();
    };
    ctx.save();
    ctx.lineCap = "round";
    cut(ctx, () => {
        ctx.lineWidth = s * 0.22;
        line();
    });
    ctx.strokeStyle = colour;
    ctx.lineWidth = Math.max(1, s * 0.09);
    line();
    ctx.restore();
}

// The microphone `s` px tall in the current fill and stroke: capsule, cradle, stand. `shaded`
// shades the capsule's right half (the bar's glyph; the privacy capsule cuts it out whole).
function mic(ctx, s, shaded) {
    fillRRect(ctx, 0.36 * s, 0.08 * s, 0.28 * s, 0.50 * s, 0.14 * s);
    if (shaded)
        shade(ctx, 0.5 * s, 0, s, 0.6 * s);
    ctx.lineWidth = stroke(s);
    ctx.lineCap = "round";
    ctx.beginPath();
    ctx.arc(0.5 * s, 0.40 * s, 0.25 * s, 0, Math.PI, false);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(0.5 * s, 0.66 * s);
    ctx.lineTo(0.5 * s, 0.84 * s);
    ctx.moveTo(0.34 * s, 0.88 * s);
    ctx.lineTo(0.66 * s, 0.88 * s);
    ctx.stroke();
}
