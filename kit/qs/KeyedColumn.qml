import QtQuick
import "../motion"

// Rows that come and go by data, in a popout (STANDARDS: "a KeyedModel with an Appear each").
// One `delegate` per item of `source`, kept by `key` (KeyedModel), so a row that stays stays (its
// state, its focus). A row that comes grows to its height and fades in, one that goes shrinks and
// fades out, then leaves the model (Appear: `room` and `o`); what is below slides along, and the card
// with it. The rows there when the column is made are in place at once. "Reduce motion": in and out
// in one frame. `gap` is the space between two rows and grows and shrinks with the row below it.
//
//   KeyedColumn { width: parent.width; source: list; key: v => v.id; delegate: Component { PageRow { required property var modelData … } } }
//
// The delegate's root takes `required property var modelData` as in a Repeater (made with it, kept
// up to date after); a leaving row keeps the last value it had.
Column {
    id: col

    property var source: []
    property var key: v => v
    property Component delegate: null
    property real gap: 0
    property var cfg: DriftSettings.motion
    // The rows that are not leaving.
    readonly property int live: rows.live

    // The delegates of the rows that are not leaving (for tests).
    function rowItems() {
        const out = [];
        for (const c of col.children)
            if (c.item && !c.leaving)
                out.push(c.item);
        return out;
    }

    property bool _ready: false
    Component.onCompleted: Qt.callLater(() => col._ready = true)

    KeyedModel {
        id: rows
        source: col.source
        key: col.key
    }

    Repeater {
        model: rows

        delegate: Item {
            id: slot
            required property string key
            required property bool leaving
            required property int index
            // A new row is in the model a moment before its value: then the source's own entry.
            readonly property var value: rows.values[key] ?? Array.from(col.source ?? []).find(v => String(col.key(v)) === key) ?? null
            // Rows there from the start are in place; a later one starts out and comes in.
            property bool entered: !col._ready
            readonly property real above: index > 0 ? col.gap : 0
            readonly property real room: Math.max(0, Math.min(1, ap.room))

            width: col.width
            property Item item: null
            height: Math.round(((item?.height ?? 0) + above) * room)
            clip: room < 1
            function make() {
                if (!item && col.delegate && value !== null)
                    item = col.delegate.createObject(holder, { modelData: value, width: Qt.binding(() => slot.width) });
            }
            onValueChanged: make()
            Component.onCompleted: {
                make();
                // Settled once: the assignment ends the binding, else `_ready` turning true would
                // fold the first rows away again.
                if (entered)
                    entered = true;
                else
                    Qt.callLater(() => slot.entered = true);
            }

            Appear {
                id: ap
                shown: slot.entered && !slot.leaving
                cfg: col.cfg
                onSettled: shown => {
                    if (!shown)
                        rows.done(slot.key);
                }
            }

            Item {
                id: holder
                y: slot.above
                width: slot.width
                height: slot.item?.height ?? 0
                opacity: ap.o
            }
            Binding {
                target: slot.item
                property: "modelData"
                value: slot.value
                when: slot.item !== null && slot.value !== null
            }
        }
    }
}
