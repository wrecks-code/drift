import QtQuick
import Quickshell
import "parts/privacyIndicator"
import "kit"
import "kit/motion"
import "kit/qs"
import "kit/bar"
import "kit/qs/look.js" as L

// "Reduce motion" on the hand-made animations outside the motion kit: the dock's launch
// bounce (surfaces/dock/Bounce.qml) and the privacy pill's breathe pulse; and a Behavior that moves something, the settings
// switch's knob. Each next to the same thing with motion, so a check that
// can't see the motion fails. Headless (offscreen, two windows only for the water's wave): `drift test calm`.
ShellRoot {

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 5000
    }
    Item {
        id: t
        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        readonly property var calm: ({ reduceMotion: true })
        readonly property var moving: ({ style: "pop" })

        // What is sized or placed from Appear (a bar widget's reveal, the dock's slide) and a
        // drawn icon that cycles while connecting.
        DriftReveal {
            id: revealCalm
            shown: false
            cfg: t.calm
            Item { implicitWidth: 200; implicitHeight: 20 }
        }
        DriftReveal {
            id: revealMoving
            shown: false
            cfg: t.moving
            onImplicitWidthChanged: if (shown && t.between(implicitWidth, 0, 200)) t.revealGrew = true
            Item { implicitWidth: 200; implicitHeight: 20 }
        }
        // The dock's window dots, a third window's dot growing in.
        WindowDots {
            id: dotsCalm
            count: 1
            cfg: t.calm
        }
        WindowDots {
            id: dotsMoving
            count: 1
            cfg: t.moving
            onImplicitWidthChanged: if (count === 3 && t.between(implicitWidth, 6, 26)) t.dotsGrew = true
        }
        property real dotsCalmAtOnce: 0
        property real dotsCalmOpacity: 1
        property bool dotsGrew: false
        Appear {
            id: slideCalm
            shown: false
            cfg: t.calm
        }
        Appear {
            id: slideMoving
            shown: false
            cfg: t.moving
            onTravelChanged: if (shown && t.between(travel, 0, 1)) t.slideTravelled = true
        }
        property var revealSeen: []
        property real t0: 0
        property var travelSeen: []
        FrameAnimation {
            id: watchFrames
            running: false
            onTriggered: {
                t.revealSeen = t.revealSeen.concat([revealCalm.implicitWidth]);
                t.travelSeen = t.travelSeen.concat([slideCalm.travel]);
            }
        }
        Glyph {
            id: glyphCalm
            width: 20
            height: 20
            kind: "connecting"
            still: true
        }
        Glyph {
            id: glyphMoving
            width: 20
            height: 20
            kind: "connecting"
        }
        property int glyphCalmStart: 0
        property int glyphMovingStart: 0

        Item {
            id: iconCalm
            property real lift: 0
            property real lowest: 0
            onLiftChanged: lowest = Math.min(lowest, lift)
        }
        Item {
            id: iconMoving
            property real lift: 0
            property real lowest: 0
            onLiftChanged: lowest = Math.min(lowest, lift)
        }
        Bounce {
            id: bounceCalm
            icon: iconCalm
            cfg: t.calm
            size: 48
        }
        Bounce {
            id: bounceMoving
            icon: iconMoving
            cfg: t.moving
            size: 48
        }

        PrivacyCapsule {
            id: pulseCalm
            width: 40
            height: 20
            items: ["mic"]
            variant: "breathe"
            look: ({ motion: t.calm, surfaceText: "white", fontFamily: "Manrope" })
        }
        PrivacyCapsule {
            id: pulseMoving
            width: 40
            height: 20
            items: ["mic"]
            variant: "breathe"
            look: ({ motion: t.moving, surfaceText: "white", fontFamily: "Manrope" })
        }

        // What any frame showed: a step waits for the end and checks these, not a value
        // sampled after a fixed time.
        property bool switchSlid: false
        property bool switchCalmMid: false
        property bool foldGrew: false
        property bool foldCalmMid: false
        property bool revealGrew: false
        property bool slideTravelled: false
        function between(v, a, b) {
            return v > a && v < b;
        }
        DriftSwitch {
            id: switchCalm
            motion: t.calm
            onKnobXChanged: if (checked && t.between(knobX, t.switchCalmStart, width - 24 - 4)) t.switchCalmMid = true
        }
        DriftSwitch {
            id: switchMoving
            motion: t.moving
            onKnobXChanged: if (checked && t.between(knobX, t.switchMovingStart, width - 24 - 4)) t.switchSlid = true
        }
        // A popout's app list is as tall as its rows, and slides from one height to the next.
        component Apps: ProcList {
            id: apps
            property var seen: []
            width: 300
            settleMs: 1200
            onImplicitHeightChanged: seen.push(implicitHeight)
            function fill(n) {
                rows = Array.from({ length: n }, (_, i) => ({ name: "App " + i, icon: "", values: ["1%"], fraction: 0.1 }));
                // Two of one name are one row.
                if (n > 0)
                    rows = rows.concat([rows[0]]);
            }
            function between(a, b) {
                return seen.filter(h => h > a * rowH && h < b * rowH).length;
            }
        }
        Apps {
            id: listCalm
            look: Object.assign({}, L.defaults, { motion: t.calm })
            Component.onCompleted: fill(5)
        }
        Apps {
            id: listMoving
            look: Object.assign({}, L.defaults, { motion: t.moving })
            Component.onCompleted: fill(5)
        }
        function listRows(n) {
            for (const l of [listCalm, listMoving]) {
                l.seen = [];
                l.fill(n);
            }
        }
        function refill(n) {
            listCalm.fill(n);
            listMoving.fill(n);
        }
        function listsAt(n) {
            return [listCalm, listMoving].every(l => l.implicitHeight === n * l.rowH);
        }
        function listInfo() {
            return [listCalm, listMoving].map(l => l.implicitHeight + "/" + l.rowH + " " + l.seen.join(",")).join(" | ");
        }
        // Something that opens inside a panel (a folded card, polkit's details, a join form).
        Fold {
            id: foldCalm
            width: 200
            cfg: t.calm
            onImplicitHeightChanged: if (open && t.between(implicitHeight, 0, 100)) t.foldCalmMid = true
            Item { width: 200; implicitHeight: 100 }
        }
        Fold {
            id: foldMoving
            width: 200
            cfg: t.moving
            onImplicitHeightChanged: if (open && t.between(implicitHeight, 0, 100)) t.foldGrew = true
            Item { width: 200; implicitHeight: 100 }
        }
        // water's wave rolls on its own clock in a window that shows, also on a level that
        // stays; still with Reduce motion and in a hidden window (offscreen windows, no compositor).
        FloatingWindow {
            implicitWidth: 200
            implicitHeight: 80
            visible: true
            TimeFill {
                id: waterMoving
                width: 200
                height: 40
                level: 0.5
                cfg: t.moving
            }
            TimeFill {
                id: waterCalm
                y: 40
                width: 200
                height: 40
                level: 0.5
                cfg: t.calm
            }
        }
        FloatingWindow {
            implicitWidth: 200
            implicitHeight: 40
            visible: false
            TimeFill {
                id: waterHidden
                width: 200
                height: 40
                level: 0.5
                cfg: t.moving
            }
        }
        ListRow {
            id: rowQuiet
            width: 200
            selected: true
            text: "Picked"
        }
        property real switchCalmStart: 0
        property real switchMovingStart: 0

        Component.onCompleted: run.steps([() => {
                    t.switchCalmStart = switchCalm.knobX;
                    t.switchMovingStart = switchMoving.knobX;
                    switchCalm.checked = true;
                    switchMoving.checked = true;
                }, [() => switchMoving.knobX === switchMoving.width - 24 - 4 && switchCalm.knobX === switchCalm.width - 24 - 4, () => {
                    t.check("switch: with motion the knob slides", t.switchSlid, [t.switchMovingStart, switchMoving.knobX]);
                    t.check("switch: Reduce motion puts the knob at its end in the next frame", !t.switchCalmMid, [t.switchCalmStart, switchCalm.knobX]);
                    t.check("fold: shut, it takes no room", foldCalm.implicitHeight === 0 && !foldCalm.visible && foldMoving.implicitHeight === 0);
                    foldCalm.open = true;
                    foldMoving.open = true;
                }], [() => foldMoving.implicitHeight === 100 && !foldMoving.moving && foldCalm.share === 1 && waterMoving.roll > 0.2, () => {
                    t.check("water: with motion its wave rolls on its own, the level standing still", waterMoving.rolling && waterMoving.roll > 0.2, waterMoving.roll);
                    t.check("water: Reduce motion holds its wave still", !waterCalm.rolling && waterCalm.roll === 0, waterCalm.roll);
                    t.check("water: in a hidden window its wave stands still", !waterHidden.rolling && waterHidden.roll === 0, waterHidden.roll);
                    t.check("list row: the picked row has the selected fill", rowQuiet.color == Colours.selected, rowQuiet.color);
                    t.check("fold: with motion it opens over several frames", t.foldGrew, foldMoving.implicitHeight);
                    t.check("fold: Reduce motion has it open in the next frame, faded in", !t.foldCalmMid && foldCalm.implicitHeight === 100 && foldCalm.share === 1 && !foldCalm.moving, [foldCalm.implicitHeight, foldCalm.share]);
                }], [50, () => {
                    bounceCalm.bounce();
                    bounceMoving.bounce();
                }], [() => iconMoving.lowest < -5, () => {
                    t.check("dock: the launch bounce runs with motion", iconMoving.lowest < -5, iconMoving.lowest);
                    t.check("dock: Reduce motion leaves the bounce out", !bounceCalm.running && iconCalm.lowest === 0, iconCalm.lowest);
                }], [() => pulseMoving.opacity < 0.95, () => {
                    t.check("privacy: the breathe pulse runs with motion", pulseMoving.opacity < 0.95, pulseMoving.opacity);
                    t.check("privacy: Reduce motion holds the capsule steady", pulseCalm.opacity === 1, pulseCalm.opacity);
                    t.glyphCalmStart = glyphCalm.pulse;
                    t.glyphMovingStart = glyphMoving.pulse;
                    watchFrames.running = true;
                    revealCalm.shown = true;
                    revealMoving.shown = true;
                    slideCalm.shown = true;
                    slideMoving.shown = true;
                    dotsCalm.count = 3;
                    dotsMoving.count = 3;
                    t.dotsCalmAtOnce = dotsCalm.implicitWidth;
                    t.dotsCalmOpacity = dotsCalm.children.find(c => c.index === 2)?.appear.o ?? 1;
                }], [() => t.revealGrew && t.slideTravelled && t.revealSeen.length > 0 && t.dotsGrew && dotsMoving.implicitWidth === 26, () => {
                    t.check("dock dots: with motion a new window's dot grows in", t.dotsGrew && dotsMoving.implicitWidth === 26, dotsMoving.implicitWidth);
                    t.check("dock dots: Reduce motion puts them at full size at once, only fading", t.dotsCalmAtOnce === 26 && t.dotsCalmOpacity < 1, [t.dotsCalmAtOnce, t.dotsCalmOpacity]);
                    t.check("reveal: with motion the width grows over time", t.revealGrew, revealMoving.implicitWidth);
                    t.check("reveal: Reduce motion has the full width from the first frame", t.revealSeen.length > 0 && t.revealSeen.every(w => w === 200), t.revealSeen.join(" "));
                    t.check("slide: with motion it travels in", t.slideTravelled, slideMoving.travel);
                    t.check("slide: Reduce motion travels nowhere (the dock's offset is 0)", t.travelSeen.every(v => v === 0) && slideCalm.room === 1, [t.travelSeen.join(" "), slideCalm.room]);
                }],
            // step-exempt: a second of frames is what is watched: the glyph cycles with motion and holds one frame without
            [1000, () => {
                    watchFrames.running = false;
                    t.check("glyph: connecting cycles with motion", glyphMoving.pulse !== t.glyphMovingStart || glyphMoving.blinkOn === false, [t.glyphMovingStart, glyphMoving.pulse]);
                    t.check("glyph: Reduce motion holds one frame", glyphCalm.pulse === t.glyphCalmStart, [t.glyphCalmStart, glyphCalm.pulse]);
                }],
            // A length that goes back and forth, each time for less than settleMs.
            [() => t.listsAt(5), () => t.listRows(4)],
            [300, () => t.refill(5)],
            [300, () => t.refill(3)],
            [300, () => t.refill(5)],
            // step-exempt: the height must hold past settleMs, counted from the first dip
            [1300, () => {
                    t.check("app list: one that flickers between two lengths keeps its height", t.listsAt(5) && listMoving.seen.length === 0 && listCalm.seen.length === 0, t.listInfo());
                    t.listRows(2);
                }],
            [() => t.listsAt(2), () => {
                    t.check("app list: fewer rows for a while, it slides to their height", t.listsAt(2) && listMoving.between(2, 5) > 0, t.listInfo());
                    t.check("app list: Reduce motion goes there in one step", listCalm.seen.length === 1, t.listInfo());
                    t.listRows(4);
                }],
            // Before settleMs could have passed: growing and another tab wait for nothing.
            [() => t.listsAt(4), () => {
                    t.check("app list: more rows, it grows at once", t.listsAt(4) && listMoving.between(2, 4) > 0, t.listInfo());
                    t.t0 = Date.now();
                    for (const l of [listCalm, listMoving]) {
                        l.view = "ram";
                        l.measuring = true;
                    }
                    t.listRows(0);
                }],
            // step-exempt: nothing may move while the other tab is being measured
            [300, () => {
                    t.check("app list: another tab that is still being measured keeps the height", t.listsAt(4) && listMoving.seen.length === 0, t.listInfo());
                    for (const l of [listCalm, listMoving])
                        l.measuring = false;
                    t.t0 = Date.now();
                    t.listRows(1);
                }],
            [() => t.listsAt(1), () => t.check("app list: then it slides to its own height without waiting", t.listsAt(1) && listMoving.between(1, 4) > 0 && Date.now() - t.t0 < listMoving.settleMs, [Date.now() - t.t0, t.listInfo()])]])
    }
}
