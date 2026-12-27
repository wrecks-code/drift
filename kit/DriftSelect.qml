import QtQuick
import "qs"
import "qs/declared.js" as Declared

// A dropdown row for one setting of the page: `page`, `key`, `text`, `description`,
// options: [{ label, value }]. For a short choice of 2 to 4 words use DriftSegments, for one
// where seeing the thing helps DriftTiles. Text and options come from the key's declaration
// (part.json `settings`) unless the page sets them; a stored value that is not one of them
// shows a note.
DriftSelectRow {
    required property var page
    required property string key
    readonly property var declared: Parts.declared(page.store, key)
    text: declared.label ?? ""
    options: Declared.options(declared)
    note: Declared.unknownNote(options.map(o => o.value), page.v(key))
    width: parent ? parent.width : 0
    value: page.v(key)
    fallbackValue: page.defaults[key]
    onEdited: v => page.set(key, v)
    resets: page.resets
    resetKeys: [key]
}
