.pragma library

// Drift motion styles. One table for launcher, dock and every drift bar widget; the
// style, speed and cascade come from the Appearance settings page (settings.json,
// key driftStyle).
//   in/out: { spring: [stiffness, damping] } or { dur: ms, bez: [x1, y1, x2, y2] }
//   lift: px the thing travels (hosts may use their own travel); scale: start scale;
//   blur: 1 = full blur while invisible (Focus).
var STYLES = {
    spring: { in: { spring: [170, 20] }, out: { spring: [170, 20] }, fadeIn: 180, fadeOut: 180, lift: 22, scale: 0.96, blur: 0 },
    glide: { in: { dur: 340, bez: [0.05, 0.7, 0.1, 1] }, out: { dur: 200, bez: [0.3, 0, 0.8, 0.15] }, fadeIn: 220, fadeOut: 170, lift: 34, scale: 0.98, blur: 0 },
    pop: { in: { spring: [320, 15] }, out: { dur: 140, bez: [0.4, 0, 1, 1] }, fadeIn: 120, fadeOut: 120, lift: 0, scale: 0.82, blur: 0 },
    focus: { in: { dur: 300, bez: [0.16, 1, 0.3, 1] }, out: { dur: 180, bez: [0.7, 0, 0.84, 0] }, fadeIn: 260, fadeOut: 170, lift: 0, scale: 1.05, blur: 1 },
    snappy: { in: { dur: 110, bez: [0, 0, 0.2, 1] }, out: { dur: 80, bez: [0.4, 0, 1, 1] }, fadeIn: 100, fadeOut: 80, lift: 8, scale: 1, blur: 0 },
    fade: { in: { dur: 200, bez: [0.33, 1, 0.68, 1] }, out: { dur: 140, bez: [0.32, 0, 0.67, 0] }, fadeIn: 200, fadeOut: 140, lift: 0, scale: 1, blur: 0 }
};

// Small transitions inside something already on screen: hover/selection zoom, indicators,
// tooltips, menus, scrolling. Same character as the style, much shorter.
var MICRO = {
    spring: { dur: 180, bez: [0.22, 1, 0.36, 1] },
    glide: { dur: 220, bez: [0.05, 0.7, 0.1, 1] },
    pop: { dur: 200, bez: [0.34, 1.56, 0.64, 1] },
    focus: { dur: 180, bez: [0.16, 1, 0.3, 1] },
    snappy: { dur: 90, bez: [0, 0, 0.2, 1] },
    fade: { dur: 160, bez: [0.4, 0, 0.2, 1] }
};

var DEFAULTS = { style: "pop", speed: 100, cascade: false };
var CASCADE_MS = 32;

function val(cfg, key) {
    var v = cfg ? cfg[key] : undefined;
    return (v === undefined || v === null || v === "") ? DEFAULTS[key] : v;
}

// The cfg every other function takes: Appearance's stored settings plus the host's
// "Reduce motion".
function cfg(styleSettings, reduceMotion) {
    return Object.assign({}, styleSettings || {}, { reduceMotion: reduceMotion === true });
}

// "Reduce motion" (passed in as cfg.reduceMotion) turns every style into Fade, no cascade.
function reduced(cfg) {
    return !!cfg && (cfg.reduceMotion === true || cfg.reduceMotion === "true");
}

function styleName(cfg) {
    if (reduced(cfg))
        return "fade";
    var name = val(cfg, "style");
    return (typeof name === "string" && STYLES.hasOwnProperty(name)) ? name : DEFAULTS.style;
}

function style(cfg) {
    if (reduced(cfg))
        return STYLES.fade;
    var name = val(cfg, "style");
    return (typeof name === "string" && STYLES.hasOwnProperty(name)) ? STYLES[name] : STYLES[DEFAULTS.style];
}

// Time multiplier: 200% = everything twice as fast. Garbage (text, 0, negative) = 100%.
function speed(cfg) {
    var n = Number(val(cfg, "speed"));
    if (!isFinite(n) || n <= 0)
        n = DEFAULTS.speed;
    return Math.min(4, Math.max(0.25, n / 100));
}

// Micro transition for QML Behaviors: duration (ms, speed applied) and an Easing.BezierSpline curve.
function microMs(cfg) {
    return Math.round(MICRO[styleName(cfg)].dur / speed(cfg));
}

// The same for a Behavior that moves or sizes something (x, y, width, height, rotation, scale,
// a zoom): 0 with "Reduce motion", so it lands in the next frame instead of sliding (a fade
// stays a fade, a slide does not).
function moveMs(cfg) {
    return reduced(cfg) ? 0 : microMs(cfg);
}

function microCurve(cfg) {
    var b = MICRO[styleName(cfg)].bez;
    return [b[0], b[1], b[2], b[3], 1, 1];
}

