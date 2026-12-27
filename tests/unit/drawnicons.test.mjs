// Drawn icons: one shading, cut, slash, line weight and bar size in kit/bar/draw.js, and
// every drawn icon drawn again when its size changes (Settings → Bar → Size).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import vm from "node:vm";

const root = new URL("../../", import.meta.url).pathname;

function qmlFiles(dir) {
    const out = [];
    for (const name of readdirSync(join(root, dir))) {
        const rel = join(dir, name);
        if (statSync(join(root, rel)).isDirectory())
            out.push(...qmlFiles(rel));
        else if (name.endsWith(".qml") || name.endsWith(".js"))
            out.push(rel);
    }
    return out;
}
const files = [...qmlFiles("parts"), ...qmlFiles("kit")];
const read = f => readFileSync(join(root, f), "utf8");

const ctx = {
    Qt: { alpha: (c, a) => ({ c, a }) },
    P: { roles: { shadow: "#000000" }, states: { shade: 0.24 } }
};
vm.runInNewContext(read("kit/bar/draw.js").replace(/^\.pragma library\s*$/m, "").replace(/^\.import .*$/mg, "")
    + "\nthis.D = { stroke, shadeColor, iconSize, slash, cut };", ctx);
const D = ctx.D;

test("drawn shading has one level, in palette.js, used only through draw.js", () => {
    assert.deepEqual(D.shadeColor(), { c: "#000000", a: 0.24 });
    assert.deepEqual(D.shadeColor(2), { c: "#000000", a: 0.48 });
    const own = files.filter(f => f !== "kit/bar/draw.js" && /Qt\.alpha\(P\.roles\.shadow/.test(read(f)));
    assert.deepEqual(own, []);
});

test("one line weight: Material's regular, 2 px at 24, never under 1 px", () => {
    assert.equal(D.stroke(24), 2);
    assert.equal(D.stroke(36), 3);
    assert.equal(D.stroke(6), 1);
});

test("one bar size for drawn icons, a small one beside it; no part works it out itself", () => {
    assert.equal(D.iconSize({ iconSize: 26 }), 25);
    assert.equal(D.iconSize({ iconSize: 26 }, true), 22);
    assert.equal(D.iconSize({ iconSize: 40 }), 38);
    assert.equal(D.iconSize({}), 25);
    const own = files.filter(f => /look\.iconSize \* 0\./.test(read(f)));
    assert.deepEqual(own, []);
});

test("the slash: a gap cut out, then the line in the given colour, and the canvas left as it was", () => {
    const log = [];
    const c = {
        lineWidth: 0, strokeStyle: "", fillStyle: "", lineCap: "", globalCompositeOperation: "source-over",
        saved: [],
        save() { log.push("save"); this.saved.push([this.globalCompositeOperation, this.strokeStyle, this.lineWidth]); },
        restore() { log.push("restore"); [this.globalCompositeOperation, this.strokeStyle, this.lineWidth] = this.saved.pop(); },
        beginPath() {}, moveTo() {}, lineTo() {},
        stroke() { log.push(`stroke ${this.globalCompositeOperation} ${this.lineWidth.toFixed(2)} ${this.strokeStyle}`); }
    };
    D.slash(c, 20, "lit");
    assert.deepEqual(log.filter(l => l.startsWith("stroke")), ["stroke destination-out 4.40 #000", "stroke source-over 1.80 lit"]);
    assert.equal(log.filter(l => l === "save").length, log.filter(l => l === "restore").length);
});

test("every drawn icon is drawn again when its size changes", () => {
    const canvases = files.filter(f => f.endsWith(".qml") && /^(Canvas|DrawnIcon) \{$/m.test(read(f)));
    assert.ok(canvases.length >= 15, canvases.length);
    const stale = canvases.filter(f => {
        const s = read(f);
        return /^Canvas \{$/m.test(s) && !(/onWidthChanged: requestPaint\(\)/.test(s) && /onHeightChanged: requestPaint\(\)/.test(s));
    });
    assert.deepEqual(stale, []);
});
