import QtQuick
import "../motion"
import "../motion/motion.js" as M

// One row of a DropRows, its `delegate`: `value` is the item, the content lies on the body from
// `bodyX`, `bodyW` wide, and is in by `ink`. `busy`: something in the content moves.
Item {
    id: drop

    required property DropRows rows
    required property string key
    required property bool leaving
    required property int index
    readonly property var value: rows.model.values[key] ?? null
    property bool busy: false

    readonly property real fallen: rows.eased(fall.room)
    // In the list and the popout open; else it goes back into the one above.
    readonly property bool stays: rows.shown && !leaving
    readonly property bool wide: fall.shown && fall.room > 0.7
    onWideChanged: if (wide)
        snap.restart()
    property real spread: wide ? 1 : 0
    Behavior on spread {
        // M.ms and M.sizeCurve in Run.
        DropRows.Run {
            id: run
            out: drop.wide
        }
    }
    property real neck: 0
    readonly property bool moving: fall.running || run.running || snap.running || busy
    // Its place hangs on the ones above it, so a bounce runs down the list.
    readonly property real midY: rows.pillH / 2 + rows.pitch * rows.items.reduce((sum, d) => d.index <= index ? sum + d.fallen : sum, 0)
    readonly property real bodyW: rows.mix(rows.dropH, rows.width, spread)
    readonly property real midX: rows.mix(rows.originX, rows.width / 2, spread)
    readonly property real bodyX: midX - bodyW / 2
    readonly property real ink: rows.ink(spread)

    y: midY - rows.pillH / 2
    width: rows.width
    height: rows.pillH
    enabled: !leaving

    Appear {
        id: fall
        shown: drop.stays && drop.rows.released > drop.index
        cfg: drop.rows.cfg
        onPresentChanged: if (!present && drop.leaving)
            drop.rows.model.done(drop.key)
    }
    NumberAnimation {
        id: snap
        target: drop
        property: "neck"
        from: drop.rows.neckMost
        to: 0
        duration: M.reduced(drop.rows.cfg) ? 0 : M.ms(drop.rows.cfg, 340)
        easing.type: Easing.InQuad
    }
}
