import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "kit"
import "kit/qs"

// Headless test of Settings → Bar → Layout with real pointer and key events (QtTest
// sends them to the window), never by calling the editor: chips dragged between the zones, off the
// bar and back on, the same with the page scrolling under the pointer, the cross, a click on a chip
// of either kind, and everything again by keyboard. The settings app in a window offscreen (DRIFT_WINDOW, "2560x1440"), a laptop's
// layout in the temp home; every step checks what ~/.config/drift/settings.json holds.
ShellRoot {
    FloatingWindow {
        id: win

        readonly property var size: (Quickshell.env("DRIFT_WINDOW") || "1100x860").split("x").map(Number)
        implicitWidth: size[0]
        implicitHeight: size[1]
        color: Ui.surface

        App {
            id: app
            anchors.fill: parent
        }
    }

    TestCase {
        id: input
        name: "layout"
        when: false
    }

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 15000
    }

    Item {
        id: t
        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        // Steps [wait ms, fn], each after the one before; a throw is a failure, the run goes on.

        function find(item, pred, out) {
            out = out ?? [];
            for (const c of item.children ?? []) {
                if (pred(c))
                    out.push(c);
                find(c, pred, out);
            }
            return out;
        }
        function readNow(path) {
            const v = Qt.createQmlObject('import Quickshell.Io; FileView { blockLoading: true; printErrors: false }', t);
            v.path = path;
            const s = v.text();
            v.destroy();
            return s;
        }
        function stored() {
            const bar = JSON.parse(readNow(DriftSettings.driftPath)).driftBar ?? {};
            // Arrays (the laptop's seed is the comma text of before): both read as text here.
            const text = v => Array.isArray(v) ? v.join() : v;
            return { left: text(bar.leftItems), center: text(bar.centerItems), right: text(bar.rightItems) };
        }

        property Item editor: null
        readonly property Item flick: editor ? editor.scroller() : null
        // The chip of an item: the `n`th of a mark.
        function chip(id, n) {
            return chips().filter(c => c.itemId === id)[n ?? 0] ?? null;
        }
        function chips() {
            return editor ? find(editor, c => c.lifted !== undefined && c.itemId !== undefined && !c.leaving) : [];
        }
        // A point of `item` in the window (the App fills it).
        function at(item, x, y) {
            return item.mapToItem(app, x, y);
        }
        // Scrolls the page so `item` (and `other`) are in view (setup, not under test).
        function show(item, other) {
            const top = it => it.mapToItem(flick.contentItem, 0, 0).y;
            const y = other ? (top(item) + top(other) + other.height) / 2 - flick.height / 2 : top(item) - flick.height / 3;
            flick.contentY = Math.max(flick.originY, Math.min(flick.originY + flick.contentHeight - flick.height, y));
        }
        function click(item, x, y) {
            const p = at(item, x ?? item.width / 2, y ?? item.height / 2);
            input.mouseClick(app, p.x, p.y);
        }
        function press(c) {
            const p = at(c, c.width / 2, c.height / 2);
            input.mousePress(app, p.x, p.y);
            return p;
        }
        function moveTo(from, to, steps) {
            for (let i = 1; i <= steps; i++)
                input.mouseMove(app, from.x + (to.x - from.x) * i / steps, from.y + (to.y - from.y) * i / steps);
        }
        // Drags a chip to a point of another (0..1 across it) and lets go.
        function drag(c, other, share) {
            const to = at(other, other.width * share, other.height / 2);
            moveTo(press(c), to, 12);
            return to;
        }
        // A key with Shift goes to the chip that has the focus.
        function key(k, shift) {
            input.keyClick(k, shift ? Qt.ShiftModifier : Qt.NoModifier);
        }
        function focused() {
            return chips().find(c => c.activeFocus)?.itemId ?? "";
        }

        // A laptop's layout, as the temp home stores it.
        readonly property var laptop: ({
                left: "windowTitle",
                center: "nextMeeting,separator,weatherMoon,time,date,separator,workTime,allDayEvents",
                right: "privacyIndicator,separator,networkTraffic,performanceMonitor,separator,tray,separator,notificationBell,quickSettings"
            })

        Timer {
            running: true
            interval: 50000 * (Number(Quickshell.env("DRIFT_TEST_SLOWER")) || 1)
            onTriggered: {
                t.check("finished in time", false);
                run.done();
            }
        }
        // What most steps wait for: the chips stand where the stored layout has them, at rest.
        function settled() {
            if (!editor || editor.dragging)
                return false;
            const s = stored();
            return ["left", "center", "right"].every(z => chips().filter(c => c.zone === z).sort((p, q) => p.from.index - q.from.index).map(c => c.itemId).join() === (s[z] ?? "")) && chips().every(c => Math.abs(c.x - c.spot.x) < 0.5 && Math.abs(c.y - c.spot.y) < 0.5 && c.opacity === 1);
        }
        // The parts arrive once parts/ is read.
        Component.onCompleted: run.steps([[() => app.entries.length >= 2, () => app.current = "driftBar"],
            [() => {
                editor = find(app.page, c => c.geo !== undefined && c.aim !== undefined)[0] ?? null;
                return settled();
            }, opened],
            [settled, dragToFirst], [settled, dragBack], [settled, dragOff], [settled, dragOn], [settled, markFromBelow], [settled, markGone],
            [settled, escapeDrag], [settled, longDrag],
            [() => Math.abs(flick.contentY - flick.originY) < 1, longDragEnds],
            [settled, clickAdds], [settled, crossTakesOff],
            [settled, arrows], [settled, keyMoves], [settled, keyZones], [settled, keyDelete], [settled, keyAdds], [settled, keyBack],
            [settled, keyMark], [settled, keyMarkGone],
            [settled, focusRings], hoverLayers, clickOpens,
            [() => app.current === "driftTime", () => check("a click on a chip opens the widget's page", app.current === "driftTime")]])

        function opened() {
            check("the Bar page has the picture of the bar", !!editor);
            check("a chip per item, in bar order, and the rest under it", ["left", "center", "right"].every(z => editor.layout[z].join() === laptop[z]) && !!chip("media") && chip("media").zone === "", JSON.stringify(editor.layout));
            const time = chip("time");
            check("Time stands on the picture's middle line, as its colon on the screen", editor.width < 700 || Math.abs(time.x + time.width / 2 - editor.width / 2) <= 1, [time.x + time.width / 2, editor.width / 2]);
            const over = chips().filter((c, i, all) => all.some(o => o !== c && c.x < o.x + o.width && o.x < c.x + c.width && c.y < o.y + o.height && o.y < c.y + c.height) || c.x < 0 || c.x + c.width > editor.width);
            check("no chip covers another or stands out of the card", over.length === 0, over.map(c => c.key).join());
        }

        // All-Day Events, the last in the centre, to the first place at the left.
        function dragToFirst() {
            const c = chip("allDayEvents");
            show(editor);
            const to = drag(c, chip("windowTitle"), 0.1);
            check("while dragged, the chip stays (dimmed) where it would land, a copy follows the pointer", c.visible && c.lifted && editor.dragging && editor.target?.zone === "left" && editor.target?.index === 0 && find(editor, x => x.objectName === "dragCopy")[0].visible, JSON.stringify(editor.target));
            check("... and the others have made room", chip("windowTitle").spot.x >= c.spot.x + c.spot.w, [chip("windowTitle").spot.x, c.spot.x]);
            check("nothing is written before it is let go", stored().left === laptop.left);
            input.mouseRelease(app, to.x, to.y);
            const s = stored();
            check("drag: All-Day Events is first at the left, gone from the centre", s.left === "allDayEvents,windowTitle" && s.center === "nextMeeting,separator,weatherMoon,time,date,separator,workTime" && !editor.dragging && app.current === "driftBar", JSON.stringify(s));
        }
        function dragBack() {
            const to = drag(chip("allDayEvents"), chip("workTime"), 0.9);
            input.mouseRelease(app, to.x, to.y);
            const s = stored();
            check("drag: and back to the end of the centre", s.left === "windowTitle" && s.center === laptop.center, JSON.stringify(s));
        }
        function dragOff() {
            const to = drag(chip("tray"), chip("media"), 0.5);
            check("held under the picture it is off the bar", editor.dragging && editor.target === null, JSON.stringify(editor.target));
            input.mouseRelease(app, to.x, to.y);
            const s = stored();
            check("drag: under the picture takes it off", s.right === laptop.right.replace("tray,", "") && chip("tray")?.zone === "", JSON.stringify(s));
        }
        function dragOn() {
            const to = drag(chip("tray"), chip("separator", 4), 0.1);
            input.mouseRelease(app, to.x, to.y);
            check("drag: from below into its old place", stored().right === laptop.right, JSON.stringify(stored()));
        }
        function markFromBelow() {
            const below = () => chips().find(c => c.key === "separator+");
            const to = drag(below(), chip("time"), 0.1);
            input.mouseRelease(app, to.x, to.y);
            check("drag: a separator from below, before Time; there is one more below", stored().center.includes("weatherMoon,separator,time") && !!below(), JSON.stringify(stored()));
        }
        function markGone() {
            const at = editor.layout.center.indexOf("time") - 1;
            const mine = chips().find(c => c.zone === "center" && c.from.index === at);
            const to = drag(mine, chip("media"), 0.5);
            input.mouseRelease(app, to.x, to.y);
            check("drag: and off again", stored().center === laptop.center, JSON.stringify(stored()));
        }
        function escapeDrag() {
            const to = drag(chip("date"), chip("windowTitle"), 0.1);
            key(Qt.Key_Escape);
            check("Escape while dragging puts it back and closes nothing", !editor.dragging && stored().center === laptop.center);
            input.mouseRelease(app, to.x, to.y);
            check("... letting go then does nothing", stored().center === laptop.center && app.current === "driftBar", app.current);
        }

        // Quick Settings, the last at the right, to the first place at the left, the page scrolled down:
        // the pointer waits at the page's top edge until the page has scrolled there.
        property point held
        function longDrag() {
            const c = chip("quickSettings");
            flick.contentY = Math.min(flick.contentHeight - flick.height, c.mapToItem(flick.contentItem, 0, 0).y - 8);
            const scrolled = flick.contentY - flick.originY > 1;
            const from = press(c);
            held = flick.mapToItem(app, flick.width / 2, 8);
            moveTo(from, held, 16);
            check("a drag to the page's edge scrolls it", scrolled && editor.dragging && editor.edgeSpeed < 0, [flick.contentY, editor.edgeSpeed]);
        }
        function longDragEnds() {
            const to = at(chip("windowTitle"), 8, 18);
            moveTo(held, to, 8);
            input.mouseRelease(app, to.x, to.y);
            const s = stored();
            check("long drag: Quick Settings first at the left", s.left === "quickSettings,windowTitle" && s.right === laptop.right.replace(",quickSettings", ""), JSON.stringify(s));
        }

        // Clicks: one below goes where it belongs, the cross takes one off.
        function clickAdds() {
            show(editor);
            click(chip("media"));
            const s = stored();
            check("a click on one below puts it where the default bar has it", s.right.startsWith("media,") && chip("media").zone === "right", JSON.stringify(s));
        }
        function crossTakesOff() {
            const c = chip("media");
            const p = at(c, c.width / 2, c.height / 2);
            input.mouseMove(app, p.x, p.y);
            const cross = find(c, x => x.name === "close" && x.visible)[0]?.parent;
            check("the cross shows with the pointer on the chip", !!cross);
            if (cross)
                click(cross);
            const s = stored();
            check("the cross takes it off", s.right === laptop.right.replace(",quickSettings", "") && app.current === "driftBar", JSON.stringify(s));
        }

        // The keyboard alone: Tab into the picture, arrows from chip to chip, Shift moves.
        function arrows() {
            app.sidebar.focusSearch();
            for (let i = 0; i < 40 && focused() === ""; i++)
                key(Qt.Key_Tab);
            check("Tab reaches the picture", focused() !== "", String(app.Window.activeFocusItem));
            key(Qt.Key_Home);
            check("Home: the bar's first chip", focused() === "quickSettings", focused());
            key(Qt.Key_Right);
            key(Qt.Key_Right);
            check("Right goes on into the next zone", focused() === "nextMeeting", focused());
            key(Qt.Key_End);
            check("End: the bar's last", focused() === "notificationBell", focused());
            key(Qt.Key_Tab);
            check("Tab leaves the picture for what is not on the bar", chips().find(c => c.activeFocus)?.zone === "", focused());
            key(Qt.Key_Backtab);
            check("... and back to the chip it was on", focused() === "notificationBell", focused());
            key(Qt.Key_Down);
            check("Down from the last line goes below it", chips().find(c => c.activeFocus)?.zone === "", focused());
            key(Qt.Key_Up);
            check("Up comes back", chips().find(c => c.activeFocus)?.zone === "right", focused());
            key(Qt.Key_Home);
            check("the arrows move no chip and leave the page alone", stored().left === "quickSettings,windowTitle" && app.current === "driftBar", app.current);
        }
        function keyMoves() {
            key(Qt.Key_Right, true);
            check("Shift + Right: one place on, with the focus", stored().left === "windowTitle,quickSettings" && focused() === "quickSettings", JSON.stringify(stored()));
            key(Qt.Key_Right, true);
            check("... and on into the centre", stored().center === "quickSettings," + laptop.center && focused() === "quickSettings", JSON.stringify(stored()));
        }
        function keyZones() {
            key(Qt.Key_Down, true);
            check("Shift + Down: to the next zone's start", stored().right.startsWith("quickSettings,") && stored().center === laptop.center, JSON.stringify(stored()));
            key(Qt.Key_Up, true);
            check("Shift + Up: to the end of the one before", stored().center === laptop.center + ",quickSettings", JSON.stringify(stored()));
        }
        function keyDelete() {
            key(Qt.Key_Delete);
            check("Delete takes it off, the focus goes on to a neighbour", stored().center === laptop.center && chip("quickSettings").zone === "" && focused() !== "" && focused() !== "quickSettings", focused());
        }
        function keyAdds() {
            for (let i = 0; i < 6 && chips().find(c => c.activeFocus)?.zone !== ""; i++)
                key(Qt.Key_Down);
            key(Qt.Key_Home);
            for (let i = 0; i < 20 && focused() !== "quickSettings"; i++)
                key(Qt.Key_Right);
            check("the arrows reach every widget below", focused() === "quickSettings", focused());
            key(Qt.Key_Return);
        }
        function keyBack() {
            check("Enter puts it back at the right end, with the focus", stored().right === laptop.right && focused() === "quickSettings", JSON.stringify(stored()) + focused());
            check("the layout is what it was", stored().left === laptop.left && stored().center === laptop.center);
        }
        function keyMark() {
            for (let i = 0; i < 6 && chips().find(c => c.activeFocus)?.zone !== ""; i++)
                key(Qt.Key_Down);
            key(Qt.Key_End);
            check("End below: the spacer", focused() === "spacer", focused());
            key(Qt.Key_Space);
        }
        function keyMarkGone() {
            check("a spacer goes after the chip the keyboard was on last", stored().right.endsWith("quickSettings,spacer") && focused() === "spacer", JSON.stringify(stored()) + focused());
            key(Qt.Key_Backspace);
            check("... and Backspace takes it off", stored().right === laptop.right, JSON.stringify(stored()));
        }
        function clickOpens() {
            show(editor);
            click(chip("separator"));
            check("a click on a separator opens nothing", app.current === "driftBar");
            click(chip("time"));
        }
        // Tab through the rest of the page: every kit control the focus lands on shows its
        // focus ring, and nothing else on the page shows one.
        function focusRings() {
            const rings = () => find(app, c => c.objectName === "focusRing" && c.visible);
            // The rings that show this item's focus (a segment group's are on its segments).
            const mine = f => find(f, c => c.objectName === "focusRing" && c.parent?.target === f);
            const seen = [], bad = [];
            for (let i = 0; i < 80; i++) {
                input.keyClick(Qt.Key_Tab);
                const f = app.Window.activeFocusItem;
                if (!f || seen.includes(f))
                    break;
                seen.push(f);
                const own = mine(f);
                const shown = rings();
                if (own.length > 0 && !(shown.length === 1 && own.includes(shown[0])))
                    bad.push((f.text || f.objectName || String(f)) + ": " + shown.length);
            }
            const ringed = seen.filter(f => mine(f).length > 0).length;
            check("Tab on the Bar page: each kit control shows the one focus ring (" + ringed + ")", bad.length === 0 && ringed >= 5, bad.join(", "));
        }
        // Hover is the one state layer everywhere on the page and in the sidebar, at once; an
        // IconButton is the same fill on itself. Each is scrolled into view first.
        function hoverLayers() {
            const inView = it => {
                const p = it.mapToItem(app, it.width / 2, it.height / 2);
                return it.parent?.visible && it.width > 0 && p.x > 0 && p.y > 0 && p.x < app.width && p.y < app.height;
            };
            // A row that is not clickable (a row of segments) has its layer but no hover.
            // (The chips have their own checks above: their area lies beside the layer, not under it.)
            const layer = c => c.parent?.bare === undefined && c.objectName !== "offZone" && c.tint !== undefined && c.level !== undefined && c.hovered !== undefined && c.parent?.clickable !== false;
            const iconButton = c => c.tipAlign !== undefined && c.onCard !== undefined;
            const all = find(app.page, c => (layer(c) || iconButton(c)) && c.parent?.visible && c.width > 0);
            const items = all.filter(layer).slice(0, 8).concat(all.filter(iconButton).slice(0, 6));
            // The item the pointer would reach at `p`: a button under another (an open row's strip) is skipped.
            const top = p => {
                let deep = app, next = null;
                while ((next = deep.childAt(deep.mapFromItem(app, p.x, p.y).x, deep.mapFromItem(app, p.x, p.y).y)))
                    deep = next;
                return deep;
            };
            const within = (it, owner) => {
                for (let i = it; i; i = i.parent)
                    if (i === owner)
                        return true;
                return false;
            };
            const bad = [];
            let tried = 0, icons = 0;
            for (const l of items) {
                show(l);
                const p = l.mapToItem(app, l.width / 2, l.height / 2);
                if (!inView(l) || !within(top(p), iconButton(l) ? l : l.parent))
                    continue;
                input.mouseMove(app, p.x, p.y);
                tried++;
                if (iconButton(l)) {
                    icons++;
                    if (!Qt.colorEqual(l.color, Colours.fill(l.on, false, true, l.onCard)))
                        bad.push((l.text || l.iconName) + ": " + l.color);
                    continue;
                }
                const want = l.selected ? Colours.selectedLevel + Colours.hoverLevel : Colours.hoverLevel;
                if (!l.visible || Math.abs(l.level - want) > 1e-6)
                    bad.push((l.parent.text || l.parent.objectName || String(l.parent)) + ": " + l.level);
            }
            // In the side list's view, not scrolled under the search field (the list follows the
            // marked section of the open page).
            const listTop = app.sidebar.scrollBar.mapToItem(app, 0, 0).y;
            const inList = it => {
                const y = it.mapToItem(app, 0, it.height / 2).y;
                return y > listTop && y < listTop + app.sidebar.scrollBar.height;
            };
            const entry = find(app, c => c.entry !== undefined && c.picked !== undefined && c.selected === false).filter(c => inView(c) && inList(c))[0];
            const p = entry.mapToItem(app, entry.width / 2, entry.height / 2);
            input.mouseMove(app, p.x, p.y);
            check("hover: page rows, tiles, segments and icon buttons show the hover layer at once (" + tried + ", " + icons + " icon buttons)", tried >= 5 && bad.length === 0, bad.join(", "));
            check("hover: a sidebar entry takes the same layer (Ui.fill)", Qt.colorEqual(entry.color, Colours.fill(false, false, true)), String(entry.color));
            const picked = find(app, c => c.entry !== undefined && c.picked !== undefined && c.selected === true)[0];
            check("selection: the sidebar's page is the selected layer, not a tonal role", Qt.colorEqual(picked.color, Colours.fill(true, false, false)), String(picked.color));
        }
    }
}