// A hover, press or selection layer's fade (Colours.fill in StateLayer and ListRow):
// 0, so states change at once and a quick sweep of the pointer leaves no trail. A short fade is
// this one number (a fade stays a fade with "Reduce motion").
var STATE_FADE_MS = 0;

function stateMs(cfg) {
    return ms(cfg, STATE_FADE_MS);
}

// The micro curve for a height that something below follows (a list row opening): never past
// its end, so nothing under it bounces ("pop" overshoots).
function sizeCurve(cfg) {
    var b = MICRO[styleName(cfg)].bez;
    return [b[0], Math.min(1, b[1]), b[2], Math.min(1, b[3]), 1, 1];
}

// For hand-made choreographies (launch bounce, toast): their own durations, scaled by speed.
function ms(cfg, base) {
    return Math.round(base / speed(cfg));
}

// Real time (ms) until a run has visibly finished at this speed, cascade delay included: what a
// watchdog waits for. Leaving is done once faded out; a spring's tail after that is invisible.
function totalMs(st, entering, cfg, delay) {
    var visible = entering ? Math.max(motion(st, true).dur, st.fadeIn) : st.fadeOut;
    return (visible + (delay || 0)) / speed(cfg);
}

function cascade(cfg) {
    if (reduced(cfg))
        return false;
    var v = val(cfg, "cascade");
    return v === true || v === "true";
}

function bezier(x1, y1, x2, y2) {
    return function (x) {
        if (x <= 0)
            return 0;
        if (x >= 1)
            return 1;
        var lo = 0, hi = 1, t = x;
        for (var i = 0; i < 22; i++) {
            t = (lo + hi) / 2;
            var bx = 3 * x1 * t * (1 - t) * (1 - t) + 3 * x2 * t * t * (1 - t) + t * t * t;
            if (bx < x)
                lo = t;
            else
                hi = t;
        }
        return 3 * y1 * t * (1 - t) * (1 - t) + 3 * y2 * t * t * (1 - t) + t * t * t;
    };
}

// Damped spring from 0 to 1 (closed form, mass 1); may overshoot.
function spring(k, c) {
    var w0 = Math.sqrt(k), z = c / (2 * w0);
    var settle = 7 / (z * w0) * 1000;
    var f;
    if (z < 1) {
        var wd = w0 * Math.sqrt(1 - z * z);
        f = function (s) { return 1 - Math.exp(-z * w0 * s) * (Math.cos(wd * s) + (z * w0 / wd) * Math.sin(wd * s)); };
    } else {
        f = function (s) { return 1 - Math.exp(-w0 * s) * (1 + w0 * s); };
    }
    return { curve: function (ms) { return ms >= settle ? 1 : f(ms / 1000); }, dur: settle };
}

// { curve(ms) -> 0..1 (may overshoot), dur } for entering (true) or leaving (false).
function motion(st, entering) {
    var m = entering ? st.in : st.out;
    if (m.spring)
        return spring(m.spring[0], m.spring[1]);
    var e = bezier(m.bez[0], m.bez[1], m.bez[2], m.bez[3]);
    return { curve: function (ms) { return e(Math.min(1, ms / m.dur)); }, dur: m.dur };
}

// The style for a long way (`px`, a monitor's width or more): its own character, slow enough for the
// eye to follow. A spring still bounces at the end, but never more than TRAVEL_BOUNCE px past it:
// the share it overshoots by on a few px would be half a monitor here.
var TRAVEL_BOUNCE = 120;
function travel(st, px) {
    var far = Math.sqrt(Math.max(1, px / 2560));
    if (!st.in.spring) {
        var m = motion(st, true);
        var slower = Math.max(1.3, 260 / m.dur) * far;
        return { curve: function (ms) { return m.curve(ms / slower); }, dur: m.dur * slower };
    }
    var w0 = Math.sqrt(st.in.spring[0]) * 0.8 / far;
    var z = Math.min(0.99, st.in.spring[1] / (2 * Math.sqrt(st.in.spring[0])));
    var l = -Math.log(Math.min(Math.exp(-Math.PI * z / Math.sqrt(1 - z * z)), TRAVEL_BOUNCE / Math.max(1, px)));
    z = Math.max(z, l / Math.sqrt(Math.PI * Math.PI + l * l));
    return spring(w0 * w0, 2 * z * w0);
}

// Fade curve for leaving: even in and out. outCubic dropped 70% of the opacity in the first
// third, so an exit read as a cut.
function inOutQuad(x) {
    x = Math.min(1, Math.max(0, x));
    return x < 0.5 ? 2 * x * x : 1 - Math.pow(-2 * x + 2, 2) / 2;
}

function outCubic(x) {
    x = Math.min(1, Math.max(0, x));
    return 1 - (1 - x) * (1 - x) * (1 - x);
}
