import QtQuick
import "qs"
import "qs/declared.js" as Declared

// A slider for one setting of the page. Text, range, step
// and unit come from the key's declaration (part.json `settings`) unless the page sets them.
DriftSliderRow {
    id: row
    required property var page
    required property string key
    readonly property var declared: Parts.declared(page.store, key)
    text: declared.label ?? ""
    minimum: declared.min ?? 0
    maximum: declared.max ?? 100
    step: declared.step ?? 1
    unit: declared.unit ?? ""
    note: Declared.outsideNote(declared, page.v(key))
    width: parent ? parent.width : 0
    value: page.v(key)
    onEdited: v => page.set(key, v)
    onEditingStarted: page.beginEditing()
    onEditingFinished: page.endEditing()
    resets: page.resets
    resetKeys: [key]
}
