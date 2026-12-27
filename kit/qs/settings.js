.pragma library

// How every Drift part reads its settings: the bar widget, its settings page (DriftPage)
// and the Quickshell surface (Config.qml). One rule set, so the three can't disagree:
//   unset, null or ""     -> the default
//   default is a boolean  -> true / "true" are true, anything else false (some are stored as text)
//   default is a number   -> Number(value), the default if that isn't a number
//   default is a list     -> an array as is; comma text (the form before) split: list()
//   anything else         -> the stored value as is
// Defaults come from the part's defaults.js, the only place they are written down.

function value(data, defaults, key) {
    const d = defaults[key];
    const x = data ? data[key] : undefined;
    if (x === undefined || x === null || x === "")
        return d;
    if (typeof d === "boolean")
        return x === true || x === "true";
    if (typeof d === "number") {
        const n = Number(x);
        return isNaN(n) ? d : n;
    }
    if (Array.isArray(d))
        return Array.isArray(x) || typeof x === "string" ? list(x) : d;
    return x;
}

// A list setting in either form: an array as is; text that is a JSON array (the drive
// picks) parsed; other text split at commas and trimmed, empty parts left out ("a, b" -> ["a",
// "b"], "," -> []); anything else []. bin/drift_lib/helpers.py as_list is the same for Python.
function list(x) {
    if (Array.isArray(x))
        return x;
    if (typeof x !== "string")
        return [];
    if (x.trim().charAt(0) === "[") {
        try {
            const v = JSON.parse(x);
            if (Array.isArray(v))
                return v;
        } catch (e) {}
    }
    return x.split(",").map(function (s) { return s.trim(); }).filter(function (s) { return s !== ""; });
}

// Every key of `defaults`, read from `data` (a part's store in settings.json).
function read(data, defaults) {
    const out = {};
    for (const k in defaults)
        out[k] = value(data, defaults, k);
    return out;
}

// A defaults.js file's text -> its defaults, for code that finds parts at run time (kit/qs/Parts)
// and can't import the file. The format lint enforces: `var defaults = {`, one `key: <JSON value>,`
// a line, `};`. null when the text isn't in it.
function parseDefaults(text) {
    const m = /^var defaults = \{\n([\s\S]*?)\n?\};/m.exec(String(text));
    if (!m)
        return null;
    const out = {};
    for (const line of m[1].split("\n")) {
        const s = line.trim();
        if (s === "" || s.startsWith("//"))
            continue;
        const kv = /^(\w+):\s*(.+?),?$/.exec(s);
        if (!kv)
            return null;
        try {
            out[kv[1]] = JSON.parse(kv[2]);
        } catch (e) {
            return null;
        }
    }
    return out;
}

// Two stored values equal as a page reads them: lists and objects by value, key by key, so
// ["a,b"] is not ["a", "b"]; a number or a boolean equals its text ("12" and 12).
function same(a, b) {
    if (Array.isArray(a) || Array.isArray(b))
        return Array.isArray(a) && Array.isArray(b) && a.length === b.length && a.every(function (x, i) { return same(x, b[i]); });
    if (a && b && typeof a === "object" && typeof b === "object") {
        var ka = Object.keys(a), kb = Object.keys(b);
        return ka.length === kb.length && ka.every(function (k) { return same(a[k], b[k]); });
    }
    if ((a && typeof a === "object") || (b && typeof b === "object"))
        return false;
    return String(a) === String(b);
}

// Whether a stored value differs from its default as the page reads it: unset, null and "" are
// the default (the Changed page).
function changed(stored, def) {
    return stored !== undefined && stored !== null && stored !== "" && !same(stored, def);
}
