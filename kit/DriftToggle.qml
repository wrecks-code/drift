import QtQuick
import "qs"

// A switch row for one setting of the page: `page`, `key`, `text`, `description`. The text comes
// from the key's declaration (part.json `settings`) unless the page sets it.
DriftToggleRow {
    required property var page
    required property string key
    text: Parts.declared(page.store, key).label ?? ""
    width: parent ? parent.width : 0
    checked: page.v(key)
    onEdited: on => page.set(key, on)
    resets: page.resets
    resetKeys: [key]
}
