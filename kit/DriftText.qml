import QtQuick
import "qs"

// A text field for one setting of the page; saved when the edit ends. `check(text)` (kit/qs/fields.js
// has the common ones) gives "" for a value it takes, else the line shown under the field: nothing
// it refuses is stored, the old value stays.
DriftFieldRow {
    id: row
    required property var page
    required property string key
    // The key's declaration (part.json `settings`): the text unless the page sets it.
    readonly property var declared: Parts.declared(page.store, key)
    text: declared.label ?? ""
    property var check: null
    width: parent ? parent.width : 0
    value: String(page.v(key) ?? "")
    onEdited: v => {
        const t = v.trim();
        row.error = row.check ? row.check(t) : "";
        if (row.error === "")
            page.set(key, t);
    }
    resets: page.resets
    resetKeys: [key]
}
