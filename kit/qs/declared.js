.pragma library

// A key's declaration (part.json `settings`, Parts.declared) as the kit rows use it.

// [{ value, label }] of a declared option list; [] for none or "computed" (the page gives those).
function options(d) {
    if (!d || !Array.isArray(d.options))
        return [];
    return d.options.map(o => ({ value: o.value, label: o.label ?? String(o.value) }));
}

// The row's note for a stored value that is not one of `values` (the row shows the default's
// choice, the surfaces use the default; nothing rewrites the file). "" when it is one, or unset.
function unknownNote(values, v) {
    if (v === undefined || v === null || v === "" || values.length === 0 || values.some(x => x === v || String(x) === String(v)))
        return "";
    return "Stored: " + JSON.stringify(v) + ", not one of these; the default is used";
}

// The slider's note for a stored number past its range but inside the key's `limit` (set by hand).
function outsideNote(d, v) {
    if (!d || typeof v !== "number" || d.min === undefined || d.max === undefined || (v >= d.min && v <= d.max))
        return "";
    return "Set to " + v + (d.unit ? " " + d.unit : "") + " outside Settings; the slider shows " + (v > d.max ? d.max : d.min);
}
