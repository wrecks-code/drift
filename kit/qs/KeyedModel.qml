import QtQuick

// A list model kept in step with an array by key: rows are inserted, moved and marked as
// leaving, never rebuilt, so a delegate that stays stays (its animations run) and one that leaves
// can animate out. The dock's sync was the seed.
//
//   KeyedModel { id: m; source: someArray; key: v => v.id }
//   Repeater { model: m; delegate: Item { required property var key; required property bool leaving
//       readonly property var value: m.values[key] … ; when its leave is over: m.done(key) } }
//
// Each row has `key` and `leaving`. `values` maps a key to its item in `source` (a fresh object on
// every change, so a binding on `m.values[key]` follows); a leaving row's value is the last one it
// had. A key that comes back while leaving stays in its row. `live` counts the rows not leaving.
// With `keepLeaving: false` a row goes at once (no delegate to report).
ListModel {
    id: m

    property var source: []
    property var key: v => v
    property bool keepLeaving: true
    property var values: ({})
    property int live: 0

    onSourceChanged: sync()
    onKeyChanged: sync()
    Component.onCompleted: sync()

    function indexOfKey(k) {
        for (let i = 0; i < count; i++)
            if (get(i).key === k)
                return i;
        return -1;
    }

    function sync() {
        const items = Array.from(source ?? []);
        const want = [];
        const next = Object.assign({}, values);
        for (const v of items) {
            const k = String(key(v));
            if (want.includes(k))
                continue;
            want.push(k);
            next[k] = v;
        }
        // Gone: leaving (or out at once); back: in its row again.
        for (let i = count - 1; i >= 0; i--) {
            const r = get(i);
            const keep = want.includes(r.key);
            if (!keep && !keepLeaving) {
                delete next[r.key];
                remove(i);
            } else if (r.leaving === keep) {
                setProperty(i, "leaving", !keep);
            }
        }
        // The values before the new rows: a delegate is made inside insert() and reads its value
        // at once; rows that went above still had theirs.
        values = next;
        // In order: leaving rows keep their place, the others move in among them.
        let pos = 0;
        for (const k of want) {
            while (pos < count && get(pos).leaving)
                pos++;
            const j = indexOfKey(k);
            if (j === -1)
                insert(pos, { key: k, leaving: false });
            else if (j !== pos)
                move(j, pos, 1);
            pos++;
        }
        live = want.length;
    }

    // A leaving row's delegate is done: the row goes.
    function done(k) {
        const i = indexOfKey(String(k));
        if (i === -1 || !get(i).leaving)
            return;
        remove(i);
        const next = Object.assign({}, values);
        delete next[k];
        values = next;
    }
}
