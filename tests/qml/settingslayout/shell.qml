import QtQuick
import Quickshell
import Quickshell.Io
import "kit"
import "kit/qs"

// Headless layout check of drift · Settings on real-shaped content: the fixtures of
// tests/fixtures/real (three monitors with long descriptions, two of one model) and a
// settings.json where every part has a stored value that is not its default. Every page at the
// window's smallest width (720, App's minimumSize), 800, 1100 and 1500 (the size it opens at); `drift test` runs it once more
// with QT_SCALE_FACTOR=2. One generic check per page, no page of its own:
// - a settings row's label is at least ~100 px wide;
// - a row and its text stay inside their card, a text inside its own box (segment, pill, tile);
// - a text keeps 2 px from its small box's edge; the boxes of one group share one height,
//   and a segment or pill keeps its text on one line;
// - no row's title shows a monitor's serial number;
// - a text wider than its box elides or wraps, and no word is cut across two lines;
// - rows of one column don't lie on top of each other;
// - a segments row has at most four options, every control ends on its row's right edge, and a page's
//   related links are three at most.
// It failed on the commits from before these checks.
ShellRoot {
    // In a window (offscreen): a Grid or Row lays out again only when its window polishes it; with
    // no window, positions after a width change are stale (tiles where the wider layout put them).
    FloatingWindow {
        id: win
        implicitWidth: 1600
        implicitHeight: 1160
        color: Ui.surface

        // Its own width inside the window: the window keeps its size, the app is laid out at each.
        App {
            id: app
            width: 1100
            height: 860
        }
    }

    Item {
        id: t

        property int pass: 0
        property int fail: 0
        property var widths: [720, 800, 1100, 1500]
        property var ids: []
        property var queue: []
        property var problems: ({})
        property int pages: 0
        property int rows: 0
        property int edges: 0
        property int related: 0

        function check(name, ok, info) {
            if (ok) {
                pass++;
            } else {
                fail++;
                console.log("DRIFT-TEST FAIL " + name + (info !== undefined ? " (" + info + ")" : ""));
            }
        }
        function done() {
            console.log("DRIFT-TEST RESULT pass=" + pass + " fail=" + fail);
            Qt.exit(fail > 0 ? 1 : 0);
        }
        function find(item, pred, out) {
            out = out ?? [];
            for (const c of item.children ?? []) {
                if (pred(c))
                    out.push(c);
                find(c, pred, out);
            }
            return out;
        }
        function waitFor(cond, fn) {
            const tm = Qt.createQmlObject("import QtQuick; Timer { interval: 50; repeat: true; running: true }", t);
            let left = 400;
            tm.triggered.connect(() => {
                let ok = false;
                try {
                    ok = cond();
                } catch (e) {}
                if (ok || --left <= 0) {
                    tm.stop();
                    tm.destroy();
                    fn();
                }
            });
        }

        // Shown, and every ancestor up to `top` shown too.
        function shown(item, top) {
            for (let p = item; p && p !== top; p = p.parent)
                if (!p.visible || p.opacity === 0 || p.width <= 0 || p.height <= 0)
                    return false;
            return true;
        }
        // A clipping ancestor below `top`: what is outside it is cut, not spilled.
        function clipped(item, top) {
            for (let p = item.parent; p && p !== top; p = p.parent)
                if (p.clip)
                    return true;
            return false;
        }
        // A rounded or bordered rectangle: a segment (corner radii), a pill, a tile.
        function isBox(p) {
            return p.radius !== undefined && p.border !== undefined && (p.radius > 0 || p.topLeftRadius > 0 || p.topRightRadius > 0 || p.border.width > 0) && p.width > 0 && p.height > 0;
        }
        function boxOf(item, top) {
            for (let p = item.parent; p && p !== top; p = p.parent)
                if (isBox(p))
                    return p;
            return null;
        }
        // The fixture's monitors' serials (tests/fixtures/real, DRIFT_FIXTURE_MONITORS).
        readonly property var serials: {
            try {
                return [...JSON.parse(fixture.text()), ...JSON.parse(gone.text())].map(m => m.serial).filter(s => s && s.length > 3);
            } catch (e) {
                return [];
            }
        }
        FileView {
            id: fixture
            path: Quickshell.env("DRIFT_FIXTURE_MONITORS")
            blockLoading: true
            printErrors: false
        }
        FileView {
            id: gone
            path: Quickshell.env("DRIFT_FIXTURE_MONITORS").replace(/[^/]*$/, "monitors-gone.json")
            blockLoading: true
            printErrors: false
        }
        function cardOf(item) {
            let p = item.parent;
            while (p && p.collapsible === undefined)
                p = p.parent;
            return p;
        }
        function isText(c) {
            return c.text !== undefined && typeof c.text === "string" && c.font !== undefined && c.elide !== undefined && c.wrapMode !== undefined && c.lineCount !== undefined;
        }
        // How wide one word is in a font (cached per font and word).
        property var widthCache: ({})
        TextMetrics {
            id: metrics
        }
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

        function measure(where) {
            const page = app.page;
            if (!page)
                return;
            pages++;
            const settingsRows = find(page, c => c.isSettingsRow === true && shown(c, page));
            rows += settingsRows.length;
            for (const r of settingsRows) {
                const card = cardOf(r);
                const name = where + " " + (r.text || r.objectName || "row");
                if (!card)
                    note("row outside any card", name);
                // The label: at least ~100 px (30 px left beside a dropdown).
                if (r.text) {
                    const label = find(r, c => isText(c) && c.text === r.text && shown(c, r))[0];
                    if (label && label.width < 96)
                        note("label narrower than 100 px", name + ": " + Math.round(label.width));
                }
                // A row's title never shows a monitor's serial number (titles were full EDID
                // descriptions). The full description may stay as the muted line below.
                for (const serial of serials)
                    if (r.text && r.text.indexOf(serial) !== -1)
                        note("a monitor's serial in a title", name);
                if (card && !clipped(r, card)) {
                    const box = r.mapToItem(card, Qt.rect(0, 0, r.width, r.height));
                    const x = box.x;
                    if (x < -0.5 || x + box.width > card.width + 0.5)
                        note("row outside its card", name + ": " + Math.round(x) + "+" + Math.round(r.width) + " of " + Math.round(card.width));
                }
            }
            // Every text of the page, in a row or not (map tiles, headings, notes).
            for (const c of find(page, c => isText(c) && c.text !== "" && shown(c, page))) {
                const card = cardOf(c);
                const what = where + " \"" + c.text.slice(0, 40) + "\"";
                if (card && !clipped(c, card)) {
                    const box = c.mapToItem(card, Qt.rect(0, 0, c.width, c.height));
                    const x = box.x;
                    if (x < -0.5 || x + box.width > card.width + 0.5)
                        note("text outside its card", what + ": " + Math.round(x) + "+" + Math.round(c.width) + " of " + Math.round(card.width));
                }
                if (c.elide === Text.ElideNone && c.wrapMode === Text.NoWrap && c.implicitWidth > c.width + 1 && !clipped(c, page))
                    note("text wider than its box, no elide or wrap", what + ": " + Math.round(c.implicitWidth) + " in " + Math.round(c.width));
                // Its own box (a segment, a pill, a map tile: the nearest rounded or bordered
                // rectangle below the card): the text stays inside it.
                const box = boxOf(c, card ?? page);
                if (box && !clipped(c, box)) {
                    const r = c.mapToItem(box, Qt.rect(0, 0, Math.min(c.width, c.contentWidth || c.width), Math.min(c.height, c.contentHeight || c.height)));
                    const ax = c.horizontalAlignment === Text.AlignHCenter ? (c.width - Math.min(c.width, c.contentWidth || c.width)) / 2 : c.horizontalAlignment === Text.AlignRight ? c.width - Math.min(c.width, c.contentWidth || c.width) : 0;
                    const left = r.x + ax, right = left + r.width;
                    if (left < -0.5 || right > box.width + 0.5 || r.y < -0.5 || r.y + r.height > box.height + 0.5)
                        note("text outside its box", what + ": " + Math.round(left) + ".." + Math.round(right) + " x " + Math.round(r.y) + ".." + Math.round(r.y + r.height) + " in " + Math.round(box.width) + "x" + Math.round(box.height));
                }
                // ... and off its edge: a pill or segment keeps padding beside its text ("text
                // touches the segment border"). Only boxes that are about the text (not a whole card row).
                if (box && !clipped(c, card ?? page) && box.width < 400 && box.height < 90) {
                    const w = Math.min(c.width, c.contentWidth || c.width);
                    const ax = c.horizontalAlignment === Text.AlignHCenter ? (c.width - w) / 2 : c.horizontalAlignment === Text.AlignRight ? c.width - w : 0;
                    const left = c.mapToItem(box, ax, 0).x;
                    if (left < 2 || left + w > box.width - 2)
                        note("text on its box's edge", what + ": " + Math.round(left) + ".." + Math.round(left + w) + " in " + Math.round(box.width));
                }
                // A word cut across two lines ("Bot-/tom"): its own width is more than the box's.
                if (c.wrapMode !== Text.NoWrap && c.lineCount > 1 && c.textFormat !== Text.RichText && c.textFormat !== Text.StyledText) {
                    const longest = c.text.split(/\s+/).reduce((a, b) => b.length > a.length ? b : a, "");
                    if (longest.length > 1 && wordWidth(longest, c.font) > c.width + 1)
                        note("a word cut across lines", what + ": \"" + longest.slice(0, 30) + "\" " + Math.round(wordWidth(longest, c.font)) + " in " + Math.round(c.width));
                }
            }
            // The boxes of one group (segments, pills, tiles side by side): one height.
            const groups = new Map();
            for (const b of find(page, c => isBox(c) && shown(c, page) && c.parent && c.parent.spacing !== undefined && (c.parent.columns !== undefined || c.parent.layoutDirection !== undefined))) {
                if (!groups.has(b.parent))
                    groups.set(b.parent, []);
                groups.get(b.parent).push(b);
            }
            for (const [, list] of groups) {
                const hs = list.map(b => Math.round(b.height));
                if (list.length > 1 && Math.max(...hs) - Math.min(...hs) > 1)
                    note("boxes of one group with unequal heights", where + ": " + hs.join("/") + " (" + list.map(b => (find(b, isText)[0]?.text ?? "").slice(0, 16)).join(", ") + ")");
                // A segment or pill of a group keeps its text on one line ("Right / Ctrl",
                // "Same as …"). Tiles (taller, with a preview) may wrap their caption.
                if (list.length > 1)
                    for (const b of list.filter(b => b.height < 60))
                        for (const c of find(b, c => isText(c) && c.text !== "" && shown(c, b) && c.lineCount > 1))
                            note("a segment or pill on more than one line", where + " \"" + c.text.slice(0, 30) + "\": " + c.lineCount + " lines");
            }
            // Segments, hidden rows too: four at most, more are a dropdown.
            for (const g of find(page, c => c.selectionChanged !== undefined && c.naturalWidth !== undefined && Array.isArray(c.model) && c.model.length > 4))
                note("more than four segments", where + " " + g.model.join("/"));
            // Dropdowns, segments and a slider's value end on their row's right edge, or the button after them does.
            for (const r of settingsRows.filter(r => r.edited !== undefined && (r.options !== undefined || r.values !== undefined || r.nudge !== undefined))) {
                const ends = find(r, c => shown(c, r) && (c.objectName === "selectButton" || c.selectionChanged !== undefined && c.naturalWidth !== undefined || c.objectName === "sliderValue")).map(c => Math.max(...[c].concat(Array.from(c.parent.children).filter(b => b.iconName !== undefined && shown(b, r))).map(e => e.mapToItem(r, e.width, 0).x)));
                if (ends.length > 0)
                    edges++;
                if (ends.some(x => Math.abs(x - (r.width - r.paddingH)) > 1))
                    note("a control off its row's right edge", where + " " + r.text + ": " + ends.map(Math.round).join() + " of " + Math.round(r.width - r.paddingH));
            }
            const links = find(page, c => /^related-/.test(c.objectName) && shown(c, page));
            if (links.length > 3)
                note("more than three related links", where + ": " + links.map(l => l.objectName).join());
            if (links.length > 0)
                related++;
            // Rows of one column: none on top of the next.
            const byParent = new Map();
            for (const r of settingsRows) {
                if (!byParent.has(r.parent))
                    byParent.set(r.parent, []);
                byParent.get(r.parent).push(r);
            }
            for (const [, list] of byParent) {
                list.sort((a, b) => a.y - b.y);
                for (let i = 1; i < list.length; i++) {
                    const a = list[i - 1], b = list[i];
                    const across = a.x < b.x + b.width && b.x < a.x + a.width;
                    if (across && b.y < a.y + a.height - 0.5)
                        note("rows on top of each other", where + " " + (a.text || "row") + " / " + (b.text || "row") + ": " + Math.round(a.y + a.height - b.y) + " px");
                }
            }
        }

        Timer {
            running: true
            interval: 170000 * (Number(Quickshell.env("DRIFT_TEST_SLOWER")) || 1)
            onTriggered: {
                t.check("finished in time", false);
                t.done();
            }
        }

        Component.onCompleted: waitFor(() => app.entries.length > 1, () => {
            ids = app.entries.filter(e => !e.dropIn).map(e => e.id);
            check("the pages are there", ids.length > 20, ids.length);
            for (const w of widths)
                for (const id of ids)
                    queue.push([w, id]);
            next();
        })

        // One page at one width at a time; measured once its layout has settled for a frame.
        function next() {
            if (queue.length === 0) {
                const scale = Quickshell.env("QT_SCALE_FACTOR") || "1";
                check("every page laid out at " + widths.join(", ") + " px (scale " + scale + ")", pages === widths.length * ids.length && rows > 200, pages + " pages, " + rows + " rows");
                // This home has no ~/.config/drift/widgets: the working directory's folders are none.
                check("no widgets folder, no broken widgets", UserWidgets.list.length === 0 && UserWidgets.problems.length === 0, JSON.stringify(UserWidgets.problems));
                check("controls and related links were seen", edges > 200 && related > 20, edges + " controls, " + related + " pages with links");
                for (const kind of ["label narrower than 100 px", "row outside its card", "text outside its card", "text wider than its box, no elide or wrap", "text outside its box", "text on its box's edge", "boxes of one group with unequal heights", "a segment or pill on more than one line", "a monitor's serial in a title", "a word cut across lines", "rows on top of each other", "more than four segments", "a control off its row's right edge", "more than three related links"]) {
                    const list = problems[kind] ?? [];
                    check("real content: no " + kind + " (scale " + scale + ")", list.length === 0, list.length + ": " + list.slice(0, 15).join("; "));
                }
                sideList();
                return;
            }
            const [w, id] = queue.shift();
            app.width = w;
            app.current = id;
            settle.where = id + " @" + w;
            waitFor(() => Math.abs(app.width - w) < 1 && app.page !== null, () => settle.restart());
        }
        // The side list at the window's own size: every page of it in view while the open one
        // has no sections; a page low in the list brings its sections into view with it.
        function sideList() {
            app.width = 1500;
            app.height = 1100;
            const bar = app.sidebar.scrollBar;
            const view = bar.flickable;
            app.current = "driftDrives";
            waitFor(() => app.page?.store === "driftDrives" && app.sections.length === 0 && !bar.visible, () => {
                const pages = app.sidebarEntries.length;
                check("the side list fits a 1500 x 1100 window while the page has no sections", app.sections.length === 0 && view.contentHeight <= view.height && pages > 20, [Math.round(view.contentHeight), view.height, pages, app.sections.length]);
                app.height = 720;
                app.current = "driftWifi";
                waitFor(() => app.page?.store === "driftWifi" && bar.visible, () => {
                    app.current = "driftRegion";
                    waitFor(() => app.sections.length >= 3 && sectionsInView(view), () => {
                        check("a page low in the side list has its sections in view", app.sections.length >= 3 && sectionsInView(view), app.sections.map(s => s.title).join());
                        done();
                    });
                });
            });
        }
        function sectionsInView(view) {
            const rows = find(app.sidebar, c => /^navSection-[0-9]+$/.test(c.objectName));
            return rows.length === app.sections.length && rows.every(r => {
                const y = r.mapToItem(view, 0, 0).y;
                return y >= 0 && y + r.height <= view.height;
            });
        }
        Timer {
            id: settle
            property string where
            interval: 30
            onTriggered: {
                t.measure(where);
                t.next();
            }
        }
    }
}
