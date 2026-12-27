import QtQuick
import "qs"
import "qs/declared.js" as Declared

// Segmented buttons for one setting of the page. options: [{ label, value }]. Text and options come
// from the key's declaration (part.json `settings`) unless the page sets them; a stored value
// that is not one of them shows a note (the default's segment is lit, the surfaces use the default).
DriftSegmentsRow {
    required property var page
    required property string key
    readonly property var declared: Parts.declared(page.store, key)
    text: declared.label ?? ""
    property var options: Declared.options(declared)
    note: Declared.unknownNote(values, page.v(key))
    width: parent ? parent.width : 0
    model: options.map(o => o.label)
    values: options.map(o => o.value)
    value: page.v(key)
    fallbackValue: page.defaults[key]
    onEdited: v => page.set(key, v)
    resets: page.resets
    resetKeys: [key]
}
