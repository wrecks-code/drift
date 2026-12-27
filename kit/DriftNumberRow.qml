import QtQuick
import "qs/fields.js" as Fields

// A number typed as text: from `minimum` to `maximum`, at most `decimals` places; empty
// means unset unless `empty` is false. Stored as the page's default types it (text or number).
DriftText {
    // The declared range (part.json `settings`) unless the page sets one.
    property real minimum: declared.min ?? -1e9
    property real maximum: declared.max ?? 1e9
    property int decimals: 0
    property bool empty: true
    check: t => Fields.number(t, { min: minimum, max: maximum, decimals: decimals, empty: empty })
}
