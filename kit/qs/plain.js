.pragma library
// Lists and objects that Quickshell's own objects hold, as plain copies: an app's `command` and
// `keywords`, a window's `lastIpcObject`, a notification's `hints`.
//
// Read them only through here. Qt keeps such a value tied to its property once a second statement
// reads it (a variable, an argument), and Quickshell changes several properties of one object at once:
// when the engine collects the value meanwhile, Qt 6.12 calls freed memory and the surface dies
// (QTBUG-153365, docs/GOTCHAS.md). This one statement takes the value and copies it, so Qt never ties
// it; a binding that calls it still follows the property.

// `holder[key]` copied, null when there is none.
function copy(holder, key) {
    return JSON.parse(JSON.stringify(holder?.[key] ?? null));
}
