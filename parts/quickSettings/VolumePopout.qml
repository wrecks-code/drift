import QtQuick
import "../../kit/motion"
import "../../kit/motion/motion.js" as M
import "../../kit/qs"
import "../../kit/services" as K
import "../../kit/services/outputs.js" as Outputs

// The volume icon's own popout (right click): the output in use, the system sounds and every app that
// plays or did and is still open (AppMemory), each a pill like the OSD's, with no card around them (the popout's `bare`). They come as drops: one
// under the icon that stretches into the output's pill and the settings button, and from it one
// drop per app that falls, pinches off and runs out into its pill. An app that starts or stops
// playing drops out of the one above or goes back into it. "Reduce motion": all in place at once.
Item {
    id: popout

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
    readonly property bool moving: first.running || firstRun.running || neck.running || drops.items.some(d => d.moving)

    implicitHeight: (rows.count + 1) * pitch - gap

    // A spring's way past its end, held back: the pills below ride on it.
    function eased(p) {
        return p > 1 ? 1 + (p - 1) * 0.5 : Math.max(0, p);
    }
    function mix(from, to, t) {
        return from + (to - from) * t;
    }

    K.ServiceRef {
        service: K.Audio
    }
    K.ServiceRef {
        service: K.SystemSounds
    }
    KeepAlive {
        running: popout.moving
    }

    // ---- the first drop: the output and the settings button ----

    Appear {
        id: first
        shown: popout.shown
        cfg: popout.cfg
    }
    // A drop runs out into its pill without a bounce: the pill's ends stay where they land.
    component Run: NumberAnimation {
        property bool out: false
        duration: popout.reduced ? 0 : M.ms(popout.cfg, out ? 260 : 130)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: M.sizeCurve(popout.cfg)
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
    readonly property real outputW: width - pillH - gap

    // How many apps may fall: one after the other.
    property int released: 0
    Timer {
        interval: M.ms(popout.cfg, 55)
        repeat: true
        running: popout.shown && popout.released < rows.count && (popout.reduced || popout.wide)
        triggeredOnStart: true
        onTriggered: popout.released = popout.reduced ? rows.count : popout.released + 1
    }

    Drops {
        id: drops
        // Past the pills on every side: the liquid between them bulges.
        readonly property real room: Sizes.spaceXL
        x: -room
        y: -room
        width: parent.width + 2 * room
        height: parent.height + 2 * room
        property int made: 0
        readonly property var items: {
            made;
            return Array.from({ length: rows.count }, (_, i) => pills.itemAt(i)).filter(d => d);
        }
        shapes: {
            const h = popout.dropH;
            const y = popout.pillH / 2;
            const out = [{
                    x: popout.mix(popout.originX, popout.outputW / 2, popout.spread),
                    y: y,
                    w: popout.mix(h, popout.outputW, popout.spread),
                    h: h,
                    neck: 0
                }, {
                    x: popout.mix(popout.originX, popout.width - popout.pillH / 2, popout.spread),
                    y: y,
                    w: h,
                    h: h,
                    neck: popout.flow(popout.firstNeck, popout.spread, popout.shown)
                }].concat(items.map(d => ({ x: d.midX, y: d.midY, w: d.bodyW, h: h, neck: popout.flow(d.neck, d.spread, d.stays) })));
            return out.map(s => Object.assign(s, { x: s.x + room, y: s.y + room }));
        }
    }

    VolumePill {
        objectName: "volumeOutput"
        width: popout.outputW
        height: popout.pillH
        bodyX: drops.shapes[0].x - drops.room - bodyWidth / 2
        bodyWidth: drops.shapes[0].w
        ink: popout.ink(popout.spread)
        name: K.Audio.sink ? K.Audio.displayName(K.Audio.sink) : "No output"
        iconName: Outputs.materialIcon(Outputs.kind(K.Audio.sink, K.Audio.deviceForms))
        value: K.Audio.volume
        muted: K.Audio.muted
        enabled: !!K.Audio.sink?.audio
        onMoved: v => K.Audio.setVolume(v * 100)
        onMuteTapped: K.Audio.toggleMute()
    }

    signal settingsRequested

    IconButton {
        objectName: "volumeSettings"
        x: popout.width - popout.pillH + (popout.pillH - width) / 2
        y: (popout.pillH - height) / 2
        size: "l"
        opacity: popout.spread
        iconName: "settings"
        text: "Sound settings"
        tipAlign: Qt.AlignRight
        onClicked: popout.settingsRequested()
    }

    // ---- the system sounds and the apps ----

    readonly property var systemSounds: ({ key: "system sounds", name: "System sounds", system: true })
    readonly property var apps: [systemSounds].concat(AppMemory.listed())
    KeyedModel {
        id: rows
        source: popout.apps
        key: a => a.key
    }

    Repeater {
        id: pills
        model: rows
        onItemAdded: drops.made++
        onItemRemoved: drops.made++

        delegate: Item {
            id: drop
            required property string key
            required property bool leaving
            required property int index
            readonly property var app: rows.values[key] ?? popout.apps.find(a => a.key === key) ?? null
            // The app as the launcher names it; PipeWire often only has the program's name.
            readonly property bool system: app?.system ?? false
            readonly property var entry: app && !system ? AppLookup.resolveEntry(app.key, app.name, 0) : null

            readonly property real fallen: popout.eased(fall.room)
            // Playing and the popout open; else it goes back into the one above.
            readonly property bool stays: popout.shown && !leaving
            readonly property bool wide: fall.shown && fall.room > 0.7
            onWideChanged: if (wide)
                snap.restart()
            property real spread: wide ? 1 : 0
            Behavior on spread {
                // M.ms and M.sizeCurve in Run.
                Run {
                    id: run
                    out: drop.wide
                }
            }
            property real neck: 0
            readonly property bool moving: fall.running || run.running || snap.running || pill.moving
            // Its place hangs on the ones above it, so a bounce runs down the row.
            readonly property real midY: popout.pillH / 2 + popout.pitch * drops.items.reduce((sum, d) => d.index <= index ? sum + d.fallen : sum, 0)
            readonly property real bodyW: popout.mix(popout.dropH, popout.width, spread)
            readonly property real midX: popout.mix(popout.originX, popout.width / 2, spread)

            y: midY - popout.pillH / 2
            width: popout.width
            height: popout.pillH

            Appear {
                id: fall
                shown: drop.stays && popout.released > drop.index
                cfg: popout.cfg
                onPresentChanged: if (!present && drop.leaving)
                    rows.done(drop.key)
            }
            NumberAnimation {
                id: snap
                target: drop
                property: "neck"
                from: popout.neckMost
                to: 0
                duration: M.reduced(popout.cfg) ? 0 : M.ms(popout.cfg, 340)
                easing.type: Easing.InQuad
            }

            VolumePill {
                id: pill
                objectName: "app-" + drop.key
                anchors.fill: parent
                bodyX: drop.midX - drop.bodyW / 2
                bodyWidth: drop.bodyW
                ink: popout.ink(drop.spread)
                app: !drop.system
                iconName: "notifications"
                appIcon: IconFiles.path(drop.entry?.icon ?? "") || IconFiles.path(drop.app?.icon ?? "")
                name: drop.entry?.name || (drop.app?.name ?? "")
                silent: drop.app?.silent ?? false
                value: drop.system ? K.SystemSounds.volume : AppMemory.volume(drop.app)
                muted: drop.system ? K.SystemSounds.muted : AppMemory.muted(drop.app)
                enabled: !drop.leaving
                onMoved: v => drop.system ? K.SystemSounds.setVolume(v * 100) : AppMemory.setVolume(drop.app, v)
                onMuteTapped: drop.system ? K.SystemSounds.toggleMute() : AppMemory.toggleMute(drop.app)
            }
        }
    }
}
