import QtQuick
import Quickshell
import Quickshell.Io
import "kit"
import "kit/qs"
import "nav.js" as Nav

// Headless test: drift · Settings without its window (App.qml, every file of surfaces/settings
// linked in next to this one). Every page loads with the kit's rows, the
// pages are writable, and a row writes ~/.config/drift/settings.json and nothing else. Drift's
// session.json (wallpaper, hidden tray icons) is written in place. `drift test` runs it with a
// temp HOME (DRIFT_PICS: a folder of two pictures, the wallpaper the second one).
ShellRoot {
    Item {
        id: t

        property int pass: 0
        property int fail: 0
        property var queue: []
        // The page ids once more at the window's smallest width, for the segments.
        property var narrowQueue: []
        property var segmentProblems: []
        // A switch has an accessible name, and a switch in a row is the row's `toggle` (one
        // click target) unless the row's click does something else.
        property var switchProblems: []
        property int switchCount: 0
        property var loaded: []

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

        function writeNow(path, text) {
            const v = Qt.createQmlObject('import Quickshell.Io; FileView { blockWrites: true; printErrors: false }', t);
            v.path = path;
            v.setText(text);
            v.destroy();
        }
        // Appearance: a list per font choice, each name in its own installed family, the
        // one in use marked.
        function appearance(page) {
            const have = Qt.fontFamilies();
            const pickers = t.find(page, c => c.selectedIndex !== undefined && c.shownOption !== undefined);
            t.check("Appearance: a picker for the font, the style, and numbers and codes", pickers.map(p => p.key).join() === "font,style,monoFont", pickers.map(p => p.key).join());
            for (const p of pickers.filter(p => p.key !== "style")) {
                const entries = t.find(p, c => c.objectName === "entry");
                t.check("Appearance: " + p.key + " draws each name in its own family", entries.length === p.options.length && entries.every(e => t.find(e, c => c.text === e.option.label && c.font.family === e.option.family).length === 1), entries.length + " of " + p.options.length);
                t.check("Appearance: " + p.key + " offers only installed families, or says so", p.options.every(o => have.includes(o.family) || o.detail === "Not installed"), JSON.stringify(p.options));
                const marked = entries.filter(e => t.find(e, c => c.name === "check" && c.visible).length === 1);
                t.check("Appearance: " + p.key + " marks the one in use", marked.length === (p.visible ? 1 : 0) && p.options[p.selectedIndex]?.value === page.v(p.key), marked.length + " " + p.selectedIndex);
                p.peek = p.options.length - 1;
                t.check("Appearance: " + p.key + " shows the name pointed at in the sample, and stores nothing", p.sampleItem.family === p.options[p.options.length - 1].family && p.options[p.selectedIndex].value === page.v(p.key), p.sampleItem.family);
                p.peek = -1;
            }
        }
        // The Motion stage: rests until asked, plays the style once, rests again. Speed keeps a
        // number that is no step; "Reduce motion" hides what does nothing then.
        function motionPlays(next) {
            app.current = "driftStyle";
            const page = app.page;
            const row = key => t.find(page, c => c.key === key && c.isSettingsRow === true)[0];
            const stage = row("style").sampleItem.stage;
            const seen = [];
            stage.appear.shownChanged.connect(() => seen.push(stage.style + (stage.appear.shown ? " in" : " out")));
            t.check("Motion: the stage rests by itself", stage.resting && stage.appear.p === 1);
            t.check("Speed: named steps, the default picked", row("speed").options.map(o => o.label).join() === "Slow,Normal,Fast,Very fast" && row("speed").value === 100, row("speed").options.map(o => o.label).join());
            page.set("speed", 130);
            t.check("Speed: a stored 130 is a step of its own and stays", row("speed").options.map(o => o.label).join() === "Slow,Normal,130%,Fast,Very fast" && row("speed").currentIndex !== 0 && row("speed").note === "" && page.v("speed") === 130, row("speed").options.map(o => o.label).join());
            page.set("speed", 100);
            page.set("reduceMotion", true);
            t.check("Reduce motion hides style, speed and cascade", !row("style").visible && !row("speed").visible && !row("cascade").visible && row("reduceMotion").visible);
            page.set("reduceMotion", false);
            row("style").peeked(row("style").options.find(o => o.value === "glide"));
            t.waitFor(() => seen.length === 2 && stage.resting, () => {
                t.check("Motion: pointing at a style plays it out and in once, then it rests; nothing is stored", seen.join() === "glide out,glide in" && stage.resting && page.v("style") === "pop", seen.join() + " " + page.v("style"));
                next();
            });
        }
        // A changed key step reaches osd-settings.lua at once, not at the next `drift apply`.
        function osdApplies(next) {
            app.current = "driftOsd";
            const page = app.page;
            const file = Quickshell.env("DRIFT_HOME") + "/.config/drift/osd-settings.lua";
            const step = page.v("volumeStep") === 10 ? 5 : 10;
            page.set("volumeStep", step);
            t.waitFor(() => t.readNow(file).includes("volume_step = " + step), () => {
                t.check("a changed volume step is in osd-settings.lua at once", t.readNow(file).includes("volume_step = " + step), t.readNow(file) + " / " + page.applier?.failure);
                next();
            });
        }
        // A failed `drift apply` shows one note at the top of the page, the same on every page
        // with an applier, Appearance (which had none) and Windows (which had its own).
        function applyFails(next) {
            const flag = Quickshell.env("HOME") + "/apply-fails";
            const pages = [["driftStyle", "cascade"], ["driftHypr", "gapsIn"]];
            const seen = [];
            const one = () => {
                if (pages.length === 0) {
                    t.writeNow(flag, "\n");
                    t.check("a failed drift apply shows one note at the top of Appearance and of Windows", seen.length === 2 && seen.every(s => s.ok), JSON.stringify(seen));
                    next();
                    return;
                }
                const [id, key] = pages.shift();
                app.current = id;
                const page = app.page;
                const was = page.v(key);
                page.set(key, typeof was === "boolean" ? !was : was + 1);
                const note = () => t.find(page, c => c.objectName === "applyFailed")[0];
                t.waitFor(() => page.applier.failure !== "" && note()?.visible, () => {
                    const n = note();
                    const first = !!n && page.column.children[0].visible && t.find(page.column.children[0], c => c === n).length === 1;
                    const others = t.find(page, c => c !== n && c.visible && c.text === page.applier.failure && c.kind !== undefined).length;
                    seen.push({ id, ok: !!n && n.visible && n.kind === "error" && n.text === "check failed: a test" && first && others === 0, text: n?.text, first, others });
                    page.set(key, was);
                    one();
                });
            };
            t.writeNow(flag, "check failed: a test\n");
            one();
        }
        // A page's helper that is missing shows one line at the top of the page, the same
        // sentence on all six pages that run one.
        function helperFails(next) {
            const pages = [["driftDefaultApps", "helper"], ["driftAutostart", "helper"], ["driftKeys", "query"], ["driftDisplays", "query"], ["driftStreaming", "profiles"], ["driftUpdates", "checker"]];
            const seen = [];
            const want = "drift-stub did not answer; is it installed?";
            const one = () => {
                if (pages.length === 0) {
                    t.check("a missing helper shows the same line at the top of its page, on all six pages", seen.length === 6 && seen.every(s => s.ok), JSON.stringify(seen.filter(s => !s.ok)));
                    next();
                    return;
                }
                const [id, key] = pages.shift();
                app.current = id;
                const page = app.page;
                const helper = page[key];
                const was = helper.command;
                const note = () => t.find(page, c => c.objectName === "applyFailed")[0];
                helper.refresh(["/nonexistent/drift-stub"]);
                t.waitFor(() => helper.failure === want && note()?.visible, () => {
                    const n = note();
                    const first = !!n && page.column.children[0].visible && t.find(page.column.children[0], c => c === n).length === 1;
                    seen.push({ id, ok: !!n && n.visible && n.kind === "error" && n.text === want && first, text: n?.text, first });
                    helper.command = was;
                    helper.failure = "";
                    one();
                });
            };
            one();
        }
        // Every row-like thing under an item, depth first.
        // The file as it is now: a new blocking FileView (reload() of an old one reads asynchronously).
        function readNow(path) {
            const v = Qt.createQmlObject('import Quickshell.Io; FileView { blockLoading: true; printErrors: false }', t);
            v.path = path;
            const s = v.text();
            v.destroy();
            return s;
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

        App {
            id: app
            width: 1500
            height: 860
        }

        // Tooltips at the window's edges: a button in the top left corner and one at the right end,
        // inside a clipping box.
        Item {
            id: tipWindow
            width: 400
            height: 300

            Item {
                width: 400
                height: 40
                clip: true

                DriftIconButton {
                    id: cornerButton
                    iconName: "close"
                    text: "Wider than its button"
                }
                DriftIconButton {
                    id: endButton
                    x: 400 - width
                    iconName: "close"
                    text: "Wider than its button"
                }
            }
        }
        function checkTips() {
            // A root of its own, as a window's content item is.
            tipWindow.parent = null;
            for (const [name, button] of [["top left", cornerButton], ["top right", endButton]]) {
                const tip = find(button, c => c.place !== undefined)[0];
                tip.shown = true;
                let root = tip.parent;
                check("tooltip " + name + ": drawn on the root, below the button, inside the edges", root !== button && !root.parent && tip.y >= button.height && tip.x >= 0 && tip.x + tip.width <= root.width, [tip.x, tip.y, tip.width, root.width]);
                tip.shown = false;
            }
        }

        // Ends the run if a step throws.
        Timer {
            running: true
            interval: 75000 * (Number(Quickshell.env("DRIFT_TEST_SLOWER")) || 1)
            onTriggered: {
                t.check("finished in time", false);
                t.done();
            }
        }

        // The parts arrive once parts/ is read (kit/qs/Parts); a page asked for before that
        // opens when it is there.
        Component.onCompleted: {
            checkTips();
            app.open("driftTime");
            check("a page asked for before the parts are read waits", app.pendingPage === "driftTime", app.current);
            partsRead.start();
        }
        Timer {
            id: partsRead
            interval: 50
            repeat: true
            property int tries: 0
            onTriggered: {
                if (app.entries.length > 1 || ++tries > 100) {
                    stop();
                    t.begin();
                }
            }
        }

        function begin() {
            check("... and opens once they are", app.current === "driftTime" && app.pendingPage === "", app.current);
            app.open("driftSound");
            // Drop-ins arrive once their folder is read: counted and opened later.
            const ids = app.entries.filter(e => !e.dropIn).map(e => e.id);
            // Every part's page, Changed and the one good drop-in (DRIFT_PAGES counts the parts with a page).
            check("every part's page, Changed and Welcome have an entry", ids.length === Number(Quickshell.env("DRIFT_PAGES")) + 2, ids.join(","));
            const top = app.sidebarEntries;
            check("the sidebar opens with the connections, updates and Changed last", top[0].id === "driftWifi" && Nav.first === "driftWifi" && top[top.length - 2].id === "driftUpdates" && top[top.length - 1].id === "changed", top.map(e => e.id).join());
            // The first 26 pages + Calendar, Region & Location, Games, the pages since,
            // Keys and Game Streaming.
            check("the sidebar is short: widget pages sit under the Bar, small parts on a neighbour's page", top.length <= 26 && !top.some(e => e.id === "driftTime" || e.id === "widgets") && app.entries.find(e => e.id === "driftTime").parent === "driftBar", top.length);
            check("a page without the settings app has no entry", ids.indexOf("driftStyle") === ids.lastIndexOf("driftStyle"));
            // STANDARDS → Behaviour's key table: Ctrl+Tab and Page Up/Down change the page,
            // a plain Tab is the focus's.
            const at = top.findIndex(e => e.id === app.navId);
            check("keys: a sidebar page to start from", at > 0 && at < top.length - 1, app.navId);
            check("keys: Ctrl+Tab the next page", app.stepPageKey(Qt.Key_Tab, Qt.ControlModifier) && app.navId === top[at + 1].id, app.navId);
            check("keys: Ctrl+Shift+Tab back", app.stepPageKey(Qt.Key_Backtab, Qt.ControlModifier | Qt.ShiftModifier) && app.navId === top[at].id, app.navId);
            check("keys: Page Down the next page", app.stepPageKey(Qt.Key_PageDown, 0) && app.navId === top[at + 1].id, app.navId);
            check("keys: Page Up back", app.stepPageKey(Qt.Key_PageUp, 0) && app.navId === top[at].id, app.navId);
            check("keys: Tab alone is the focus's", !app.stepPageKey(Qt.Key_Tab, 0) && app.navId === top[at].id, app.navId);
            app.open("driftSound");
            queue = ids.slice();
            narrowQueue = ids.slice();
            step.restart();
        }

        // Every segment of every group on the page: its label one line and whole, with
        // padding on both sides, inside its group and the group inside its row; the segments of a
        // group one height. Only a segment alone on its line may cut its label.
        property int segmentGroups: 0
        // A dropdown row keeps its label at least ~150 px wide; "Show on" rows sit in the
        // card's colour and don't repeat the card's title.
        property int selectRows: 0
        property int monitorRows: 0
        property var rowProblems: []
        function rowsFit(page) {
            const out = [];
            for (const r of t.find(app.page, c => c.currentLabel !== undefined && c.options !== undefined && c.compact !== undefined && c.visible && c.text !== "")) {
                selectRows++;
                const label = t.find(r, x => x.text === r.text && x.wrapMode !== undefined && x.font !== undefined)[0];
                if (!label || label.width < 150)
                    out.push(page + " " + r.text + ": label " + Math.round(label?.width ?? -1) + (r.compact ? " (stacked)" : ""));
            }
            for (const m of t.find(app.page, c => c.transparentSlot === true && c.conn !== undefined && c.visible)) {
                monitorRows++;
                const card = (() => { let p = m.parent; while (p && p.collapsible === undefined) p = p.parent; return p; })();
                const rows = t.find(m, c => c.isSettingsRow === true && c.rowColor !== undefined && c.visible);
                if (rows.some(r => !Qt.colorEqual(r.rowColor, card?.rowColor ?? Ui.surfaceContainerHigh)) || rows[0]?.text === card?.title)
                    out.push(page + " Show on: " + rows.map(r => r.text + " " + r.rowColor).join(", ") + " in " + card?.title + " " + card?.rowColor);
            }
            return out;
        }
        function switchesNamed(page) {
            const out = [];
            for (const sw of t.find(app.page, c => c.toggled !== undefined && c.checked !== undefined && c.knobX !== undefined)) {
                switchCount++;
                let row = sw.parent;
                while (row && row.isSettingsRow !== true)
                    row = row.parent;
                // A toggle row (DriftToggleRow, or a row with `toggle`) names its switch by its own text.
                const oneTarget = !!row && (row.toggle === sw || row.edited !== undefined);
                if (sw.text === "" && !(oneTarget && row.text !== ""))
                    out.push(page + ": a switch with no name" + (row ? " in '" + row.text + "'" : ""));
                if (row && !oneTarget && !row.clickable)
                    out.push(page + ": a switch in the row '" + row.text + "' that only its knob can click");
            }
            return out;
        }
        function segmentsFit(page) {
            const out = [];
            for (const g of t.find(app.page, c => c.selectionChanged !== undefined && c.naturalWidth !== undefined && c.currentIndex !== undefined && c.visible)) {
                segmentGroups++;
                let row = g.parent;
                while (row && row.isSettingsRow !== true)
                    row = row.parent;
                if (row) {
                    const at = g.mapToItem(row, 0, 0).x;
                    if (at < -0.5 || at + g.width > row.width + 0.5)
                        out.push(page + " " + row.text + ": group " + Math.round(at) + "+" + Math.round(g.width) + " of " + Math.round(row.width));
                }
                const segs = t.find(g, c => c.on !== undefined && c.index !== undefined && c.radius !== undefined);
                for (const seg of segs) {
                    const label = t.find(seg, c => c.text !== undefined && c.font !== undefined && c.lineCount !== undefined && c.name === undefined)[0];
                    const at = label.mapToItem(seg, 0, 0).x;
                    const alone = seg.cell ? seg.cell.first && seg.cell.last : false;
                    const whole = label.lineCount === 1 && (label.implicitWidth <= label.width + 0.5 || alone);
                    if (!whole || at < Ui.spaceXS - 0.5 || at + label.width > seg.width - Ui.spaceXS + 0.5 || seg.height !== segs[0].height || seg.mapToItem(g, 0, 0).x + seg.width > g.width + 0.5)
                        out.push(page + " " + label.text + ": " + Math.round(label.implicitWidth) + "/" + Math.round(label.width) + " at " + Math.round(at) + " in " + Math.round(seg.width) + ", " + label.lineCount + " lines");
                }
            }
            return out;
        }
        // WCAG contrast of two colours.
        function contrast(a, b) {
            const lum = c => [c.r, c.g, c.b].map(v => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)).reduce((s, v, i) => s + v * [0.2126, 0.7152, 0.0722][i], 0);
            const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p);
            return (x + 0.05) / (y + 0.05);
        }

        Timer {
            id: step
            interval: 60
            onTriggered: {
                if (t.queue.length > 0) {
                    const id = t.queue.shift();
                    app.current = id;
                    const own = id === "changed" || id === "welcome";
                    t.check("page " + id + " loads", app.page !== null && (own || app.page.store === id) && app.pageError === "", app.pageError);
                    if (id === "driftStyle") {
                        t.appearance(app.page);
                    }
                    if (id === "driftNextMeeting") {
                        // A time picks from presets, one day says "1 day".
                        const days = t.find(app.page, c => c.key === "agendaDays" && c.options !== undefined)[0];
                        t.check("Next Meeting: the agenda offers 1 day to 14 days as presets", !!days && days.options.map(o => o.label).join() === "1 day,3 days,7 days,14 days", days ? JSON.stringify(days.options) : "no row");
                    }
                    if (id === "driftRegion") {
                        const sel = t.find(app.page, c => c.objectName === "holidayCountry")[0];
                        t.check("Region: public holidays is a dropdown row with every country and Off", !!sel && sel.options.length > 10 && sel.options.some(o => o.value === "off") && sel.options.some(o => o.value === "BE" && o.label === "Belgium"), sel?.options.length);
                    }
                    t.check("page " + id + " has rows", app.page && (own ? app.page.children : app.page.column.children).length > 0);
                    t.segmentProblems = t.segmentProblems.concat(t.segmentsFit(id));
                    t.switchProblems = t.switchProblems.concat(t.switchesNamed(id));
                    t.rowProblems = t.rowProblems.concat(t.rowsFit(id));
                    restart();
                    return;
                }
                if (t.narrowQueue.length > 0) {
                    // The window's smallest width (App.qml minimumSize): each page's segments again.
                    app.width = 720;
                    const id = t.narrowQueue.shift();
                    app.current = id;
                    t.segmentProblems = t.segmentProblems.concat(t.segmentsFit(id + " (720)"));
                    t.rowProblems = t.rowProblems.concat(t.rowsFit(id + " (720)"));
                    restart();
                    return;
                }
                app.width = 1500;
                t.check("dropdown rows keep their label readable at 720 px, Show on sits in its card's colour once", t.selectRows >= 8 && t.monitorRows >= 5 && t.rowProblems.length === 0, t.selectRows + " selects, " + t.monitorRows + " Show on; " + t.rowProblems.slice(0, 10).join("; "));
                t.check("every segment keeps its label on one line, with its padding, in its row, at 1500 and 720 px", t.segmentGroups > 50 && t.segmentProblems.length === 0, t.segmentGroups + " groups; " + t.segmentProblems.slice(0, 12).join("; "));
                t.check("every switch has a name and a row's switch takes the click of the whole row", t.switchCount > 10 && t.switchProblems.length === 0, t.switchCount + " switches; " + t.switchProblems.slice(0, 12).join("; "));
                t.check("the chosen segment is the accent colour, its text at least 4.5:1", t.contrast(Ui.primary, Ui.onPrimary) >= 4.5 && t.contrast(Ui.surfaceContainer, Ui.surfaceText) >= 4.5, t.contrast(Ui.primary, Ui.onPrimary).toFixed(2));
                t.osdApplies(() => t.motionPlays(() => t.helperFails(() => t.applyFails(() => t.checkCursors(t.scrolling)))));
            }
        }

        // Keyboard & Mouse shows each cursor theme's arrow and hand: ZzDriftCursor has a readable
        // file, ZzNoPicture a junk one (its row shows the name only).
        function checkCursors(next) {
            app.current = "driftInput";
            const ready = () => String(t.find(app.page, c => c.objectName === "cursorArrow" && c.status === Image.Ready).map(c => c.source).join());
            t.waitFor(() => ready().includes("ZzDriftCursor"), () => {
                const rows = t.find(app.page, c => ["ZzDriftCursor", "ZzNoPicture"].includes(c.modelData?.value));
                check("cursors: both test themes have a tile", rows.length === 2, rows.map(r => r.modelData.value).join());
                const withPicture = r => t.find(r, c => c.objectName === "cursorArrow" && c.status === Image.Ready && c.visible).length === 1 && t.find(r, c => c.objectName === "cursorHand" && c.status === Image.Ready).length === 0;
                const good = rows.find(r => r.modelData.value === "ZzDriftCursor"), junk = rows.find(r => r.modelData.value === "ZzNoPicture");
                check("cursors: a theme with a readable arrow shows it (no hand there: none in the theme)", !!good && withPicture(good));
                check("cursors: one without a readable image shows the name only", !!junk && t.find(junk, c => c.objectName === "cursorArrow" && c.visible).length === 0);
                // One layout (the temp home's ["de"]): no drag handle, so its text lines up with Add a layout's.
                const left = r => {
                    const l = t.find(r, c => c.text === r.text && c !== r && c.mapToItem !== undefined)[0];
                    return l ? Math.round(l.mapToItem(app.page, 0, 0).x) : -1;
                };
                const layout = t.find(app.page, c => c.isSettingsRow === true && c.reorderList !== undefined)[0];
                const add = t.find(app.page, c => c.isSettingsRow === true && c.text === "Add a layout")[0];
                check("keyboard: a single layout's text lines up with Add a layout", !!layout && !!add && left(layout) >= 0 && left(layout) === left(add), [left(layout), left(add)]);
                next();
            });
        }

        // The kit's dropdown row, on Region's Public holidays: shows the choice, opens under the
        // row, picks (writes the store) and closes.
        function checkSelect(next) {
            app.current = "driftRegion";
            t.waitFor(() => t.find(app.page, c => c.objectName === "holidayCountry").length > 0, () => {
                const row = t.find(app.page, c => c.objectName === "holidayCountry")[0];
                const region = t.find(app.page, c => c.objectName === "holidayRegion")[0];
                const labelOf = v => row.options.find(o => o.value === v)?.label;
                const de = row.options.findIndex(o => o.value === "DE");
                check("dropdown: the current choice (the default's) shows, the list is closed", !!row && row.currentLabel === labelOf(app.page.defaults.holidays) && !row.open, row?.currentLabel);
                // A place by its name: the answer's first one on Enter, name and coordinates kept.
                const store = () => JSON.parse(t.readNow(DriftSettings.driftPath)).driftRegion ?? {};
                const place = t.find(app.page, c => c.objectName === "placeField")[0];
                place.text = "Exampl";
                app.page.placeRows.search.answered(app.page.placeRows.search.asked, JSON.stringify({ results: [{ name: "Exampleton", admin1: "Kent", country: "Nowhere", latitude: 51.5, longitude: 0.25, elevation: 12 }] }));
                check("region: a place typed by name is listed", t.row("Exampleton")?.description === "Kent, Nowhere", t.row("Exampleton")?.description);
                place.accepted();
                check("region: picking it stores its coordinates and shows its name", store().latitude === "51.5" && store().longitude === "0.25" && t.find(app.page, c => c.objectName === "place")[0]?.text === "Exampleton, Kent, Nowhere", JSON.stringify(store()));
                app.page.set("latitude", "50");
                check("region: other coordinates typed since: the name goes", app.page.placeRows.placeName === "", app.page.placeRows.placeName);
                app.page.setMany({ latitude: "", longitude: "", elevation: "", place: "" });
                row.clicked(false);
                // The list: six entries in view, the rest scrolls (the row itself grows with the page's layout pass).
                const list = t.find(row, c => c.contentHeight !== undefined && c.boundsBehavior !== undefined)[0];
                check("dropdown: a click opens the list, six entries in view, a scrollbar for the rest", row.open && !!list && list.height === 6 * row.entryHeight && list.contentHeight === row.options.length * row.entryHeight, [list?.height, list?.contentHeight]);
                row.pick(de);
                t.waitFor(() => row.currentLabel === "Germany", () => {
                    check("dropdown: picking an entry saves it and shows it", row.currentLabel === "Germany" && app.page.v("holidays") === "DE", row.currentLabel);
                    check("holidays: a country with parts offers them in a second row", region.visible && region.options.length === 17 && region.currentLabel === "Nationwide only", region.options.length);
                    region.pick(region.options.findIndex(o => o.value === "DE-BY"));
                    row.pick(de);
                    check("holidays: the part is saved, the country row keeps its choice", app.page.v("holidays") === "DE-BY" && region.currentLabel === "Bavaria" && row.currentLabel === "Germany", app.page.v("holidays"));
                    row.pick(row.options.findIndex(o => o.value === "FR"));
                    check("holidays: a country without parts has no second row", app.page.v("holidays") === "FR" && !region.visible, app.page.v("holidays"));
                    row.clicked(false);
                    check("dropdown: a second click closes it", !row.open);
                    row.pick(row.options.findIndex(o => o.value === app.page.defaults.holidays));
                    next();
                });
            });
        }

        // A row bound to a page and a key takes its text, range, unit and options from the
        // key's declaration (part.json `settings`, Parts.declared) unless the page sets them; a stored
        // value the row can't show gets a note. A declaration injected for a store no part has.
        function declaredRows(next) {
            const fake = { id: "fixture", store: "driftDeclFixture", kind: "page", settings: {
                gaps: { label: "Gaps between windows", min: 0, max: 40, unit: "px", limit: [0, 100] },
                blur: { label: "Blur", options: [{ value: 0, label: "Off" }, { value: 2, label: "Light" }, { value: 4, label: "Strong" }] },
                hide: { label: "Hide the bar", options: [{ value: "never", label: "Never" }, { value: "auto", label: "Automatically" }] },
                on: { label: "Switched on" }
            } };
            Parts.list = Parts.list.concat([fake]);
            const page = declPage.createObject(t, { stored: { gaps: 60, blur: 3, hide: "auto" } });
            const slider = declSlider.createObject(t, { page: page, key: "gaps" });
            const seg = declSegments.createObject(t, { page: page, key: "blur" });
            const sel = declSelect.createObject(t, { page: page, key: "hide" });
            const tog = declToggle.createObject(t, { page: page, key: "on" });
            const own = declSegments.createObject(t, { page: page, key: "blur", text: "Own text", options: [{ value: 3, label: "Three" }] });
            check("declared: a slider's text, range and unit from part.json", slider.text === "Gaps between windows" && slider.minimum === 0 && slider.maximum === 40 && slider.unit === "px", [slider.text, slider.minimum, slider.maximum, slider.unit]);
            check("declared: a hand-set 60 past the slider gets a note", slider.note.includes("60 px") && slider.note.includes("shows 40"), slider.note);
            check("declared: segments take their labels and values", seg.text === "Blur" && JSON.stringify(seg.values) === "[0,2,4]" && seg.model.join() === "Off,Light,Strong", [seg.text, seg.values, seg.model]);
            check("declared: a stored option that is not one gets a note, the default's segment lit", seg.note === "Stored: 3, not one of these; the default is used", seg.note);
            check("declared: a dropdown takes its options, no note for a known value", sel.text === "Hide the bar" && sel.options.length === 2 && sel.currentLabel === "Automatically" && sel.note === "", [sel.text, sel.currentLabel, sel.note]);
            check("declared: a switch takes its label", tog.text === "Switched on", tog.text);
            check("declared: what the page sets wins", own.text === "Own text" && own.note === "", [own.text, own.note]);
            check("declared: a surface clamps to the limit, keeps a known option, else the default",
                  Parts.clamp("driftDeclFixture", "gaps", 120, 5) === 100 && Parts.clamp("driftDeclFixture", "gaps", "x", 5) === 5 && Parts.clamp("driftDeclFixture", "gaps", 60, 5) === 60
                  && Parts.option("driftDeclFixture", "hide", "auto", "never") === "auto" && Parts.option("driftDeclFixture", "hide", "sometimes", "never") === "never",
                  [Parts.clamp("driftDeclFixture", "gaps", 120, 5), Parts.option("driftDeclFixture", "hide", "sometimes", "never")]);
            [slider, seg, sel, tog, own, page].forEach(o => o.destroy());
            Parts.list = Parts.list.filter(p => p.store !== "driftDeclFixture");
            next();
        }
        Component {
            id: declPage
            QtObject {
                property string store: "driftDeclFixture"
                property var stored: ({})
                property var defaults: ({ gaps: 5, blur: 2, hide: "never", on: false })
                property var resets: null
                function v(k) {
                    return stored[k] ?? defaults[k];
                }
                function set(k, v) {}
                function beginEditing() {}
                function endEditing() {}
            }
        }
        Component {
            id: declSlider
            DriftSlider {}
        }
        Component {
            id: declSegments
            DriftSegments {}
        }
        Component {
            id: declSelect
            DriftSelect {}
        }
        Component {
            id: declToggle
            DriftToggle {}
        }

        // Calendar's feeds: one typed on the page lands in ~/.config/drift/calendar-url (0600,
        // through drift-calendar's stdin), never in settings.json; the page shows the host only.
        function calendarFeeds(next) {
            const secret = "https://calendar.example/owa/calendar/s3cret-path/calendar.ics";
            const urlFile = Quickshell.env("DRIFT_HOME") + "/.config/drift/calendar-url";
            t.find(app.page, c => c.objectName === "addCalendar")[0].clicked(false);
            const name = t.find(app.page, c => c.objectName === "feedName")[0];
            const address = t.find(app.page, c => c.objectName === "feedAddress")[0];
            check("calendar: the address field is masked", !!address && address.kind === "secret", address?.kind);
            name.text = "Work";
            address.text = secret;
            t.find(app.page, c => c.objectName === "addFeed")[0].clicked();
            t.waitFor(() => t.readNow(urlFile).includes("s3cret-path") && t.find(app.page, c => c.objectName === "feed-0").length === 1 && !app.page.adding, () => {
                const row = t.find(app.page, c => c.objectName === "feed-0")[0];
                check("calendar: a typed feed is in calendar-url with its name", t.readNow(urlFile) === secret + " Work\n", t.readNow(urlFile));
                check("calendar: settings.json never holds the address", !t.readNow(DriftSettings.driftPath).includes("s3cret"));
                check("calendar: the page shows the name and the host only", row.text === "Work" && row.description === "calendar.example/ ••••••" && address.text === "", [row.text, row.description]);
                next();
            });
        }

        // Launcher's web search keys: a wrong address is refused and the field says so, a right one is
        // stored and listed, its row's button removes it.
        function webKeys(next) {
            app.current = "driftLauncher";
            const named = name => t.find(app.page, c => c.objectName === name)[0];
            const stored = () => JSON.parse(t.readNow(DriftSettings.driftPath)).driftLauncher?.webKeys ?? [];
            t.waitFor(() => app.page?.store === "driftLauncher" && !!named("addWebKey"), () => {
                named("addWebKey").clicked(false);
                named("webKeyKey").text = "OSM";
                for (const [url, says] of [["https://osm.example/?q=", "Needs %s"], ["ftp://osm.example/%s", "Needs to start with https:// or http://"]]) {
                    named("webKeyUrl").text = url;
                    named("webKeyUrl").accepted();
                    check("web search keys: refused, and the field says why: " + url, named("webKeyUrl").error && named("webKeyUrl").description === says && !named("saveWebKey").enabled && stored().length === 0, named("webKeyUrl").description);
                }
                named("webKeyUrl").text = "https://osm.example/?q=%s";
                named("saveWebKey").clicked();
                t.waitFor(() => stored().length === 1 && !!named("webKey-0"), () => {
                    check("web search keys: a right one is stored and listed, the fields shut", JSON.stringify(stored()) === JSON.stringify([{ key: "osm", name: "osm.example", url: "https://osm.example/?q=%s" }]) && named("webKey-0").description === "https://osm.example/?q=%s" && !app.page.adding && named("webKeyUrl").text === "", JSON.stringify(stored()));
                    t.find(named("webKey-0"), c => c.confirmed !== undefined)[0].confirmed();
                    t.waitFor(() => stored().length === 0, () => {
                        check("web search keys: its button removes it", stored().length === 0, JSON.stringify(stored()));
                        next();
                    });
                });
            });
        }

        // The kit's list row, on Calendar's Skip these titles: an entry with a comma is one
        // entry, stored as an array; its chip removes it.
        function checkList(next) {
            app.current = "driftCalendar";
            t.waitFor(() => t.find(app.page, c => c.key === "hideTitles" && c.entries !== undefined).length > 0, () => {
                const row = t.find(app.page, c => c.key === "hideTitles" && c.entries !== undefined)[0];
                check("list: no entries by default", row.entries.length === 0, JSON.stringify(row.entries));
                row.add("Lunch, team");
                row.add("Out of office");
                row.add("Lunch, team");
                const stored = () => JSON.parse(t.readNow(DriftSettings.driftPath)).driftCalendar?.hideTitles;
                check("list: an entry with a comma stays one, a second one is no double; stored as an array", JSON.stringify(stored()) === JSON.stringify(["Lunch, team", "Out of office"]) && row.entries.length === 2, JSON.stringify(stored()));
                const chips = t.find(row, c => c.iconName === "close");
                check("list: a chip per entry with a remove button", chips.length === 2, chips.length);
                chips[0].clicked();
                check("list: its button removes the entry", JSON.stringify(stored()) === JSON.stringify(["Out of office"]), JSON.stringify(stored()));
                row.resetRequested();
                t.waitFor(() => row.entries.length === 0, () => {
                    check("list: Reset to default empties it", row.entries.length === 0 && !row.modified);
                    t.calendarFeeds(next);
                });
            });
        }

        // The scrollbars: there while the page or the sidebar does not fit, beside the content.
        function scrolling() {
            checkSelect(() => checkList(() => webKeys(() => declaredRows(scrolling2))));
        }
        function scrolling2() {
            app.current = "driftNotifications";
            // Short enough that the sidebar overflows too (headless, without a window, its nested
            // columns lay out only part of the list).
            app.height = 140;
            t.waitFor(() => app.pageBar.visible && app.sidebar.scrollBar.visible, () => {
                const bar = app.pageBar;
                const list = app.sidebar.scrollBar;
                const f = bar.flickable;
                t.check("a page taller than the window has a scrollbar", bar.visible && f.contentHeight > f.height, [f.contentHeight, f.height]);
                const pageRight = app.page.mapToItem(app, app.page.width, 0).x;
                t.check("... right of the page, not over it", bar.mapToItem(app, 0, 0).x >= pageRight, [bar.mapToItem(app, 0, 0).x, pageRight]);
                bar.scrollTo(1e6);
                t.check("... and moves the page to its end", Math.abs(f.contentY - f.originY - bar.range) < 1 && f.atYEnd, [f.contentY, bar.range]);
                bar.scrollTo(0);
                t.check("the sidebar has one too, in its own strip", list.visible && list.flickable.width + list.width <= app.sidebar.width, [list.visible, list.flickable.width, app.sidebar.width]);
                app.height = 4000;
                t.waitFor(() => !app.pageBar.visible, () => {
                    t.check("both go when everything fits", !app.pageBar.visible && !app.sidebar.scrollBar.visible);
                    app.height = 860;
                    migrate.restart();
                });
            });
        }

        // The store file changes under the running app.
        Timer {
            id: migrate
            interval: 50
            onTriggered: {
                writer.setText('{"$version":1,"driftTime":{"showSeconds":true}}');
                t.afterMigrate();
            }
        }

        function afterMigrate() {
            t.waitFor(() => DriftSettings.stores.driftTime?.showSeconds === true && app.page.parent.enabled, () => {
                t.check("the pages are writable", app.page.parent.enabled);
                app.current = "driftTime";
                const rows = t.find(app.page, c => c.key === "showSeconds");
                t.check("Time page has its Seconds toggle", rows.length === 1, rows.length);
                const row = rows[0];
                t.check("the toggle shows the stored value, on (the default is off)", row.checked === true);
                t.check("a value off its default offers a reset", row.modified === true);
                row.clicked(false);
                t.check("clicking the row turns it off", row.checked === false && row.modified === false);
                const j = JSON.parse(t.readNow(DriftSettings.driftPath));
                t.check("the click lands in ~/.config/drift/settings.json", j.driftTime.showSeconds === false && j["$version"] === 1, t.readNow(DriftSettings.driftPath));
                const unsaved = t.find(app, c => c.isSettingsRow === true && c.kind === "error" && c.text.startsWith("Changes are not saved"))[0];
                t.check("no \"not saved\" row while settings.json is good", !!unsaved && !unsaved.visible);
                DriftSettings.problem = "settings.json has an error";
                t.check("a settings.json problem shows above the page", unsaved.visible && unsaved.text.includes("settings.json has an error"), unsaved?.text);
                DriftSettings.problem = "";
                row.clicked(false);
                row.resetRequested();
                t.check("reset stores the default", JSON.parse(t.readNow(DriftSettings.driftPath)).driftTime.showSeconds === false && row.checked === false, t.readNow(DriftSettings.driftPath));
                // Work Time's "Target per day" picks from presets like every time, a half hour
                // among them: 7.5 is stored and shown as it is, not rounded.
                app.current = "driftWorkTime";
                const target = t.find(app.page, c => c.key === "targetHours")[0];
                t.check("Work Time's target is presets, at the default 8 h", !!target && target.options !== undefined && target.value === 8 && target.options.map(o => o.value).join() === "6,7,7.5,8,9,10", target ? [target.value, JSON.stringify(target.options)] : "no row");
                target.edited(7.5);
                const half = JSON.parse(t.readNow(DriftSettings.driftPath)).driftWorkTime?.targetHours;
                t.check("7.5 h is stored as 7.5 and is the picked choice", half === 7.5 && target.value === 7.5 && target.currentLabel === "7.5 h", [half, target.value, target.currentLabel]);
                DriftNav.open("driftStyle");
                t.check("a link on a page opens the other page", app.current === "driftStyle");
                app.open("driftNothing");
                t.check("an unknown page id changes nothing", app.current === "driftStyle");

                // Drift's session.json: shown and written in place.
                app.current = "driftBar";
                const gone = t.find(app.page, c => c.modelData?.id === "gone-app")[0];
                t.check("Bar page lists a hidden tray icon that isn't running", !!gone && gone.description === "Not running now");
                const goneToggle = gone ? t.find(gone, c => c.checked !== undefined && c.toggled !== undefined)[0] : null;
                t.check("its switch is off and unlocked", !!goneToggle && goneToggle.checked === false && goneToggle.enabled === true);
                t.check("session.json is writable", DriftSession.writable);
                // A link takes name, icon and line from the page it opens.
                const toStyle = t.find(app.page, c => c.to === "driftStyle" && c.showChevron !== undefined)[0];
                const style = Parts.list.find(p => p.store === "driftStyle");
                t.check("a link shows the page's own name, icon and line", !!toStyle && toStyle.text === "Appearance" && toStyle.iconName === "palette" && toStyle.description === (style.hint ?? style.what), [toStyle?.text, toStyle?.iconName, toStyle?.description]);
                goneToggle.toggled(true);
                const editor = t.find(app.page, c => c.geo !== undefined && c.aim !== undefined)[0];
                // The layout editor's edits (tests/qml/settingsapp/layout.qml drives it with the
                // pointer and keys): a move to another zone writes both zones at once.
                t.check("Bar page has the layout editor, offering a separator and a spacer", !!editor && editor.layout.center.join() === "weatherMoon,time,date" && editor.addable.some(w => w.id === "separator") && editor.addable.some(w => w.id === "spacer"), editor?.layout);
                editor.toZone("weatherMoon", { zone: "center", index: 0 }, "right");
                const moved = JSON.parse(t.readNow(DriftSettings.driftPath)).driftBar ?? {};
                t.check("editor: to the zone after, at its start; both zones written", Array.isArray(moved.centerItems) && String(moved.centerItems) === "time,date" && String(moved.rightItems ?? "").startsWith("weatherMoon,updateNews"), JSON.stringify(moved));
                editor.step("weatherMoon", { zone: "right", index: 0 }, -1);
                editor.add("separator", "left");
                editor.step("separator", { zone: "left", index: 1 }, -1);
                const back = JSON.parse(t.readNow(DriftSettings.driftPath)).driftBar ?? {};
                t.check("editor: Up past a zone's start goes to the zone before; a separator added, moved", String(back.centerItems) === "time,date,weatherMoon" && String(back.leftItems) === "separator,windowTitle", JSON.stringify(back));
                editor.remove("separator", { zone: "left", index: 0 });
                editor.move("weatherMoon", { zone: "center", index: 2 }, { zone: "center", index: 0 });
                const restored = JSON.parse(t.readNow(DriftSettings.driftPath)).driftBar ?? {};
                t.check("editor: a row taken off; the layout as it was", String(restored.leftItems) === "windowTitle" && String(restored.centerItems) === "weatherMoon,time,date" && !(restored.rightItems ?? []).includes("weatherMoon"), JSON.stringify(restored));
                t.resets(editor);
            });
        }

        // Reset to default: the bar layout and Quick Settings' order lists.
        function resets(editor) {
            const resetRow = t.find(editor, c => c.objectName === "reset")[0];
            const bar = app.page.defaults;
            t.check("the default layout offers no reset", !!resetRow && !resetRow.visible && !editor.modified);
            editor.toZone("weatherMoon", { zone: "center", index: 0 }, "left");
            editor.add("separator", "right");
            t.check("a changed layout offers \"Reset to default\"", resetRow.visible && editor.modified && editor.implicitHeight >= resetRow.y + resetRow.height, [resetRow.visible, resetRow.y, editor.implicitHeight]);
            editor.reset();
            const layout = JSON.parse(t.readNow(DriftSettings.driftPath)).driftBar ?? {};
            t.check("reset: the default layout in settings.json, the editor shows it, no reset row", JSON.stringify([layout.leftItems, layout.centerItems, layout.rightItems]) === JSON.stringify([bar.leftItems, bar.centerItems, bar.rightItems]) && editor.layout.center.join() === bar.centerItems.join() && !resetRow.visible, JSON.stringify(layout));

            app.current = "driftQuickSettings";
            const lists = t.find(app.page, c => c.reordered !== undefined && c.resetKeys !== undefined);
            t.check("Quick Settings: the order lists, each with its key to reset (the tiles are edited in the popout)", lists.length === 2 && lists.map(l => l.resetKeys.join()).sort().join() === "order,sectionOrder", lists.map(l => l.resetKeys?.join()).join());
            const icons = lists.find(l => l.resetKeys[0] === "order");
            const row = icons ? t.find(icons, c => c.isSettingsRow === true && c.text === "Reset to default")[0] : null;
            t.check("... no reset row while the order is the default", !!row && !row.visible && !icons.modified);
            t.check("a reset compares lists by value: [\"a,b\"] is not [\"a\", \"b\"], lists of objects key by key", !icons.resets.same(["a,b"], ["a", "b"]) && !icons.resets.same([{ id: "x" }], [{ id: "y" }]) && icons.resets.same([{ id: "x" }], [{ id: "x" }]) && icons.resets.same("12", 12));
            const first = icons.model[0].id;
            icons.move(0, 1);
            const moved = JSON.parse(t.readNow(DriftSettings.driftPath)).driftQuickSettings?.order ?? [];
            t.check("a row moved down: the order is stored, the reset row shows below the rows", moved[1] === first && row.visible && row.y >= icons.rowsHeight && icons.height >= row.y + row.height, [moved, row.y, icons.rowsHeight]);
            row.clicked(false);
            const back = JSON.parse(t.readNow(DriftSettings.driftPath)).driftQuickSettings?.order;
            t.check("Reset to default stores the default order; the list shows it, the row goes", JSON.stringify(back) === JSON.stringify(app.page.defaults.order) && !icons.modified && !row.visible, back);
            // A reset of several keys is one write.
            lists.forEach(l => l.move(0, 1));
            const writes = DriftSettings.writes;
            icons.resets.resetToDefault(["order", "sectionOrder"]);
            const qs = JSON.parse(t.readNow(DriftSettings.driftPath)).driftQuickSettings ?? {};
            t.check("a reset of two order lists is one write of settings.json", DriftSettings.writes === writes + 1 && ["order", "sectionOrder"].every(k => JSON.stringify(qs[k]) === JSON.stringify(app.page.defaults[k])), (DriftSettings.writes - writes) + " " + JSON.stringify(qs));
            t.dockPins(() => t.undoes(() => t.changedPage(() => t.brokenFile())));
        }

        // drift · Dock's pinned apps: the list writes the dock's own pins.json in its new order.
        function dockPins(next) {
            const pinsPath = Quickshell.env("DRIFT_HOME") + "/.local/state/drift/dock/pins.json";
            app.current = "driftDock";
            t.waitFor(() => app.page?.store === "driftDock" && t.find(app.page, c => c.objectName === "pinList").length === 1, () => {
                const list = t.find(app.page, c => c.objectName === "pinList")[0];
                // The state folder is made asynchronously: write until the file holds it.
                t.waitFor(() => {
                    app.page.savePins(["dt-a", "dt-b", "dt-c"]);
                    return t.readNow(pinsPath).includes("dt-c");
                }, () => {
                    t.waitFor(() => list.count === 3, () => {
                        list.move(0, 1);
                        const moved = JSON.parse(t.readNow(pinsPath) || "[]");
                        t.check("dock: a pin moved in the list is stored in the dock's pins.json in that order", moved.join() === "dt-b,dt-a,dt-c", moved.join());
                        app.page.savePins([]);
                        next();
                    });
                });
            });
        }

        // Settings → Changed: exactly the keys off their default, by their row's label; a
        // reset there takes the key out and the row goes; a click opens its page.
        function changedPage(next) {
            const file = () => JSON.parse(t.readNow(DriftSettings.driftPath));
            DriftSettings.setMany([["driftHypr", "gapsIn", 5], ["driftTime", "showSeconds", true], ["driftTime", "showDate", file().driftTime?.showDate ?? ""]]);
            app.open("changed");
            t.waitFor(() => t.find(app.page, c => c.objectName === "changed-driftHypr").length === 1, () => {
                const cards = t.find(app.page, c => typeof c.objectName === "string" && c.objectName.startsWith("changed-"));
                const keysOf = id => t.find(cards.find(c => c.objectName === "changed-" + id) ?? app.page, c => c.resetKeys !== undefined && c.key !== undefined && c.visible).map(r => r.key);
                const stored = file();
                const want = Object.keys(stored).filter(k => k !== "$version");
                t.check("Changed: a card per page with a changed key, the side list's order", cards.every(c => want.includes(c.objectName.slice(8))), cards.map(c => c.objectName).join());
                const value = r => r ? t.find(r, c => c.objectName === "changedValue")[0]?.text : undefined;
                const gaps = t.find(app.page, c => c.key === "gapsIn" && c.resetKeys !== undefined)[0];
                t.check("Changed: the row's label from its page, the value now and the default in words", !!gaps && gaps.text === "Gaps between windows" && gaps.description === "Default: 12 px" && value(gaps) === "5 px" && gaps.modified, [gaps?.text, gaps?.description, value(gaps)]);
                t.check("Changed: only keys off their default", keysOf("driftTime").includes("showSeconds") && !keysOf("driftHypr").includes("gapsOut"), [keysOf("driftTime").join(), keysOf("driftHypr").join()]);
                t.find(gaps, c => c.objectName === "changedReset")[0].clicked();
                t.check("Changed: its reset takes the key out of settings.json", file().driftHypr?.gapsIn === undefined, JSON.stringify(file().driftHypr));
                t.waitFor(() => t.find(app.page, c => c.key === "gapsIn" && c.resetKeys !== undefined).length === 0, () => {
                    t.check("Changed: and the row goes", t.find(app.page, c => c.key === "gapsIn" && c.resetKeys !== undefined).length === 0);
                    t.find(app.page, c => c.key === "showSeconds" && c.resetKeys !== undefined)[0].clicked(false);
                    t.check("Changed: a row opens its page", app.current === "driftTime", app.current);
                    next();
                });
            });
        }

        // Ctrl+Z: a toggle, a slider drag and a list entry, undone in turn across pages, on
        // the page and in settings.json; the line names the row; Ctrl+Shift+Z makes one again.
        function undoes(next) {
            const file = () => JSON.parse(t.readNow(DriftSettings.driftPath));
            const line = app.undoLine;
            // Only this test's changes in the history.
            DriftSettings.undoStack = [];
            DriftSettings.redoStack = [];
            app.current = "driftTime";
            const sec = t.find(app.page, c => c.key === "showSeconds" && c.checked !== undefined)[0];
            const secWas = sec.checked;
            sec.clicked(false);
            t.check("undo: a change shows the line, naming the row and the page", line.shown && line.said === "Changed " + sec.text + " on " + app.entry.name && !line.canRedo, line.said);
            app.current = "driftHypr";
            const gaps = t.find(app.page, c => c.key === "gapsIn" && c.editingStarted !== undefined)[0];
            const gapsWas = file().driftHypr?.gapsIn;
            // A stubbed `drift settings overrides` answer: a later gap shows on its row alone.
            app.page.overrides = [{ store: "driftHypr", key: "gapsIn", option: "general:gaps_in", value: "20 20 20 20" }];
            const noted = t.find(app.page, c => c.objectName === "overriddenBy" && c.visible);
            t.check("a gap your Hyprland config sets again: a note on its row, no other", noted.length === 1 && t.row("Gaps between windows")?.overriddenBy.includes("sets this to 20 20 20 20"), noted.map(n => n.text));
            app.page.overrides = [];
            t.check("without it, no note", t.find(app.page, c => c.objectName === "overriddenBy" && c.visible).length === 0);
            const writes = DriftSettings.undoStack.length;
            gaps.editingStarted();
            gaps.edited(gaps.value + 1);
            gaps.edited(gaps.value + 2);
            gaps.edited(gaps.value + 3);
            gaps.editingFinished();
            t.check("undo: a slider drag is one change", DriftSettings.undoStack.length === writes + 1, DriftSettings.undoStack.length - writes);
            app.current = "driftCalendar";
            const list = t.find(app.page, c => c.key === "hideTitles" && c.entries !== undefined)[0];
            list.add("Undo me");
            t.check("undo: three changes made", file().driftCalendar.hideTitles.includes("Undo me") && file().driftHypr.gapsIn !== gapsWas, t.readNow(DriftSettings.driftPath));
            line.undo();
            t.check("undo: the list entry goes again, the line says so", !(file().driftCalendar.hideTitles ?? []).includes("Undo me") && line.said.startsWith("Undone: ") && line.canRedo, line.said);
            line.undo();
            t.check("undo: the drag goes back as one, from another page", file().driftHypr?.gapsIn === gapsWas && line.said.includes("Gaps between windows"), [file().driftHypr?.gapsIn, gapsWas, line.said]);
            line.undo();
            app.current = "driftTime";
            const sec2 = t.find(app.page, c => c.key === "showSeconds" && c.checked !== undefined)[0];
            t.check("undo: the toggle is back, on the page and in the file", sec2.checked === secWas && String(file().driftTime.showSeconds) === String(secWas), [sec2.checked, secWas]);
            t.check("undo: nothing more to undo", line.undo() === false);
            line.redo();
            t.check("redo: the toggle changes again", sec2.checked !== secWas && line.said.startsWith("Done again: "), line.said);
            line.undo();
            next();
        }

        // A settings.json that does not parse: the "Changes are not saved" row's button
        // puts back the last version that worked, the file the app read last.
        function brokenFile() {
            const good = JSON.parse(t.readNow(DriftSettings.driftPath));
            delete good["$version"];
            // The app has read its last write back (a hand edit comes later than that).
            t.waitFor(() => JSON.stringify(DriftSettings.stored) === JSON.stringify(good), () => {
                writer.setText('{"$version":1, "driftTime": {');
                t.waitFor(() => DriftSettings.problem !== "", () => t.restoreGood(good));
            });
        }
        function restoreGood(good) {
            const row = t.find(app, c => c.isSettingsRow === true && c.kind === "error" && c.text.startsWith("Changes are not saved"))[0];
            const button = row ? t.find(row, c => c.text === "Restore the last version that works")[0] : null;
            t.check("a broken settings.json: the row offers to restore the last version that works", !!row && row.visible && !!button && button.visible, DriftSettings.problem);
            button.clicked();
            // The row folds shut: it is gone once the fold has closed.
            t.waitFor(() => DriftSettings.problem === "" && !restoring.running && !row.visible, () => {
                let back = null;
                try {
                    back = JSON.parse(t.readNow(DriftSettings.driftPath));
                } catch (e) {}
                if (back)
                    delete back["$version"];
                t.check("its button brings back the last good settings.json; the row goes", JSON.stringify(back) === JSON.stringify(good) && !row.visible, t.readNow(DriftSettings.driftPath).replace(/\s+/g, " "));
                restoring.good = good;
                restoring.command = [DriftSettings.drift, "settings", "restore", "--json"];
                restoring.running = true;
            });
        }
        // The broken file is kept beside the versions, and the versions are there for Updates.
        Process {
            id: restoring
            property var good: null
            stdout: StdioCollector {
                onStreamFinished: {
                    let list = [];
                    try {
                        list = JSON.parse(text);
                    } catch (e) {}
                    t.check("drift settings restore --json lists the kept versions", list.length > 0 && list.every(v => v.n > 0 && v.when > 0 && Array.isArray(v.changed)), text.slice(0, 200));
                    t.earlierSettings(list, restoring.good);
                }
            }
        }
        // System → Updates → Advanced, the earlier settings: a row per kept version, Restore puts it back.
        function earlierSettings(list, good) {
            app.current = "driftUpdates";
            t.waitFor(() => app.page.versions.length === list.length && list.length > 0, () => {
                const rows = t.find(app.page, c => c.modelData?.n !== undefined && c.modelData?.changed !== undefined);
                t.check("Updates: a row per kept version under Advanced", rows.length === list.length && rows[0].text.match(/^Settings of \d/), [rows.length, list.length, rows[0]?.text]);
                const oldest = list[list.length - 1];
                const want = t.readNowVersion(oldest.file);
                const restore = t.find(rows[rows.length - 1], c => c.text === "Restore")[0];
                restore.clicked();
                t.waitFor(() => !app.page.versionsQuery.changing && t.readNow(DriftSettings.driftPath) === want, () => {
                    t.check("Restore puts that version back", t.readNow(DriftSettings.driftPath) === want && app.page.versionsQuery.failure === "", app.page.versionsQuery.failure);
                    // The settings it replaced are the newest version now: Restore on it undoes it.
                    t.waitFor(() => !app.page.versionsQuery.running && app.page.versions.length === list.length + 1, () => {
                        const undo = t.readNowVersion(app.page.versions[0].file);
                        t.check("... and the settings it replaced are kept first, the newest row", JSON.stringify(JSON.parse(undo)) === JSON.stringify(Object.assign({ "$version": 1 }, good)), undo.replace(/\s+/g, " "));
                        app.page.restoreVersion(1);
                        t.waitFor(() => !app.page.versionsQuery.changing && t.readNow(DriftSettings.driftPath) === undo, () => t.followsFile(() => {
                            app.current = "driftWallpaper";
                            wallpaperShown.restart();
                        }));
                    });
                });
            });
        }
        // The generated files follow settings.json, not the page that is open: a hand edit
        // reaches hypr-settings.lua with Updates open, a restore puts the value of before back there
        // too, and a value an apply cannot use shows at the top of its page.
        function followsFile(next) {
            const lua = Quickshell.env("DRIFT_HOME") + "/.config/drift/hypr-settings.lua";
            const edit = gaps => {
                const j = JSON.parse(t.readNow(DriftSettings.driftPath));
                j.driftHypr = Object.assign({}, j.driftHypr ?? {}, { gapsOut: gaps });
                writer.setText(JSON.stringify(j, null, 2) + "\n");
            };
            const gaps = () => Number((t.readNow(lua).match(/gaps_out = (\d+)/) ?? [])[1]);
            edit(13);
            t.waitFor(() => gaps() === 13, () => {
                t.check("a hand edit of settings.json reaches hypr-settings.lua with no Windows page open", app.current === "driftUpdates" && t.readNow(lua).includes("gaps_out = 13"), t.readNow(lua).match(/gaps_out = \d+/));
                // A restore keeps the file it replaces (the 13) first: a second restore puts it back.
                app.page.versionsQuery.refresh();
                t.waitFor(() => !app.page.versionsQuery.running && app.page.versions.length > 0, () => {
                    const was = JSON.parse(t.readNowVersion(app.page.versions[0].file)).driftHypr?.gapsOut ?? 12;
                    app.page.restoreVersion(1);
                    t.waitFor(() => !app.page.versionsQuery.changing && gaps() === was, () => {
                        app.page.restoreVersion(1);
                        t.waitFor(() => !app.page.versionsQuery.changing && gaps() === 13, () => {
                            t.check("a restore from Updates puts the restored values in hypr-settings.lua, both ways", was !== 13 && t.readNow(lua).includes("gaps_out = 13"), [was, t.readNow(lua).match(/gaps_out = \d+/)]);
                            edit(999);
                            app.current = "driftHypr";
                            const page = app.page;
                            const note = () => t.find(page, c => c.objectName === "applyFailed")[0];
                            t.waitFor(() => note()?.visible && page.applier.failure.includes("gapsOut"), () => {
                                t.check("a value the apply cannot use shows at the top of its page", !!note() && note().visible && page.applier.failure.includes("driftHypr.gapsOut"), page.applier.failure);
                                edit(12);
                                t.waitFor(() => !note()?.visible, () => {
                                    t.check("... and goes once the value is good again", !note()?.visible, page.applier.failure);
                                    next();
                                });
                            });
                        });
                    });
                });
            });
        }
        function readNowVersion(name) {
            return t.readNow(Quickshell.env("DRIFT_HOME") + "/.local/state/drift/settings/" + name);
        }

        // The folder is listed asynchronously; session.json is read again a moment after a write.
        Timer {
            id: wallpaperShown
            interval: 100
            onTriggered: t.waitFor(() => t.sessionJson().hiddenTrayIds.length === 0 && t.find(app.page, c => c.filePath !== undefined && c.selected !== undefined).length === 2, () => {
                const s = t.sessionJson();
                t.check("switching a tray icon on takes it out of hiddenTrayIds, the rest of session.json kept", s.hiddenTrayIds.length === 0 && s.configVersion === 7 && s.wallpaperPath.endsWith("/b.png"), session.text());
                const tiles = t.find(app.page, c => c.filePath !== undefined && c.selected !== undefined);
                t.check("Wallpaper page shows the two pictures of the folder", tiles.length === 2, tiles.length);
                t.check("the current picture is the selected one", tiles.filter(x => x.selected).map(x => x.fileName).join() === "b.png");
                const rotate = t.find(app.page, c => c.key === "rotate")[0];
                t.check("rotation is off (the default) and unlocked", rotate && rotate.checked === false && rotate.enabled);
                rotate.clicked(false);
                t.waitFor(() => JSON.parse(t.readNow(DriftSettings.driftPath)).driftWallpaper?.rotate === true, () => {
                    DriftSession.setWallpaper(Quickshell.env("DRIFT_PICS") + "/a.png");
                    const nextRow = t.find(app.page, c => c.command !== undefined && c.text === "Next picture")[0];
                    t.check("Next picture asks drift-wallpaper", !!nextRow && nextRow.command[0].endsWith("/drift-wallpaper") && nextRow.command[1] === "next", JSON.stringify(nextRow?.command));
                    t.waitFor(() => t.sessionJson().wallpaperPath.endsWith("/a.png"), () => {
                        const s = t.sessionJson();
                        t.check("rotation lands in settings.json, the picture in session.json", s.rotate === undefined && s.wallpaperPath.endsWith("/a.png") && s.configVersion === 7, session.text().replace(/\s+/g, " "));
                        // Another process (drift migrate) writes the file; set() must start from the file, not from its copy.
                        const other = Qt.createQmlObject('import Quickshell.Io; Process { }', t);
                        other.command = ["sh", "-c", 'jq ".fromElsewhere = 1" "$1" > "$1.new" && mv "$1.new" "$1"', "sh", DriftSession.path];
                        other.exited.connect(() => {
                            DriftSession.set("hiddenAudioDevices", ["x"]);
                            const s2 = JSON.parse(t.readNow(DriftSession.path));
                            t.check("DriftSession.set keeps a key another process just wrote", s2.fromElsewhere === 1 && s2.hiddenAudioDevices?.[0] === "x", t.readNow(DriftSession.path).replace(/\s+/g, " "));
                            t.perMonitorPicture();
                        });
                        other.running = true;
                    });
                });
            })
        }
        // One picture per monitor: the grid picks for the monitor chosen above it, stored by its
        // Hyprland description (the stand-in hyprctl's two monitors).
        function perMonitorPicture() {
            t.find(app.page, c => c.key === "perMonitor")[0].edited(true);
            const pickRow = () => t.find(app.page, c => c.isSettingsRow === true && c.text === "Picture for" && c.options !== undefined)[0];
            t.waitFor(() => pickRow()?.visible === true && pickRow().options.length === 3, () => {
                const pick = pickRow();
                t.check("Picture for: every monitor, then the monitors left to right by model", pick.options.map(o => o.label).join() === "Every monitor,Panel A,Panel B", JSON.stringify(pick.options));
                pick.edited(pick.options[2].value);
                const tileB = t.find(app.page, c => c.fileName === "b.png" && c.selected !== undefined)[0];
                app.page.pick(tileB.filePath);
                t.waitFor(() => t.sessionJson().monitorWallpapers?.["Maker B Panel B 0001"]?.endsWith("/b.png") === true, () => {
                    const s = t.sessionJson();
                    t.check("a click stores the picture for that monitor only, the common one stays", s.wallpaperPath.endsWith("/a.png") && Object.keys(s.monitorWallpapers).length === 1, session.text().replace(/\s+/g, " "));
                    t.check("the grid shows that monitor's picture", tileB.selected);
                    const back = t.row("Use the common picture");
                    t.check("a monitor with its own picture can go back to the common one", !!back && back.visible);
                    back.clicked(false);
                    t.waitFor(() => Object.keys(t.sessionJson().monitorWallpapers ?? {}).length === 0, () => {
                        t.check("it does", !tileB.selected && JSON.parse(t.readNow(DriftSettings.driftPath)).driftWallpaper.perMonitor === true);
                        t.onlineSource();
                    });
                });
            });
        }
        // An online source: "Take pictures from" swaps the folder's rows for the search
        // terms and "More like the ones I kept", Keep this one appears, the grid lists the source's cache.
        function onlineSource() {
            const visibleRow = title => t.row(title)?.visible === true;
            const from = () => t.row("Take pictures from");
            t.check("Source: Folder by default, with the folder's rows", from()?.value === "folder" && visibleRow("Folder") && visibleRow("Shuffle") && !visibleRow("Search for"), from()?.value);
            from().edited("wallhaven");
            t.waitFor(() => JSON.parse(t.readNow(DriftSettings.driftPath)).driftWallpaper?.source === "wallhaven" && visibleRow("Search for"), () => {
                t.check("Wallhaven: search terms and kept ones instead of the folder's rows", !visibleRow("Folder") && !visibleRow("Shuffle") && visibleRow("More like the ones I kept"));
                t.check("the search terms start at landscape, the kept ones count", t.row("Search for").value === "landscape" && t.row("More like the ones I kept").checked === true, t.row("Search for").value);
                const keep = t.find(app.page, c => c.command !== undefined && c.text === "Keep this one")[0];
                t.check("Keep this one asks drift-wallpaper", !!keep && keep.visible && keep.command[0].endsWith("/drift-wallpaper") && keep.command[1] === "keep", JSON.stringify(keep?.command));
                t.check("the grid lists the source's cache", app.page.folder === Paths.cache + "/wallpapers/wallhaven/shown", app.page.folder);
                t.row("Search for").edited("  mountain +lake ");
                t.waitFor(() => JSON.parse(t.readNow(DriftSettings.driftPath)).driftWallpaper?.search === "mountain +lake", () => {
                    t.check("the terms are stored as typed, trimmed", true);
                    from().edited("folder");
                    t.waitFor(() => visibleRow("Folder"), () => {
                        t.check("back to Folder: no Keep this one, no search", !keep.visible && !visibleRow("Search for"));
                        app.current = "driftDisplays";
                        t.displaysShown();
                    });
                });
            });
        }
        function sessionJson() {
            return JSON.parse(session.text());
        }

        // Displays: the monitors come from a stand-in hyprctl, read when the page loads; wait for
        // both rows and the picked monitor's controls, not a fixed time (on a busy machine
        // the list was still empty after 800 ms).
        function displaysShown() {
            const settingsRow = c => c.isSettingsRow === true && (c.values !== undefined || c.options !== undefined) && c.edited !== undefined && c.text !== "Picture";
            t.waitFor(() => t.find(app.page, c => c.isSettingsRow === true && String(c.text).includes("  ·  ")).length === 2
                           && t.find(t.openFold(), settingsRow).length === 8, () => {
                const rows = t.find(app.page, c => c.isSettingsRow === true && String(c.text).includes("  ·  "));
                t.check("Displays lists the monitors left to right", rows.map(r => r.text).join() === "Left  ·  Panel A,Right  ·  Panel B", rows.map(r => r.text).join());
                t.check("a row says mode, scale, position, colour and VRR", rows[1]?.description === "2560 × 1440  ·  280 Hz  ·  scale 1  ·  at 2560, 0  ·  SDR, EDID colours, 10-bit  ·  VRR off", rows[1]?.description);
                const own = t.row("Standard");
                t.check("Profiles: these monitors' own one, in use and not saved yet", !!own && own.description.startsWith("In use. Not saved yet") && !t.row("Laptop only"), own?.description);
                t.check("it can be saved", t.find(own, c => typeof c.clicked === "function" && c.text === "Save" && c.visible).length === 1);
                // The picked monitor's settings fold open under its row.
                const choices = t.find(t.openFold(), settingsRow);
                t.check("the picked monitor has its controls, the side of the other one last (dropdowns, a monitor has any number of modes)", choices.slice(0, 7).map(r => r.text).join() === "Resolution,Refresh rate,Scale,Rotation,Variable refresh rate (VRR),Colour,Colour depth" && String(choices[7]?.text).startsWith("Place next to "), choices.map(r => r.text).join());
                const picture = t.find(t.openFold(), c => c.isSettingsRow === true && c.text === "Picture" && c.currentLabel !== undefined)[0];
                t.check("they show what it runs", choices[0]?.value === "2560x1440@144.00" && choices[1]?.value === "2560x1440@144.00" && choices[3]?.value === "0" && choices[6]?.value === "8" && picture?.value === "none", choices.map(r => r.value).join() + " " + picture?.value);
                t.check("Picture is a dropdown, one line per choice", !!picture && picture.options.length >= 2 && picture.currentLabel !== "", JSON.stringify(picture?.options));
                t.check("they can be used", choices.every(r => r.enabled));
                const boxes = t.find(app.page, c => String(c.objectName).startsWith("arrange-"));
                t.check("the arrangement shows both monitors side by side", boxes.length === 2 && boxes[0].y === boxes[1].y && boxes[0].x !== boxes[1].x, boxes.map(b => `${b.x},${b.y}`).join(" "));
                // Panel B dropped left of Panel A swaps them; a gap or a cover cannot be tried.
                const arr = t.find(app.page, c => c.objectName === "arrange")[0];
                const tryRow = t.find(app.page, c => c.objectName === "arrangeTry")[0];
                const tryButton = t.find(tryRow, c => typeof c.clicked === "function" && c.text === "Try")[0];
                const f = arr.children[0].fitted;
                const b = arr.shown.find(r => r.label === "Panel B")?.id, a = arr.shown.find(r => r.label === "Panel A")?.id;
                arr.drop(b, f.ox + (-2500 - f.x0) * f.scale, f.oy + (30 - f.y0) * f.scale);
                const pos = id => arr.draft.find(r => r.id === id);
                t.check("arrange: a drop left of the other snaps there, in line", pos(b).x === -2560 && pos(b).y === 0 && pos(a).x === 0, JSON.stringify(arr.draft));
                t.check("arrange: the swap can be tried", arr.changed && arr.problem === "" && tryRow.visible && tryButton.enabled, [arr.changed, arr.problem, tryButton?.enabled]);
                arr.draft = arr.draft.map(r => r.id === b ? Object.assign({}, r, { x: -3000 }) : r);
                t.check("arrange: a gap says why and cannot be tried", arr.problem.includes("stand apart") && !tryButton.enabled, arr.problem);
                t.find(tryRow, c => typeof c.clicked === "function" && c.text === "Reset")[0].clicked();
                t.check("arrange: Reset puts the monitors' own arrangement back", arr.draft === null && !tryRow.visible);
                const side = choices[7];
                const sides = side ? side.model.map((label, i) => label + (side.values[i] === side.value ? "*" : "")).join() : "";
                t.check("a side of the other monitor can be picked, the one it has is marked", sides === "Left*,Right,Above,Below" && side.values.every(v => String(v).includes(":")), sides);
                const names = t.find(app.page, c => c.objectName === "mapTileName");
                t.check("the map's names stay on one line inside their tiles", names.length === 2 && names.every(n => n.lineCount === 1 && n.wrapMode === Text.NoWrap), names.map(n => n.lineCount).join());
                const off = t.find(t.openFold(), c => typeof c.clicked === "function" && c.text === "Turn off")[0];
                t.check("a monitor can be switched off", !!off && off.enabled);
                const trial = app.page.command(["try", "x", "scale", "2"]);
                t.check("a change runs in a scope of its own", trial[0] === "systemd-run" && trial.slice(-4).join() === "try,x,scale,2", JSON.stringify(trial));
                const arrange = t.find(app.page, c => c.command !== undefined && c.text === "Arrange displays")[0];
                t.check("Arrange displays is usable once custom.lua loads monitors.lua", !!arrange && arrange.enabled);
                t.check("it starts in a scope of its own", !!arrange && arrange.command[0] === "systemd-run" && arrange.command[arrange.command.length - 1].endsWith("/drift-displays"), JSON.stringify(arrange?.command));
                t.displaysFolds();
            });
        }
        // The monitor rows under Displays → Monitors, each with its fold.
        function displayRows() {
            return t.find(app.page, c => c.mon !== undefined && c.fold !== undefined);
        }
        function openFold() {
            return t.displayRows().find(r => r.fold.open)?.fold ?? { children: [] };
        }
        // The side list has the page's cards only, whichever monitor is picked; picking one in
        // the arrangement opens its fold and shuts the other.
        function displaysFolds() {
            const titles = () => app.sections.map(c => c.title).join();
            const open = () => t.displayRows().filter(r => r.fold.open).map(r => r.index).join();
            t.check("displays: the side list is Monitors, Profiles and Night Light, without More and Related", titles() === "Monitors,Profiles,Night Light", titles());
            t.check("displays: one fold open, the first monitor's", open() === "0", open());
            app.page.pick(app.page.monitors[1].id_description);
            t.check("displays: picking in the arrangement opens that monitor's fold, the other shuts", open() === "1", open());
            t.check("displays: the side list stays the same", titles() === "Monitors,Profiles,Night Light", titles());
            t.displayRows()[1].clicked(false);
            t.check("displays: its row shuts it", open() === "", open());
            app.current = "driftAutostart";
            t.autostartShown();
        }

        function row(title) {
            return find(app.page, c => c.isSettingsRow === true && c.text === title)[0];
        }
        function toggleOf(item) {
            return find(item, c => c.checked !== undefined && c.toggled !== undefined)[0];
        }

        // Autostart: one list of the user's apps and the installed ones, the off ones folded.
        function named(name) {
            return find(app.page, c => c.objectName === name)[0];
        }
        function autostartShown() {
            t.waitFor(() => app.page.loaded && ["Chat", "Lights", "Zzdrift Tray"].every(x => !!t.row(x)), () => {
                const names = app.page.shownItems.map(i => i.name).join();
                t.check("Autostart: one list by name, the user's apps and the installed ones", names === "Chat,Lights,Zzdrift Tray", names);
                t.check("on and off are the switches", t.toggleOf(t.row("Chat")).checked && !t.toggleOf(t.row("Lights")).checked && t.toggleOf(t.row("Zzdrift Tray")).checked);
                t.check("installed apps that are off wait behind one row", !t.row("Blueman Applet") && t.named("showMore").text === "Show 1 more that is off", t.named("showMore").text);
                t.named("showMore").clicked(false);
                t.check("... which shows them, with the reason", t.row("Blueman Applet")?.description === "Drift pairs Bluetooth devices itself" && t.toggleOf(t.row("Blueman Applet")).checked === false, t.row("Blueman Applet")?.description);
                const more = find(app.page, c => c.collapsible === true && c.title === "Advanced")[0];
                t.check("services and custom.lua are under Advanced, folded", !!more && !more.expanded);
                more.expanded = true;
                t.check("what custom.lua starts itself is listed there", t.row("Tray bridge")?.description === "In custom.lua: Wine tray icons", t.row("Tray bridge")?.description);
                t.check("... with the user's own unit, not Drift's", !!t.row("backup") && !t.row("drift-dock"));
                t.toggleOf(t.row("Zzdrift Tray")).toggled(false);
                t.toggleOf(t.row("Blueman Applet")).toggled(true);
                t.toggleOf(t.row("Blueman Applet")).toggled(false);
                // Two quick clicks, the second while the first is still being written: both land.
                t.toggleOf(t.row("Chat")).toggled(false);
                t.toggleOf(t.row("Lights")).toggled(true);
                t.switched();
            });
        }
        function switched() {
            t.waitFor(() => list.text().startsWith("# kept\noff | Chat") && list.text().includes("\non | Lights") && (JSON.parse(t.readNow(DriftSettings.driftPath)).driftAutostart?.installedOff ?? []).length === 1, () => {
                t.check("two quick switches both write the list, comments kept", list.text() === "# kept\noff | Chat | network, tray | letschat\non | Lights | delay 5 | openrgb\n", list.text());
                const entries = JSON.parse(t.readNow(DriftSettings.driftPath)).driftAutostart ?? {};
                t.check("switching an installed one goes into Drift's settings, only what differs from its default", JSON.stringify([entries.installedOff, entries.installedOn]) === '[["zzdrift-tray.desktop"],[]]', JSON.stringify(entries));
                t.check("an app switched off now stays in the list", !!t.row("Zzdrift Tray") && t.named("showMore")?.visible === true);
                t.named("addApp").clicked(false);
                t.searched();
            });
        }
        // The desktop entries are scanned the first time something asks for them.
        function picker() {
            return find(app.page, c => c.browse === true && c.matches !== undefined)[0];
        }
        function searched() {
            t.waitFor(() => (t.picker()?.matches ?? []).some(a => a.id === "zzdrifttest"), () => {
                const p = t.picker();
                t.check("Add app lists the installed apps before anything is typed", p.searchText === "" && p.matches.length > 0, p.matches.length);
                p.searchText = "zzdrift";
                t.check("typing narrows them", p.matches.length === 1 && p.matches[0].id === "zzdrifttest", JSON.stringify(p.matches.map(a => a.id)));
                const found = p.matches[0];
                p.picked(found);
                t.check("one click adds it and shuts the picker", !app.page.adding);
                p.picked(found);
                t.check("a second click while it shuts adds nothing more", app.page.queue.length === 0, app.page.queue);
                t.added();
            });
        }
        function added() {
            // The page's own list, not the file: the picker's row has the same name and shows until the page has read the file.
            t.waitFor(() => list.text().includes("Zzdrift Test") && app.page.state.entries.some(e => e.name === "Zzdrift Test"), () => {
                t.check("a line with the waits Drift chose", list.text().endsWith("\non | Zzdrift Test | notifications | gtk-launch zzdrifttest\n"), list.text());
                app.page.adding = true;
                // The picker of before may still be there, with "zzdrift" in its field.
                t.picker().searchText = "";
                const left = t.picker().matches;
                t.check("the picker leaves it out from now on", left.length > 0 && !left.some(a => a.id === "zzdrifttest"), left.length);
                app.page.adding = false;
                t.row("Zzdrift Test").clicked(false);
                t.waitFor(() => !!t.row("Opens on"), () => {
                    const where = t.row("Opens on");
                    t.check("it opens to one question, the rest folded", !!t.row("Remove from Autostart") && t.named("appAdvanced").visible, where.description);
                    t.check("the monitors to pick, left to right", JSON.stringify(app.page.choices.map(c => c.label)) === '["Panel A","Panel B"]', JSON.stringify(app.page.choices));
                    find(app.page, c => c.single === true && c.chosen !== undefined && c.text === "Opens on")[0].chosen(app.page.choices[0].desc);
                    t.placed();
                });
            });
        }
        function placed() {
            t.waitFor(() => t.row("Zzdrift Test")?.description === "Opens on Panel A", () => {
                t.check("the monitor picked is in its line at once", list.text().endsWith("\non | Zzdrift Test | notifications, screen zzdrifttest on Maker A Panel A 0002 | gtk-launch zzdrifttest\n"), list.text());
                t.check("its details stay open", app.page.opened === "own:Zzdrift Test" && !!t.row("Opens on"));
                app.page.opened = "";
                const chat = app.page.state.entries.find(e => e.name === "Chat");
                app.page.change(chat, { waits: chat.waits.concat(["delay 3"]) });
                app.page.change(chat, { command: "letschat --start-in-tray" });
                t.edited();
            });
        }
        function edited() {
            t.waitFor(() => list.text().includes("start-in-tray"), () => {
                t.check("two edits change the line in place, on or off kept", list.text().startsWith("# kept\noff | Chat | network, tray, delay 3 | letschat --start-in-tray\non | Lights"), list.text());
                app.current = "driftKeys";
                t.keysShown();
            });
        }

        // Keys: `drift keys --json` against the stand-in hyprctl's two binds, one row per function
        // with its keys as caps, then Drift's key edited from its row and a key added.
        function keysShown() {
            t.waitFor(() => !!t.row("Clipboard history") && !!t.row("Unnamed key"), () => {
                const clip = t.row("Clipboard history");
                t.check("Keys lists Drift's key by its function under its category", !!clip && t.find(app.page, c => c.title === "Panels").length > 0, JSON.stringify(app.page.listing).slice(0, 300));
                t.check("with the key as caps beside it", t.find(clip, c => c.combos !== undefined)[0]?.combos.map(c => c.join("+")).join() === "Super+V", JSON.stringify(t.find(clip, c => c.combos !== undefined)[0]?.combos));
                t.check("and a key without a description as yours", t.row("Unnamed key")?.description.includes("no line names it") && t.find(app.page, c => c.title === "Other").length > 0, t.row("Unnamed key")?.description);
                app.page.search = "clipboard";
                t.check("search keeps only the function that matches", app.page.rows.length === 1 && !t.row("Unnamed key"), app.page.rows.length);
                app.page.search = "super+v";
                t.check("and finds it by its key", app.page.rows.length === 1 && app.page.rows[0].name === "Clipboard history", app.page.rows.length);
                app.page.search = "";
                t.check("a key only your config has opens no editor", !t.row("Unnamed key")?.clickable);
                t.row("Clipboard history").clicked(false);
                t.check("a click on Drift's row opens the editor on its key", app.page.editing === app.page.rows.find(r => r.name === "Clipboard history").id && app.page.editIndex === -1 && app.page.editKey.key === "V" && app.page.editKey.mods.join() === "SUPER", app.page.editing + " " + JSON.stringify(app.page.editKey));
                t.check("which names what the key meets: Drift's key, taken over", app.page.editClashes.length === 1 && app.page.editClashes[0].source === "drift");
                app.page.editing = "";
                app.page.edit("new", -1, "");
                app.page.editKey = { key: "B", mods: ["SUPER"] };
                app.page.editAction = "close";
                t.check("a free key with an action can be saved", app.page.editProblem === "" && app.page.editClashes.length === 0, app.page.editProblem);
                app.page.save();
                t.waitFor(() => t.keysLua().includes("SUPER + B"), () => {
                    const stored = JSON.parse(t.readNow(DriftSettings.driftPath)).driftKeys ?? {};
                    t.check("adding a key stores it without a description of its own", JSON.stringify(stored.binds) === '[{"key":"SUPER + B","action":"close","arg":"","description":""}]', JSON.stringify(stored));
                    t.check("and drift apply writes it for Hyprland, described by what it does", t.keysLua().includes('{ key = "SUPER + B", action = "close", arg = "", description = "close window" }'), t.keysLua() + " / " + app.page.applier.failure);
                    // The key edited to another action names the new one, not the old.
                    app.page.edit("x", 0, "");
                    t.check("the editor holds no generated description", app.page.editDescription === "", app.page.editDescription);
                    app.page.editAction = "fullscreen";
                    app.page.save();
                    t.waitFor(() => t.keysLua().includes('action = "fullscreen"'), () => {
                        t.check("an edited key with no description follows its action", t.keysLua().includes('{ key = "SUPER + B", action = "fullscreen", arg = "", description = "fullscreen window" }'), t.keysLua());
                        t.keysFit();
                    });
                });
            });
        }
        // A real config's long names and many keys per function: no row's content is wider
        // than the row, the name never runs under the keys.
        function keysFit() {
            const rescue = "rescue: end a screenshot selection or frozen screen, restart a stuck password dialog";
            const b = (key, description, what) => ({ id: key, key, spec: "", description, section: "Yours", source: "config", where: "~/.config/hypr/conf/binds.lua:4", what, page: -1 });
            const binds = [b("Ctrl+Alt+Delete", rescue, ""), b("Super+Ctrl+Shift+Page Down", "", 'window.move({ workspace = "e+1" })'), b("Super+Ctrl+Shift+wheel down", "", 'window.move({ workspace = "e+1" })'),
                b("Super+Shift+Page Down", "", 'window.move({ workspace = "e+1" })'), b("Super+Ctrl+U", "", 'window.move({ workspace = "e+1" })'), b("Super+Shift+U", "", 'window.move({ workspace = "e+1" })'),
                b("Super+T", "", "run /usr/bin/ghostty --class=a.very.long.class.name -e btop --with --many --flags")]
            for (let i = 1; i <= 9; i++)
                binds.push(b("Super+Ctrl+Shift+" + i, "", ""));
            // After the save the page asks drift keys again, and that answer replaces the listing:
            // set it again until the page's own answer is in.
            const listing = { live: true, binds, conflicts: [], problems: [] };
            t.waitFor(() => {
                if (app.page.listing !== listing)
                    app.page.listing = listing;
                return !app.page.query.running && t.find(app.page, c => c.naturalWidth !== undefined && c.combos !== undefined).length === 4;
            }, () => {
                const caps = t.find(app.page, c => c.naturalWidth !== undefined && c.combos !== undefined);
                const bad = [];
                for (const c of caps) {
                    let row = c.parent;
                    while (row && row.isSettingsRow !== true)
                        row = row.parent;
                    const at = c.mapToItem(row, 0, 0).x;
                    const name = t.find(row, x => x.text === row.text && x.wrapMode !== undefined && x.font !== undefined)[0];
                    const nameEnd = name.mapToItem(row, 0, 0).x + name.width;
                    if (at + c.width > row.width + 0.5 || c.childrenRect.width > c.width + 0.5 || c.width > c.maxWidth + 0.5 || nameEnd > at || name.width < 100 || name.contentWidth > name.width + 0.5)
                        bad.push(row.text + ": keys " + Math.round(at) + "+" + Math.round(c.width) + " of " + Math.round(row.width) + ", name ends " + Math.round(nameEnd));
                }
                t.check("long names and many keys stay inside their row", caps.length === 4 && bad.length === 0, caps.length + " " + bad.join("; "));
                // Several keys: one per line, right-aligned, each whole on its line, "or" before the 2nd+.
                const many = caps.filter(c => c.combos.length > 1);
                const split = [];
                for (const c of many) {
                    const lines = t.find(c, x => x.objectName === "keyLine");
                    lines.forEach((l, i) => {
                        const or = t.find(l, x => x.text === "or" && x.visible).length > 0;
                        if (l.height > 40 || Math.abs(l.x + l.width - c.width) > 0.5 || or !== (i > 0))
                            split.push(c.Accessible.name + " line " + i + ": " + Math.round(l.x) + "+" + Math.round(l.width) + "x" + Math.round(l.height) + " of " + Math.round(c.width) + (or ? " or" : ""));
                    });
                    if (lines.length !== c.combos.length)
                        split.push(c.Accessible.name + ": " + lines.length + " lines");
                }
                t.check("several keys of one function: one per line, right-aligned, \"or\" in front", many.length === 2 && split.length === 0, many.length + " " + split.join("; "));
                // The smallest window: a key wider than the room breaks between its caps.
                const one = caps.find(c => c.combos.length === 1 && c.combos[0].length >= 3);
                if (one) {
                    one.maxWidth = 100;
                    one.forceLayouts(); // the headless window draws no frame to lay it out again
                }
                t.waitFor(() => !one || one.height > 40, () => {
                    t.check("a key wider than the room breaks between its caps", !!one && one.naturalWidth > 100 && one.width <= 100 && one.childrenRect.width <= 100.5 && one.height > 40, one ? Math.round(one.naturalWidth) + "/" + Math.round(one.childrenRect.width) + "x" + Math.round(one.height) : "none");
                    t.check("a command is named by its program", !!t.row("Run ghostty") && !!t.row("Unnamed keys"));
                    app.current = "driftDefaultApps";
                    t.defaultAppsShown();
                });
            });
        }
        function keysLua() {
            return t.readNow(Quickshell.env("DRIFT_HOME") + "/.config/drift/keys-settings.lua") || "";
        }

        // Default apps: drift-default-apps on the temp home, with one fake editor (Qqdrift Edit).
        function defaultAppsShown() {
            t.waitFor(() => ["Web browser", "Mail", "File manager", "Terminal", "System monitor", "Image viewer", "PDF viewer", "Video player", "Music player", "Text editor"].every(k => !!t.row(k)) && !!t.row("Text editor").description, () => {
                const kinds = ["Web browser", "Mail", "File manager", "Terminal", "System monitor", "Image viewer", "PDF viewer", "Video player", "Music player", "Text editor"];
                t.check("Default apps has a row per kind", kinds.every(k => !!t.row(k)), kinds.filter(k => !t.row(k)).join());
                t.check("an editor not chosen yet says so", t.row("Text editor")?.description.startsWith("Not chosen"), t.row("Text editor")?.description);
                t.row("Text editor").clicked(false);
                t.check("its row lists the apps that open text", !!t.row("Qqdrift Edit"));
                t.row("Qqdrift Edit")?.clicked(false);
                t.waitFor(() => t.row("Text editor")?.description === "Qqdrift Edit", () => {
                    t.check("picking one writes mimeapps.list", mimeapps.text().includes("[Default Applications]\ntext/plain=qqdriftedit.desktop;\n"), mimeapps.text());
                    t.check("and the row shows it", t.row("Text editor")?.description === "Qqdrift Edit" && !t.row("Qqdrift Edit"));
                    app.open("widgets");
                    t.check("the old Widgets page opens the Bar", app.current === "driftBar", app.current);
                    t.widgetsShown();
                });
            });
        }

        FileView {
            id: mimeapps
            path: Quickshell.env("HOME") + "/.config/mimeapps.list"
            blockLoading: true
            watchChanges: true
            onFileChanged: reload()
            printErrors: false
        }

        // Settings → Bar → Layout's chips and a widget page's switch: both write the bar's layout; a
        // widget put back on goes to its place.
        function chip(id) {
            return find(app.page, c => c.itemId === id && c.lifted !== undefined && !c.leaving)[0];
        }
        // The file as the watch last read it (reload() is answered a moment later).
        function bar() {
            return JSON.parse(follower.text()).driftBar ?? {};
        }
        // A drop-in problem on the Bar page: an error note "<folder>: <what is wrong>".
        function problemRow(id) {
            return find(app.page, c => c.isSettingsRow === true && c.kind === "error" && c.text.startsWith(id + ": "))[0];
        }
        function widgetsShown() {
            t.waitFor(() => !!t.chip("updateNews") && !!t.chip("agenda") && !!t.problemRow("broken") && !!t.problemRow("tray"), () => {
                t.check("Update News is on the bar (default layout), the drop-in below it", t.chip("updateNews").zone === "right" && t.chip("agenda").zone === "" && t.chip("agenda").name === "Example", t.chip("updateNews").zone);
                t.check("a folder that is no widget yet says why", t.problemRow("broken").text === "broken: No widget.json in it", t.problemRow("broken")?.text);
                t.check("a drop-in named like the bar's own tray is a problem, not a widget", t.problemRow("tray").text.startsWith("tray: Named like one of Drift's own widgets") && !app.entries.some(e => e.dropIn === "tray"), t.problemRow("tray")?.text);
                app.open("driftUpdateNews");
                t.check("a widget's page lights the Bar", app.navId === "driftBar");
                const head = t.pageSwitch();
                t.check("its page starts with its switch, on", !!head && head.visible && head.toggle.checked && head.description === "On the bar, right", head?.description);
                const writes = DriftSettings.writes;
                t.toggleOf(head).toggled(false);
                t.check("and the row says Off", t.pageSwitch().description === "Off");
                t.check("a widget switch is one write of settings.json", DriftSettings.writes === writes + 1, DriftSettings.writes - writes);
                // The store's writes reach the file a moment later.
                t.waitFor(() => !(t.bar().rightItems ?? ["updateNews"]).includes("updateNews"), () => {
                    t.check("switching it off takes it off the bar", Array.isArray(t.bar().rightItems) && !t.bar().rightItems.includes("updateNews"), JSON.stringify(t.bar()));
                    t.toggleOf(t.pageSwitch()).toggled(true);
                    app.open("driftBar");
                    t.waitFor(() => t.chip("agenda")?.zone === "", () => {
                        t.find(app.page, c => c.geo !== undefined && c.aim !== undefined)[0].activate("agenda");
                        t.waitFor(() => t.bar().rightItems.slice(-1)[0] === "agenda", () => {
                            t.check("switching it on puts it back first on the right", (t.bar().rightItems ?? [])[0] === "updateNews", JSON.stringify(t.bar()));
                            t.check("a drop-in put on goes to the end of its zone", (t.bar().rightItems ?? []).slice(-1)[0] === "agenda", JSON.stringify(t.bar()));
                            app.open("widget:agenda");
                            t.dropInShown();
                        });
                    });
                });
            });
        }
        // Runs fn once cond holds (checked every 100 ms), or after 20 s so the check after it fails.
        // A fixed wait flakes when other test runs load the machine; a pass returns as soon
        // as the condition holds.
        function waitFor(cond, fn) {
            const tm = Qt.createQmlObject("import QtQuick; Timer { interval: 100; repeat: true; running: true }", t);
            let left = 200;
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
        function dropInShown() {
            t.waitFor(() => app.page !== null && app.page.store === "widget:agenda" && !!t.find(app.page, c => c.key === "label")[0], () => {
                t.check("the drop-in's Settings.qml loads with its store id", app.page !== null && app.page.store === "widget:agenda" && app.pageError === "", app.pageError);
                const display = t.find(app, c => c.objectName === "displayCard")[0];
                t.check("a drop-in with \"display\": true gets the Display card", !!display && display.active && display.item?.store === "widget:agenda", display?.item?.store);
                const label = t.find(app.page, c => c.key === "label")[0];
                t.check("its row shows the default from widget.json", !!label && label.value === "Example", label?.value);
                if (label)
                    label.edited("Standup");
                t.waitFor(() => JSON.parse(follower.text())["widget:agenda"]?.label === "Standup", () => {
                    t.check("and saves under widget:agenda", JSON.parse(follower.text())["widget:agenda"]?.label === "Standup", follower.text().replace(/\s+/g, " "));
                });
                app.open("driftDock");
                const head = t.pageSwitch();
                t.check("an optional part's page starts with its switch, named like the part, no words while it is on", !!head && head.visible && t.toggleOf(head).checked === true && head.description === "", head?.description);
                t.toggleOf(head).toggled(false);
                t.partOff();
            });
        }
        // The switch at the top of the open page (PageSwitch.qml).
        function pageSwitch() {
            return t.find(app, c => c.isSettingsRow === true && c.toggle !== undefined && c.toggle !== null && c.visible && c.text === app.entry.name)[0];
        }
        // `drift parts off dock` runs for real against the temp home (DRIFT_HOME: no systemctl).
        function partOff() {
            t.waitFor(() => t.offList().includes("dock") && t.pageSwitch()?.toggle.checked === false && t.pageSwitch().enabled && t.pageSwitch().description.includes("Used by"), () => {
                offFile.reload();
                t.check("switching a part off runs drift parts off: the off list has it", offFile.text().split("\n").includes("dock"), offFile.text());
                const head = t.pageSwitch();
                t.check("the page says off and what that means, and who uses the part", !!head && head.description === app.entry.offNote.replace(/[.!?]?$/, ".") + " Used by Launcher, Notifications, On-Screen Display", head?.description);
                const nav = t.find(app.sidebar, c => c.entry?.id === "driftDock" && c.off !== undefined)[0];
                t.check("the sidebar says Off next to it", !!nav && nav.off === true);
                app.sidebar.setQuery("blur behind");
                const r = app.sidebar.results;
                t.check("search finds a line on a page", r.some(x => x.id === "driftBar" && x.hit === "Blur what is behind it"), JSON.stringify(r));
                app.sidebar.setQuery("widgets");
                t.check("search finds the bar by \"widgets\"", app.sidebar.results[0]?.id === "driftBar", JSON.stringify(app.sidebar.results));
                app.sidebar.setQuery("blur behind");
                t.hitsShown();
            });
        }
        // The results are on screen, not only in `results`: the row is visible, has height and is
        // not faded out by anything above it.
        function shownOnScreen(item) {
            for (let i = item; i && i !== app.sidebar; i = i.parent)
                if (!i.visible || i.opacity <= 0 || i.height <= 0)
                    return false;
            return true;
        }
        function hitsShown() {
            const row = () => t.find(app.sidebar, c => c.hint === "Blur what is behind it")[0];
            t.waitFor(() => !!row() && t.shownOnScreen(row()), () => {
                t.check("search results show in the sidebar while something is typed", !!row() && t.shownOnScreen(row()), row() ? "row found but hidden" : "no row");
                app.openResult(app.sidebar.results.find(x => x.id === "driftBar"));
                t.revealed();
            });
        }
        function revealed() {
            t.waitFor(() => app.current === "driftBar" && app.revealed !== null, () => {
                t.check("opening a search hit shows its page and rings the line", app.current === "driftBar" && app.revealed !== null && app.revealed.text === "Blur what is behind it", app.revealed?.title);
                t.revealHits([
                    // A row hidden until Format is Your own: its card, with a note on what shows it.
                    { query: "your own format", page: "Date", what: "a hidden row rings its card with a note on what shows it",
                      ok: () => app.revealed?.title === "Look" && app.revealNote === "Your own format: shown when Format is Your own",
                      got: () => app.revealed?.title + " | " + app.revealNote },
                    // The Behaviour card the app puts above a widget that folds.
                    { query: "expand on hover", page: "Disk Space", what: "a hit in the Behaviour card above a folding widget rings its row there",
                      ok: () => app.revealed?.text === "Show", got: () => app.revealed?.text, where: "display" },
                    // The kit's Show on row.
                    { query: "these monitors", page: "Dock", what: "a hit in the kit's Show on row rings that row",
                      ok: () => app.revealed?.text === "Monitors", got: () => app.revealed?.text }
                ], () => {
                    app.open("driftUpdates");
                    updatesShown.restart();
                });
            });
        }
        // Each hit: search, open the result on that page, wait for the ring, check it.
        function revealHits(hits, next) {
            if (hits.length === 0)
                return next();
            const h = hits[0];
            app.sidebar.setQuery(h.query);
            const r = app.sidebar.results.find(x => x.name === h.page);
            if (!r) {
                t.check("search \"" + h.query + "\" finds " + h.page + ": " + h.what, false, JSON.stringify(app.sidebar.results));
                return revealHits(hits.slice(1), next);
            }
            app.openResult(r);
            t.waitFor(() => app.current === r.id && h.ok(), () => {
                t.check("search \"" + h.query + "\" opens " + h.page + ": " + h.what, app.current === r.id && h.ok() && (!h.where || r.where === h.where), app.current + " " + r.where + " " + h.got());
                revealHits(hits.slice(1), next);
            });
        }

        // Settings → Updates: `drift update` on a sandbox checkout one commit behind its origin
        // (tests: update_sandbox), the real `drift deps --json`, a kept doctor verdict.
        function note(text) {
            return find(app.page, c => c.isSettingsRow === true && c.text === text)[0];
        }
        Timer {
            id: updatesShown
            interval: 100
            onTriggered: t.waitFor(() => app.page.info !== null && app.page.depsInfo !== null && !app.page.checker.running, () => {
                const p = app.page;
                const info = p.info ?? {};
                t.check("Drift: the version running and what it follows", info.branch === "main" && t.row("Up to date")?.description.startsWith("Drift " + info.version + "  ·  checked ") && t.row("The last update")?.description.startsWith("Branch main, following origin/main"), JSON.stringify(info).slice(0, 300));
                t.check("on open it compares with the last fetch: nothing new yet", info.behind === 0 && !info.refused, JSON.stringify(info).slice(0, 300));
                p.check(true);
                t.waitFor(() => !p.checker.running && p.info?.behind === 2, () => t.checked());
            })
        }
        function checked() {
            const p = app.page;
            const info = p.info ?? {};
            t.check("what's new: the pull request's title, not the commits inside it", t.row("Update available")?.description === "Drift " + info.version + " to " + info.targetVersion + "  ·  1 change" && !!t.note("Launcher search (#7)") && !t.note("launcher: search"), JSON.stringify(info.entries));
            t.check("what's new: the step by hand", !!t.note("By hand after the update: log out and in once (#7)"), JSON.stringify(info.manual));
            t.check("the steps wait under Advanced until asked for", !t.row("Restart what runs changed files"));
            t.row("What the update will do").clicked(false);
            const planned = ["Restart what runs changed files", "Health check"].map(x => t.row(x));
            t.check("the steps the update will run", planned.every(r => !!r) && planned[0].description === "Will run  ·  because of surfaces/launcher/Search.qml", planned.map(r => r?.description).join());
            t.check("the dependencies from drift deps", p.depsInfo.deps.length > 10 && t.row("Programs Drift needs")?.description === (p.missing.length ? p.missing.length + " of " + p.neededCount + " missing" : "All " + p.neededCount + " installed"), p.depsInfo.deps.length);
            t.check("health: the kept verdict in words", t.row("Health check")?.description.startsWith("1 failure, 1 warning  ·  checked ") && !!t.note("Fail: the bar is gone") && !!t.note("Warning: look at this"));
            t.check("Run check runs drift doctor --json", p.doctor.command.slice(1).join(" ") === "doctor --json");
            t.check("Update can be pressed", p.canUpdate);
            const root = t.named("rootCommands");
            t.check("no root step: no list", !root.visible && !!t.button("Update"));
            // The same answer with one: the list and the only button beside it.
            p.info = Object.assign({}, info, { root: ["sudo pacman -S --needed --noconfirm zz-pkg"] });
            t.check("a root step: its command is shown, with the button", root.visible && root.description === "sudo pacman -S --needed --noconfirm zz-pkg" && find(app.page, c => c.on === true && c.fits !== undefined && c.text === "Update" && c.visible).length === 1, root.description);
            p.info = info;
            p.startUpdate();
            t.waitFor(() => !p.updating && p.steps.length > 0 && p.info?.behind === 0 && !p.checker.running, () => {
                t.check("Update ran every step, in its own unit", p.steps.map(r => r.step + ":" + r.state).join() === "fetch:ok,pull:ok,restart:skipped,doctor:ok,manual:pending", JSON.stringify(p.steps));
                const calls = t.readNow(Quickshell.env("HOME") + "/calls.log");
                t.check("... through the new version's drift", calls.includes("systemd-run ") && calls.includes("drift-sandbox doctor -q") && !calls.includes("drift-sandbox reload"), calls);
                t.check("and the page then says up to date, with the steps it ran", !!t.row("Up to date") && !!t.row("The last update") && find(app.page, c => c.isSettingsRow === true && c.text === "Health check" && c.description === "Done").length === 1);
                t.testAndUpdate();
            });
        }

        // On a machine that tests main: new code the full test has not passed here is
        // tested first ("Test and update", `drift update --test`). A red test leaves the checkout
        // where it was and the page says why; a green one updates.
        FileView {
            id: dailyRecord
            path: Quickshell.env("HOME") + "/.local/state/drift/daily-test.json"
            blockWrites: true
            printErrors: false
        }
        Process {
            id: upstream
            property var then: null
            onExited: then?.()
        }
        function pushUpstream(branch, then) {
            // Named in full: a hook's GIT_DIR must not point this at the real repo.
            const box = Quickshell.env("HOME") + "/sandbox";
            upstream.command = ["git", "--git-dir=" + box + "/up/.git", "push", "-q", box + "/origin.git", branch + ":main"];
            upstream.then = then;
            upstream.running = true;
        }
        function button(text) {
            return find(app.page, c => c.on === true && c.fits !== undefined && c.text === text)[0];
        }
        function testAndUpdate() {
            const p = app.page;
            dailyRecord.setText(JSON.stringify({ tree: "0".repeat(40), passed: true, commit: "0".repeat(40), time: 1 }));
            t.pushUpstream("red", () => {
                p.check(true);
                t.waitFor(() => !p.checker.running && p.info?.behind > 0, () => {
                    t.check("untested new code: the button tests it first", p.info.untested && !!t.button("Test and update") && t.button("Test and update").enabled, JSON.stringify(p.info).slice(0, 300));
                    t.check("... and the page says it is untested", t.note("Not tested on this machine")?.visible === true);
                    p.startUpdate();
                    t.waitFor(() => !p.updating && !p.checker.running && p.steps.some(r => r.step === "test" && r.state === "failed") && (p.info?.testFailed ?? []).length > 0, () => {
                        t.check("a red test: the update stops, nothing pulled", p.steps.map(r => r.step + ":" + r.state).join() === "fetch:ok,test:failed" && p.info.behind > 0, JSON.stringify(p.steps));
                        t.check("... its row stays, with the word and the failing suite", t.row("Test the new version")?.description.startsWith("Failed  ·  unit  ·  "), t.row("Test the new version")?.description);
                        t.check("... the failing suites as the state", t.note("Tests failed: unit")?.visible === true);
                        t.check("... and it can be tried again", p.canUpdate && !!t.button("Test and update"));
                        t.pushUpstream("green", t.testedUpdate);
                    });
                });
            });
        }
        function testedUpdate() {
            const p = app.page;
            p.check(true);
            t.waitFor(() => !p.checker.running && p.info?.behind > 0 && (p.info?.testFailed ?? [""]).length === 0, () => {
                p.startUpdate();
                t.waitFor(() => !p.updating && !p.checker.running && p.info?.behind === 0 && p.steps.some(r => r.step === "test"), () => {
                    const states = p.steps.map(r => r.step + ":" + r.state);
                    t.check("a green test: tested, then updated", states.slice(0, 3).join() === "fetch:ok,test:ok,pull:ok" && states[states.length - 1] === "doctor:ok", states.join());
                    t.check("... and up to date", !!t.row("Up to date") && !t.note("Not tested on this machine")?.visible);
                    const calls = t.readNow(Quickshell.env("HOME") + "/calls.log");
                    t.check("... the full test in a clean copy, a red one notified", calls.includes("drift-sandbox test --force") && calls.includes("notify-send "), calls);
                    t.refusedCheck();
                });
            });
        }
        // A refused update (here: a local change) ends `drift update --check` with 1 but prints its
        // JSON: the page says why it can't update, not that drift update did not answer.
        function refusedCheck() {
            const p = app.page;
            t.writeNow(Quickshell.env("HOME") + "/sandbox/here/deps.json", "{\"deps\": [], \"sources\": {}, \"edited\": true}");
            p.check(false);
            t.waitFor(() => !p.checker.running && !!p.info?.refused, () => {
                t.check("a refused update shows why, not \"did not answer\"", !!p.info?.refused && p.checker.failure === "" && !!t.note("Can't update: " + p.info.refused), p.checker.failure + " | " + p.info?.refused);
                t.done();
            });
        }
        // drift parts off's list, read now (no watch: the test asks for it).
        function offList() {
            offFile.reload();
            return offFile.text().split("\n");
        }
        FileView {
            id: offFile
            path: Quickshell.env("HOME") + "/.config/drift/off"
            blockLoading: true
            printErrors: false
        }
        FileView {
            id: list
            path: Quickshell.env("HOME") + "/.config/drift/autostart"
            blockLoading: true
            watchChanges: true
            onFileChanged: reload()
            printErrors: false
        }

        FileView {
            id: writer
            path: DriftSettings.driftPath
            atomicWrites: true
            blockWrites: true
            printErrors: false
        }
        FileView {
            id: follower
            path: DriftSettings.driftPath
            blockLoading: true
            watchChanges: true
            onFileChanged: reload()
            printErrors: false
        }
        // Follows the file: a reload() right after another process's write can still read the old text.
        FileView {
            id: session
            path: DriftSession.path
            blockLoading: true
            watchChanges: true
            onFileChanged: reload()
            printErrors: false
        }
    }
}
