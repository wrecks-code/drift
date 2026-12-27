.pragma library

// drift · Keyboard Layout: the active layout as a short code, from Hyprland's device list (the
// keyboards list `layout` "de,us", `variant` ",intl" and `active_layout_index`). Pure functions
// (tests/unit/keyboardlayout.test.mjs).

// { codes: ["de", "us"], active: 1 } for the keyboard Hyprland treats as main (else the first
// one; all keyboards follow `switchxkblayout all`), or null when there is none or it can't be read.
// A layout used twice (us and us(intl)) keeps its variant in the code, else the code is the layout.
function read(devices) {
    const kbs = devices?.keyboards;
    if (!Array.isArray(kbs) || kbs.length === 0)
        return null;
    const kb = kbs.find(k => k.main) ?? kbs[0];
    const names = String(kb.layout ?? "").split(",").map(s => s.trim());
    const variants = String(kb.variant ?? "").split(",").map(s => s.trim());
    if (names.length === 0 || names[0] === "")
        return null;
    const codes = names.map((n, i) => names.filter(m => m === n).length > 1 && variants[i] ? `${n}(${variants[i]})` : n);
    const active = Number.isInteger(kb.active_layout_index) ? kb.active_layout_index : 0;
    return { codes, active: Math.min(Math.max(active, 0), codes.length - 1) };
}

// What the pill says: the active code, or "" while only one layout is set (the pill hides).
function label(state) {
    return state && state.codes.length > 1 ? state.codes[state.active] : "";
}
