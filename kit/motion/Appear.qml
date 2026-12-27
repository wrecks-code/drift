import QtQuick
import "motion.js" as M

// Drives one thing in or out with the Drift motion style. Hosts read:
//   p      motion progress 0 (gone) .. 1 (in place), may overshoot with springs
//   o      opacity 0..1
//   s      scale to apply (style's start scale -> 1)
//   lift   px offset (style's travel, scaled by `unit`)
//   blur   0..1 for MultiEffect.blur (Focus style only)
//   present  true while visible or still leaving: keep the surface mapped
//   room   0..1, for a size that makes room (a width, a row's height): p, but with "Reduce motion"
//          1 for as long as it is present, so nothing grows or shrinks over time
//   travel 0..1, for a distance it comes from (an offset, a slide): 1 - p, 0 with "Reduce motion"
// Geometry outside this folder takes room, travel, s or lift, never p itself (`drift lint`).
// `cfg` = the driftStyle settings object; `index` staggers entering when Cascade is on.
// Leaving is never staggered, so everything goes out on one timeline.
Item {
    id: a

    property bool shown: false
    property var cfg: ({})
    property int index: 0
    property real unit: 1
    // Leaving takes this many times longer. 1 for things you close yourself (launcher, dock);
    // DriftReveal uses more for bar widgets that leave on their own, where a 140 ms exit read as a
    // cut (the network pill seemed to vanish without any animation).
    property real leaveScale: 1

    property real p: 0
    property real o: 0
    readonly property var st: M.style(cfg)
    readonly property real s: st.scale + (1 - st.scale) * p
    readonly property real lift: (1 - p) * st.lift * unit
    // Entering: blur clears over the whole motion (eased), so the panel is already visible while it
    // pulls into focus; tied to opacity it was gone within ~4 frames, before anyone saw it.
    // Leaving: blurs as it fades.
    property real _blurK: 1
    readonly property real blur: st.blur * _blurK
    readonly property bool running: frames.running
    readonly property bool present: shown || o > 0.002
    readonly property bool reduced: M.reduced(cfg)
    readonly property real room: reduced ? (present ? 1 : 0) : p
    readonly property real travel: reduced ? 0 : 1 - p

    signal settled(bool shown)

    visible: false
    width: 0
    height: 0

    property var _anim: null
    // Tests only: lets them stop the frames to prove the watchdog lands the end state.
    property alias _frames: frames
    property bool _ready: false

    Component.onCompleted: {
        p = shown ? 1 : 0;
        o = p;
        _blurK = 1 - p;
        _ready = true;
    }

    onShownChanged: if (_ready) start()

    function start() {
        // `instant` in cfg: the end state at once, no motion (the bar while it comes back from
        // under a fullscreen window: nothing there should play in).
        if (cfg && cfg.instant === true) {
            finish();
            return;
        }
        const entering = shown;
        _anim = {
            t0: Date.now(),
            to: entering ? 1 : 0,
            pFrom: p,
            oFrom: o,
            m: M.motion(st, entering),
            fade: entering ? st.fadeIn : st.fadeOut,
            delay: entering && M.cascade(cfg) ? index * M.CASCADE_MS : 0,
            speed: M.speed(cfg) / (entering ? 1 : Math.max(1, leaveScale))
        };
        frames.running = true;
        watchdog.interval = Math.ceil(M.totalMs(st, entering, cfg, _anim.delay) * (entering ? 1 : Math.max(1, leaveScale))) + 400;
        watchdog.restart();
        step();
    }

    // Jump to the end state without animating (also what the watchdog does).
    function finish() {
        const was = _anim;
        p = shown ? 1 : 0;
        o = p;
        _blurK = 1 - p;
        _anim = null;
        frames.running = false;
        watchdog.stop();
        if (was)
            settled(shown);
    }

    function step() {
        const x = _anim;
        if (!x)
            return;
        const t = (Date.now() - x.t0) * x.speed - x.delay;
        if (t < 0)
            return;
        p = x.pFrom + (x.to - x.pFrom) * x.m.curve(t);
        o = x.oFrom + (x.to - x.oFrom) * (x.to === 1 ? M.outCubic(t / x.fade) : M.inOutQuad(t / x.fade));
        _blurK = x.to === 1 ? Math.min(_blurK, 1 - M.inOutQuad(t / Math.max(x.m.dur, x.fade))) : Math.max(_blurK, 1 - o);
        if (t >= Math.max(x.m.dur, x.fade)) {
            p = x.to;
            o = x.to;
            _blurK = 1 - x.to;
            _anim = null;
            frames.running = false;
            watchdog.stop();
            settled(x.to === 1);
        }
    }

    FrameAnimation {
        id: frames
        onTriggered: a.step()
    }

    // Frames only come while the compositor repaints. If they stall (static screen, hidden
    // surface, a hung render thread), this lands the end state anyway, so nothing is left
    // half-visible or mapped with the keyboard grabbed.
    Timer {
        id: watchdog
        onTriggered: a.finish()
    }
}
