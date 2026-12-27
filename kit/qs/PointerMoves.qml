import QtQuick

// "The pointer really moved". A panel that opens under a resting pointer keeps its own pick
// (Tab's window, the menu's default, the first result) until the pointer moves: the hover a
// window gets when it appears under the pointer, or when its list reflows under it, picks
// nothing. A surface keeps one, calls reset() when it opens and moved(p) with each hover position
// in window coordinates (mapToItem(null, …), a HoverHandler's point.scenePosition): false for the
// first one, true once one is more than `slop` px from the one before.
QtObject {
    property real slop: 1
    property var last: null

    function reset() {
        last = null;
    }

    function moved(p) {
        const m = last !== null && (Math.abs(p.x - last.x) > slop || Math.abs(p.y - last.y) > slop);
        last = {
            x: p.x,
            y: p.y
        };
        return m;
    }
}
