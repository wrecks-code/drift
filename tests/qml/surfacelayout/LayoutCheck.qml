import QtQuick
import "layout.js" as Layout

// The measuring half of a layout run: layout.js's checks on any item tree, the
// problems gathered by kind, and one check per kind at the end. A bar popout, a surface's panel or
// the OSD's card: `measure(root, what)` once each is laid out, `report(least)` before run.done().
Item {
    id: check

    required property var runner
    // Size and scale, named in every problem and check.
    property string where: ""
    property var problems: ({})
    property int measured: 0

    TextMetrics {
        id: metrics
    }
    property var widthCache: ({})
    function wordWidth(word, font) {
        const key = font.family + "|" + font.pixelSize + "|" + font.pointSize + "|" + font.weight + "|" + word;
        if (widthCache[key] === undefined) {
            metrics.font = font;
            metrics.text = word;
            widthCache[key] = metrics.advanceWidth;
        }
        return widthCache[key];
    }
    function note(kind, what) {
        const p = Object.assign({}, problems);
        p[kind] = (p[kind] ?? []).concat([what]);
        problems = p;
    }
    function measure(root, what) {
        measured++;
        Layout.measure(root, where + " " + what, wordWidth, note);
    }
    // Laid out and done moving: every shown item where it was, as large and as opaque as at the last
    // look (50 ms before, in run.waitFor), opacity to the percent (KeepAlive flickers below one on purpose).
    // Opening and resizing animate; a check mid-way measures nothing real.
    property string lastShape: ""
    function settled(root) {
        if (!root || root.width <= 0)
            return false;
        const shape = Layout.find(root, c => Layout.shown(c, root)).map(c => {
            const p = c.mapToItem(root, 0, 0);
            return [Math.round(p.x), Math.round(p.y), Math.round(c.width), Math.round(c.height), Math.round(c.opacity * 100)].join(",");
        }).join(";");
        const still = shape === lastShape;
        lastShape = shape;
        return still;
    }

    // `least`: how many views the run lays out, so one that never showed fails too.
    function report(least) {
        runner.check("every view laid out (" + where + ")", measured >= least, measured + " of " + least);
        for (const kind of Layout.KINDS) {
            const list = problems[kind] ?? [];
            runner.check("real content: no " + kind + " (" + where + ")", list.length === 0, list.length + ": " + list.slice(0, 12).join("; "));
        }
    }
}
