.pragma library

// The bar's line: every text and icon in a pill is as tall as the pill and centres its glyphs
// in it, so they all stand on one baseline whatever rows and reveals a widget nests them in. The
// pill is found as the nearest ancestor that is a bar slot (it declares `slotId`, the Drift bar's
// Slot.qml); outside a slot (a popout, a settings preview) the item keeps its own height.
function slotOf(item) {
    for (let p = item ? item.parent : null; p; p = p.parent)
        if (p.slotId !== undefined)
            return p;
    return null;
}
