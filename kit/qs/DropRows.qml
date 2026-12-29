import QtQuick
import "../motion"
import "../motion/motion.js" as M

// A popout without a card (`bare`): a pill on top with `rounds` round buttons to its right, and
// under it one pill per item of `source`. They come as drops: one under the bar's icon that
// stretches into the top pill and the buttons, and from it one drop per row that falls, pinches
// off and runs out into its pill. A row that comes or goes drops out of the one above or goes back
// into it. "Reduce motion": all in place at once.
// The bodies are drawn here. The owner's content lies on them: the top pill's in `headX`,
// `headWidth` and `headInk`, a button round `roundX(i)`, and as `delegate`
// a DropRow with the row's own.
Item {
    id: popout

    property var source: []
    property alias key: model.key
    property int rounds: 0
    property alias delegate: pills.delegate
    readonly property alias model: model

    // From the card: in, or on its way out; and the icon's centre in here.
    readonly property bool shown: parent?.shown ?? true
    readonly property real originX: Math.max(pillH / 2, Math.min(width - pillH / 2, parent?.originX ?? width))

    readonly property var cfg: DriftSettings.motion
    readonly property bool reduced: M.reduced(cfg)
    readonly property real pillH: Sizes.iconL + 2 * Sizes.spaceL
    readonly property real gap: Sizes.spaceSM
    readonly property real pitch: pillH + gap
    // The liquid between two drops at its thickest.
    readonly property real neckMost: pillH
    readonly property bool moving: first.running || firstRun.running || neck.running || items.some(d => d.moving)

    readonly property real headWidth: mix(dropH, headW, spread)
    readonly property real headX: mix(originX, headW / 2, spread) - headWidth / 2
    readonly property real headInk: ink(spread)
    readonly property real headW: width - rounds * pitch
    function roundX(i) {
        return width - pillH / 2 - (rounds - 1 - i) * pitch;
    }

    implicitHeight: (model.count + 1) * pitch - gap

    // A spring's way past its end, held back: the pills below ride on it.
    function eased(p) {
        return p > 1 ? 1 + (p - 1) * 0.5 : Math.max(0, p);
    }
    function mix(from, to, t) {
        return from + (to - from) * t;
    }

    KeepAlive {
        running: popout.moving
    }

    Appear {
        id: first
        shown: popout.shown
        cfg: popout.cfg
    }
    // A drop runs out into its pill without a bounce: the pill's ends stay where they land.
    component Run: NumberAnimation {
        property bool out: false
        duration: M.reduced(DriftSettings.motion) ? 0 : M.ms(DriftSettings.motion, out ? 260 : 130)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: M.sizeCurve(DriftSettings.motion)
    }
    // A drop's height before it has grown.
    readonly property real dropH: pillH * Math.min(1, mix(0.4, 1, first.room))
    readonly property bool wide: shown && first.room > 0.4
    onWideChanged: if (wide)
        neck.restart()
    property real spread: wide ? 1 : 0
    Behavior on spread {
        // M.ms and M.sizeCurve in Run.
        Run {
            id: firstRun
            out: popout.wide
        }
    }
    // On the way back the pills flow together again.
    function flow(neck, spread, stays) {
        return stays ? neck : reduced ? 0 : neckMost * Math.min(0.6, 1 - spread);
    }
    // The content is in once the pill has reached it.
    function ink(spread) {
        return Math.max(0, (spread - 0.75) * 4);
    }
    NumberAnimation {
        id: neck
        target: popout
        property: "firstNeck"
        from: popout.neckMost
        to: 0
        duration: M.reduced(popout.cfg) ? 0 : M.ms(popout.cfg, 340)
        easing.type: Easing.InQuad
    }
    property real firstNeck: 0

    // How many rows may fall: one after the other.
    property int released: 0
    Timer {
        interval: M.ms(popout.cfg, 55)
        repeat: true
        running: popout.shown && popout.released < model.count && (popout.reduced || popout.wide)
        triggeredOnStart: true
        onTriggered: popout.released = popout.reduced ? model.count : popout.released + 1
    }

    property int made: 0
    readonly property var items: {
        made;
        return Array.from({ length: model.count }, (_, i) => pills.itemAt(i)).filter(d => d);
    }
    // Past the pills on every side: the liquid between them bulges.
    readonly property real room: Sizes.spaceXL
    readonly property var shapes: {
        const h = dropH;
        const y = pillH / 2;
        const out = [{ x: headX + headWidth / 2, y: y, w: headWidth, h: h, neck: 0 }];
        for (let i = 0; i < rounds; i++)
            out.push({ x: mix(originX, roundX(i), spread), y: y, w: h, h: h, neck: flow(firstNeck, spread, shown) });
        for (const d of items)
            out.push({ x: d.midX, y: d.midY, w: d.bodyW, h: h, neck: flow(d.neck, d.spread, d.stays) });
        return out.map(s => Object.assign(s, { x: s.x + room, y: s.y + room }));
    }
    // One Drops holds 16 shapes; a longer list goes on in the next, without a neck between the two.
    Repeater {
        model: Math.ceil(popout.shapes.length / 16)

        delegate: Drops {
            required property int index
            x: -popout.room
            y: -popout.room
            width: popout.width + 2 * popout.room
            height: popout.height + 2 * popout.room
            shapes: popout.shapes.slice(16 * index, 16 * index + 16)
        }
    }

    KeyedModel {
        id: model
        source: popout.source
    }
    Repeater {
        id: pills
        model: model
        onItemAdded: popout.made++
        onItemRemoved: popout.made++
    }
}
