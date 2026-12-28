import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import "kit"
import "kit/qs"

// Settings pages with only the keyboard, real key events from QtTest into the settings
// window offscreen: Tab reaches a control, the keys change it. Wallpaper: a picture of the two
// in $DRIFT_PICS; Night Light: both fixed times; Displays: the other monitor of the hyprctl
// stand-in, which the map follows. Run by `drift test settingskeys` in its temp home.
ShellRoot {
    FloatingWindow {
        id: win
        implicitWidth: 1500
        implicitHeight: 1100
        color: Ui.surface

        App {
            id: app
            anchors.fill: parent
        }
    }

    TestCase {
        id: input
        name: "keyboard"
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

        function find(item, pred, out) {
            out = out ?? [];
            for (const c of item.children ?? []) {
                if (pred(c))
                    out.push(c);
                find(c, pred, out);
            }
            return out;
        }
        function focused() {
            return app.Window.activeFocusItem;
        }
        // Tab until `target` has the focus; false if it never comes.
        function tabTo(target) {
            for (let i = 0; i < 200 && focused() !== target; i++)
                input.keyClick(Qt.Key_Tab);
            return focused() === target;
        }
        function stored(store, key) {
            return DriftSettings.store(store)[key];
        }

        Timer {
            running: true
            interval: 40000 * (Number(Quickshell.env("DRIFT_TEST_SLOWER")) || 1)
            onTriggered: {
                t.check("finished in time", false);
                run.done();
            }
        }
        // Each page's step waits for the controls it uses.
        function on(name) {
            return app.page ? find(app.page, c => c.objectName === name).length > 0 : false;
        }
        Component.onCompleted: run.steps([[() => app.entries.length >= 2, () => app.current = "driftWallpaper"],
            [() => on("wallpaperPictures") && (app.page.shown ?? "") !== "", wallpaper],
            [() => app.page.shown.endsWith("/" + wanted), wallpaperPicked],
            () => app.current = "driftNightLight",
            [() => on("night:start") && on("night:end"), nightLight],
            () => app.current = "driftDisplays",
            [() => app.page?.monitors?.length === 2 && find(app.page, c => c.clickable === true && c.modelData?.id_description !== undefined).length === 2, displays],
            [() => !!other && app.page.selected?.id_description === other.id_description, displaysPicked],
            () => app.current = "driftStyle",
            [() => !!stylePicker()?.sampleItem?.stage, styleKeys],
            [() => stylePicker().sampleItem.stage.style === "focus" && stylePicker().sampleItem.stage.resting, stylePointed],
            [() => stylePicker().sampleItem.stage.style === "fade" && stylePicker().sampleItem.stage.resting, styleLeft],
            () => app.current = "driftDock",
            [() => !!app.page && find(app.page, c => c.key === "iconSize" && c.nudge !== undefined).length > 0 && find(app.page, c => c.key === "hideMode" && c.options !== undefined).length > 0, valueKeys],
            resetRow,
            [() => resetParts().shown, resetHovered],
            [() => !resetParts().shown, resetLeft],
            [() => resetParts().shown, resetFocused],
            [() => stored("driftDock", "iconSize") === undefined || stored("driftDock", "iconSize") === app.page.defaults.iconSize, resetPressed],
            [() => !!app.texts.driftStyle && !!app.texts.driftBar, search],
            [() => app.current === "driftBar" && !!app.revealed, searchOpened],
            () => app.find("driftHypr", "gaps"),
            [() => app.current === "driftHypr" && !!app.revealed, () => t.check("find: `drift settings windows gaps` opens Windows with the gaps row ringed", /^Gaps/.test(app.revealed?.text ?? ""), app.revealed?.text)],
            [() => app.pageBar.flickable.contentHeight > app.pageBar.flickable.height + 120, linkAway],
            [() => app.current === "driftStyle" && !!app.page, linkBack],
            [() => app.current === "driftHypr" && Math.abs(app.pageBar.flickable.contentY - scrolledTo) < 2, backDone],
            () => {
                // The search test left its query: with it the list shows results, not the pages.
                app.sidebar.setQuery("");
                app.current = "driftBar";
            },
            [() => app.page?.store === "driftBar" && app.sections.length >= 3 && sectionRows().length === app.sections.length, sectionsShown],
            [() => app.sectionInView === 1 && !app.scrolling, sectionsDown],
            [() => app.sectionInView === 2 && !app.scrolling, sectionsScrolled],
            [() => app.current !== "driftBar", () => check("sections: Up from the top of a page goes to the page before it", app.current !== "driftBar", app.current)],
            () => app.current = "driftPerformanceMonitor",
            [() => app.page?.store === "driftPerformanceMonitor" && app.sections.length >= 2 && sectionRows().length === app.sections.length, () => check("sections: a widget's page shows its sections under the Bar", app.navId === "driftBar" && sectionRows().every((r, i) => r.text === app.sections[i].title), app.navId)],
            () => app.current = "driftClipboard",
            [() => app.page?.store === "driftClipboard", () => check("Related: a card of links that only repeat the side list (Appearance) is left out", !relatedCard(), app.sections.map(c => c.title).join())],
            () => app.current = "driftTime",
            [() => app.page?.store === "driftTime", () => check("Related: a card with links of its own stays", !!relatedCard(), app.sections.map(c => c.title).join())],
            () => app.open("driftSwitcher"),
            [() => app.page?.store === "driftSwitcher" && app.navId === "driftOverview" && app.sectionInView >= 0 && app.pageBar.flickable.contentY > 0 && !app.scrolling, hosted],
            () => app.current = "driftDock",
            [() => app.page?.store === "driftDock", resetPage],
            [() => {
                // Read anew: a file that was not there at the start is not watched.
                lastPage.reload();
                return lastPage.text().trim() === "driftDock";
            }, reopen],
            [() => second2.item?.current === "driftDock", reopened],
            () => app.current = "driftRegion",
            [() => app.page?.store === "driftRegion" && !!rowOf("latitude"), () => refused("driftRegion", "latitude", "abc", () => app.page.set("latitude", "52.5"))],
            () => app.current = "driftWallpaper",
            [() => app.page?.store === "driftWallpaper" && !!rowOf("rotateAt"), wallpaperFields],
            [() => !!rowOf("keepFolder")?.chooser?.visible, folderPicked],
            () => app.current = "driftLauncher",
            [() => app.page?.store === "driftLauncher" && !!rowOf("webEngineUrl"), () => refused("driftLauncher", "webEngineUrl", "https://example.org/?q=", null)]])

        // A small part's settings on another's page: its old id opens that page at its heading,
        // with its own switch, and its rows write its own store.
        function hosted() {
            check("hosted: the window switcher's id opens the Overview page at its section", app.sections[app.sectionInView]?.title === "Window Switcher", app.sections.map(s => s.title).join() + " " + app.sectionInView);
            check("hosted: the side list marks the page it is on", app.sidebarEntries.some(e => e.id === app.navId) && !app.sidebarEntries.some(e => e.id === "driftSwitcher"), app.navId);
            check("hosted: the part keeps its switch", find(app.pageSlot, c => c.objectName === "guestSwitch" && c.visible).length === 1);
            const row = find(app.page, c => c.key === "size" && c.edited !== undefined)[0];
            row?.edited("large");
            check("hosted: a row writes the part's own store", stored("driftSwitcher", "size") === "large", stored("driftSwitcher", "size"));
            app.pageSlot.reset();
            check("hosted: resetting the page resets both parts", (stored("driftSwitcher", "size") ?? "normal") === "normal", stored("driftSwitcher", "size"));
        }

        // The open page's sections in the side list.
        function sectionRows() {
            return find(app.sidebar, c => /^navSection-[0-9]+$/.test(c.objectName)).sort((a, b) => a.objectName.localeCompare(b.objectName, undefined, { numeric: true }));
        }
        function sectionsShown() {
            const rows = sectionRows();
            check("sections: Bar shows its sections under it in the side list", rows.length >= 3 && rows.every((r, i) => r.text === app.sections[i].title), rows.map(r => r.text).join());
            rows[1].picked();
        }
        function sectionsDown() {
            const view = app.pageBar.flickable;
            check("sections: a click scrolls the page to the section and marks it", view.contentY > 0 && sectionRows()[1].selected, view.contentY);
            // From the empty search field: its keys go on to the app's.
            app.sidebar.focusSearch();
            input.keyClick(Qt.Key_Down);
            check("sections: Down walks to the next section", app.sectionInView === 2, app.sectionInView);
        }
        function sectionsScrolled() {
            const view = app.pageBar.flickable;
            app.pickedSection = -1;
            view.contentY = app.sectionTop(1) - 1;
            check("sections: the marked section follows the scroll", app.sectionInView === 1 && sectionRows()[1].selected, app.sectionInView);
            view.contentY = 0;
            check("sections: at the top of the page none is marked", app.sectionInView === -1, app.sectionInView);
            app.sidebar.focusSearch();
            input.keyClick(Qt.Key_Up);
        }

        // The page's "Related" card while it shows, or null.
        function relatedCard() {
            return find(app.page, c => c.title === "Related" && c.collapsible !== undefined && c.visible)[0] ?? null;
        }

        // Fields check what is typed: a wrong value shows the error and is not stored.
        function rowOf(key) {
            return app.page ? find(app.page, c => c.key === key && c.check !== undefined)[0] ?? null : null;
        }
        function refused(store, key, bad, before) {
            if (before)
                before();
            const row = rowOf(key);
            const was = JSON.stringify(stored(store, key));
            row.edited(bad);
            check("fields: " + key + " \"" + bad + "\" shows the error, settings.json keeps " + was, row.error !== "" && JSON.stringify(stored(store, key)) === was, row.error + " / " + JSON.stringify(stored(store, key)));
        }
        function wallpaperFields() {
            refused("driftWallpaper", "rotateAt", "25:00", () => app.page.set("rotateAt", "06:00"));
            const row = rowOf("rotateAt");
            row.edited("07:30");
            check("fields: a good time is stored and the error goes", stored("driftWallpaper", "rotateAt") === "07:30" && row.error === "", stored("driftWallpaper", "rotateAt") + " " + row.error);
            const folder = rowOf("keepFolder");
            // In the folded Advanced card: the button is there, shown once the card opens.
            check("fields: the folder row has a Choose button", find(folder, c => c.objectName === "pickButton").length === 1 && folder.pickIcon === "folder_open");
            folder.choose();
        }
        function folderPicked() {
            const folder = rowOf("keepFolder");
            folder.chooser.selectedFolder = "file://" + Paths.home + "/Pictures/kept";
            folder.chooser.accept();
            check("fields: the picked folder is stored, home as ~", stored("driftWallpaper", "keepFolder") === "~/Pictures/kept", stored("driftWallpaper", "keepFolder"));
        }

        // Appearance's list beside a sample: keys pick, the pointer only shows, a click picks.
        function stylePicker() {
            return app.page ? find(app.page, c => c.key === "style" && c.shownOption !== undefined)[0] : undefined;
        }
        function styleEntry(value) {
            return find(stylePicker(), c => c.objectName === "entry" && c.option.value === value)[0];
        }
        function over(item, dx) {
            const p = item.mapToItem(app, item.width / 2 + dx, item.height / 2);
            input.mouseMove(app, p.x, p.y);
        }
        function styleKeys() {
            const list = styleEntry("pop").parent;
            check("style: Tab reaches the list", tabTo(list), focused());
            input.keyClick(Qt.Key_Down);
            check("style: Down picks the next one", stored("driftStyle", "style") === "focus" && stylePicker().selectedIndex === 3, stored("driftStyle", "style"));
        }
        function stylePointed() {
            check("style: a pick plays it once, then the stage rests", stylePicker().sampleItem.stage.resting);
            app.pageBar.flickable.contentY += stylePicker().mapToItem(app, 0, 0).y - 120;
            const fade = styleEntry("fade");
            over(fade, 0);
            check("style: a pointer that has not moved yet shows nothing", stylePicker().peek === -1, stylePicker().peek);
            over(fade, 6);
            check("style: pointing at one shows it, the pick stays", stylePicker().shownOption.value === "fade" && stored("driftStyle", "style") === "focus", stylePicker().shownOption.value);
        }
        function styleLeft() {
            check("style: the one pointed at played, the pick stays", stored("driftStyle", "style") === "focus", stored("driftStyle", "style"));
            input.mouseMove(app, 5, 5);
            check("style: away from the row the sample is the picked one again", stylePicker().peek === -1 && stylePicker().shownOption.value === "focus", stylePicker().peek);
            input.mouseClick(styleEntry("pop"));
            check("style: a click picks", stored("driftStyle", "style") === "pop", stored("driftStyle", "style"));
        }

        // History: a link, then Alt+Left goes back to the page and where it was scrolled.
        property real scrolledTo: 0
        function linkAway() {
            app.pageBar.flickable.contentY = 120;
            scrolledTo = app.pageBar.flickable.contentY;
            DriftNav.open("driftStyle");
        }
        function linkBack() {
            const arrow = find(app, c => c.objectName === "linkBack")[0];
            check("history: after a link a back arrow names the page it came from", arrow?.visible === true && arrow.text === "Windows", arrow?.visible + " " + arrow?.text);
            input.keyClick(Qt.Key_Left, Qt.AltModifier);
        }
        function backDone() {
            check("history: Alt+Left returns to the page and its scroll position", app.current === "driftHypr" && Math.abs(app.pageBar.flickable.contentY - scrolledTo) < 2, app.current + " " + app.pageBar.flickable.contentY);
            input.keyClick(Qt.Key_Right, Qt.AltModifier);
            check("history: Alt+Right goes forward again", app.current === "driftStyle", app.current);
            app.current = "driftDock";
        }

        // "Reset this page": shown while a key differs, every key back in one write.
        function resetPage() {
            const page = app.page;
            page.setMany({ iconSize: 100, hideMode: "never" });
            const button = find(app, c => c.objectName === "resetPage")[0];
            check("reset: \"Reset this page\" shows while a key differs", button?.visible === true && page.changedKeys.includes("iconSize") && page.changedKeys.includes("hideMode"), JSON.stringify(page.changedKeys));
            app.pageSlot.reset();
            const left = Object.keys(page.defaults).filter(k => stored("driftDock", k) !== undefined && String(stored("driftDock", k)) !== String(page.defaults[k]));
            check("reset: every key of the page is back at its default", left.length === 0 && page.changedKeys.length === 0, JSON.stringify(left));
            check("reset: the button goes", button?.visible === false);
        }

        // A changed row: a dot by the name; with the pointer or the keyboard on the row the
        // reset button takes its place, and nothing on the row moves.
        property var still: ""
        function resetParts() {
            const row = find(app.page, c => c.key === "iconSize" && c.nudge !== undefined)[0];
            const button = find(row, c => c.objectName === "rowReset")[0], mark = find(row, c => c.objectName === "changedMark")[0];
            const spots = find(row, c => c.width > 0 && c !== button && c.objectName !== "focusRing" && c.visible).filter(c => {
                for (let p = c; p && p !== row; p = p.parent)
                    if (p === button || p === mark)
                        return false;
                return c.text !== undefined;
            }).map(c => {
                const at = c.mapToItem(row, 0, 0);
                return [Math.round(at.x), Math.round(at.y), Math.round(c.width)].join(":");
            }).join(" ");
            return { row: row, button: button, mark: mark, shown: button.opacity === 1 && mark.opacity === 0, spots: row.height + " " + spots };
        }
        function resetRow() {
            app.page.set("iconSize", app.page.defaults.iconSize);
            const was = resetParts();
            check("reset: a row at its default has no dot and no button", !was.mark.visible && !was.button.visible);
            app.page.set("iconSize", app.page.defaults.iconSize + 12);
            app.sidebar.focusSearch();
            input.mouseMove(app, 2, 2);
            const p = resetParts();
            check("reset: a changed row shows the dot alone", p.mark.visible && p.mark.opacity === 1 && p.button.opacity === 0, p.mark.opacity + " " + p.button.opacity);
            check("reset: the change moves nothing", p.spots === was.spots, was.spots + " / " + p.spots);
            still = p.spots;
            app.pageBar.flickable.contentY = Math.max(0, p.row.mapToItem(app.pageBar.flickable.contentItem, 0, 0).y - 100);
            input.mouseMove(p.row, p.row.width / 2, p.row.height / 2);
        }
        function resetHovered() {
            const p = resetParts();
            check("reset: the pointer on the row shows the button in the dot's place, nothing moves", p.shown && p.spots === still, p.button.opacity + " " + still + " / " + p.spots);
            input.mouseMove(app, 2, 2);
        }
        function resetLeft() {
            const p = resetParts();
            check("reset: the pointer gone, the dot is back", !p.shown && p.mark.opacity === 1);
            check("reset: Tab reaches the button", tabTo(p.button), focused());
        }
        function resetFocused() {
            const p = resetParts();
            check("reset: with the keyboard on the row it shows, nothing moves", p.shown && p.spots === still, still + " / " + p.spots);
            input.keyClick(Qt.Key_Return);
        }
        function resetPressed() {
            check("reset: Enter puts the default back and the dot goes", !resetParts().mark.visible, stored("driftDock", "iconSize"));
        }

        // The page it was closed on: kept in the state folder, a new app opens on it.
        FileView {
            id: lastPage
            path: Paths.state + "/settings/last-page"
            printErrors: false
            blockLoading: true
        }
        Loader {
            id: second2
            active: false
            sourceComponent: App {
                reopenLast: true
            }
        }
        function reopen() {
            second2.active = true;
        }
        function reopened() {
            check("reopen: an app without a page named opens on the page it was closed on", second2.item.current === "driftDock", second2.item.current);
            second2.active = false;
        }

        // Search: "opacity" lists every row with the word, Down picks the second, Enter opens
        // it on its page with the row ringed; the field keeps the focus meanwhile.
        property var second: null
        function search() {
            app.sidebar.focusSearch();
            app.sidebar.setQuery("opacity");
            const r = app.sidebar.results;
            check("search: \"opacity\" lists every row with the word", JSON.stringify(r.map(x => x.hit)) === JSON.stringify(["Panel opacity", "Opacity", "Opacity when it slides in"]), JSON.stringify(r.map(x => x.id + ":" + x.hit)));
            input.keyClick(Qt.Key_Down);
            check("search: Down picks the second result", app.sidebar.picked === 1, app.sidebar.picked);
            input.keyClick(Qt.Key_End);
            input.keyClick(Qt.Key_Home);
            input.keyClick(Qt.Key_Down);
            check("search: End, Home, Down: the second again, the field keeps the focus", app.sidebar.picked === 1 && focused()?.toString().indexOf("TextInput") >= 0, app.sidebar.picked + " " + focused());
            second = r[1] ?? null;
            input.keyClick(Qt.Key_Return);
        }
        function searchOpened() {
            check("search: Enter opens the second result's page", app.current === second?.id, app.current);
            check("search: its row is ringed", app.revealed?.text === "Opacity", app.revealed?.text);
        }

        // Wallpaper: Tab to the pictures, an arrow to the other one, Enter shows it. (The run before
        // in the same home may have picked either picture.)
        property Item gallery: null
        property string wanted: ""
        function wallpaper() {
            gallery = find(app.page, c => c.objectName === "wallpaperPictures")[0] ?? null;
            check("wallpaper: the pictures take the focus with Tab", !!gallery && tabTo(gallery), focused());
            const ring = () => find(gallery, c => c.objectName === "focusRing" && c.visible).map(c => c.parent.parent.fileName);
            const shown = app.page.shown.replace(/.*\//, "");
            wanted = shown === "a.png" ? "b.png" : "a.png";
            check("wallpaper: the ring starts on the picture shown", JSON.stringify(ring()) === JSON.stringify([shown]), JSON.stringify(ring()) + " shown " + shown);
            input.keyClick(wanted === "a.png" ? Qt.Key_Left : Qt.Key_Right);
            check("wallpaper: an arrow moves the ring, nothing is picked yet", JSON.stringify(ring()) === JSON.stringify([wanted]) && app.page.shown.endsWith("/" + shown), JSON.stringify(ring()));
            input.keyClick(Qt.Key_Return);
        }
        function wallpaperPicked() {
            check("wallpaper: Enter picks it", app.page.shown.endsWith("/" + wanted), app.page.shown);
        }

        // Night Light, fixed times: Tab to each handle; Right twice moves "starts" 30 minutes later,
        // Page Down "ends" an hour earlier.
        function nightLight() {
            app.page.set("schedule", "fixed");
            const start = find(app.page, c => c.objectName === "night:start")[0];
            const end = find(app.page, c => c.objectName === "night:end")[0];
            const was = [stored("driftNightLight", "nightStart") ?? app.page.v("nightStart"), app.page.v("nightEnd")];
            const plus = (hm, m) => {
                const [h, mm] = hm.split(":").map(Number);
                const x = ((h * 60 + mm + m) % 1440 + 1440) % 1440;
                return String(Math.floor(x / 60)).padStart(2, "0") + ":" + String(x % 60).padStart(2, "0");
            };
            check("night light: Tab reaches \"Night starts\"", !!start && tabTo(start), focused());
            check("night light: its focus ring shows", find(start, c => c.objectName === "focusRing")[0]?.visible === true);
            input.keyClick(Qt.Key_Right);
            input.keyClick(Qt.Key_Right);
            check("night light: Right, Right: night starts 30 minutes later", stored("driftNightLight", "nightStart") === plus(was[0], 30), stored("driftNightLight", "nightStart") + " from " + was[0]);
            input.keyClick(Qt.Key_Tab);
            check("night light: Tab goes on to \"Night ends\"", focused() === end, focused());
            input.keyClick(Qt.Key_PageDown);
            check("night light: Page Down: night ends an hour earlier", stored("driftNightLight", "nightEnd") === plus(was[1], -60), stored("driftNightLight", "nightEnd") + " from " + was[1]);
        }

        // Dock: a segments row and a slider row take Home and End, the slider Up and Down too, and a
        // focused icon button shows its tooltip.
        function valueKeys() {
            const seg = find(app.page, c => c.key === "hideMode" && c.options !== undefined)[0];
            const group = seg ? find(seg, c => c.selectionChanged !== undefined && c.currentIndex !== undefined)[0] : null;
            check("dock: Tab reaches the segments", !!group && tabTo(group), focused());
            input.keyClick(Qt.Key_End);
            check("dock: End on segments goes to the last", stored("driftDock", "hideMode") === "never", stored("driftDock", "hideMode"));
            input.keyClick(Qt.Key_Home);
            check("dock: Home on segments goes to the first", stored("driftDock", "hideMode") === "smart", stored("driftDock", "hideMode"));
            const row = find(app.page, c => c.key === "iconSize" && c.nudge !== undefined)[0];
            const track = row ? find(row, c => c.Accessible.role === Accessible.Slider)[0] : null;
            check("dock: Tab reaches the slider", !!track && tabTo(track), focused());
            input.keyClick(Qt.Key_End);
            check("dock: End on a slider goes to its maximum", stored("driftDock", "iconSize") === 160, stored("driftDock", "iconSize"));
            input.keyClick(Qt.Key_Home);
            check("dock: Home goes to its minimum", stored("driftDock", "iconSize") === 48, stored("driftDock", "iconSize"));
            input.keyClick(Qt.Key_Up);
            check("dock: Up steps up while the slider has the focus", stored("driftDock", "iconSize") === 52, stored("driftDock", "iconSize"));
            input.keyClick(Qt.Key_Down);
            input.keyClick(Qt.Key_Down);
            check("dock: Down steps down (clamped at the minimum)", stored("driftDock", "iconSize") === 48, stored("driftDock", "iconSize"));
            const plus = find(row, c => c.text === "Increase")[0];
            check("dock: Tab reaches the icon button", !!plus && tabTo(plus), focused());
            let top = plus;
            while (top?.parent)
                top = top.parent;
            const tip = top ? find(top, c => c.owner === plus && c.shown !== undefined)[0] : null;
            check("dock: a focused icon button shows its tooltip", tip?.shown === true, plus?.activeFocus + " " + plus?.hovered + " " + !!tip + " " + focused());
        }

        // Displays: Tab to the row of the monitor not picked, Space picks it, the map follows.
        property var other: null
        function displays() {
            const page = app.page;
            check("displays: two monitors from the stand-in", page.monitors.length === 2, page.monitors.length);
            const rows = find(page, c => c.clickable === true && c.modelData?.id_description !== undefined && c.text !== undefined);
            const row = rows.find(r => r.index !== page.selectedIndex);
            other = row?.modelData ?? null;
            check("displays: Tab reaches the other monitor's row", !!row && tabTo(row), focused());
            input.keyClick(Qt.Key_Space);
        }
        function displaysPicked() {
            const page = app.page;
            const boxes = find(page, c => String(c.objectName).startsWith("arrange-"));
            check("displays: Space picks it", !!other && page.selected?.id_description === other.id_description, page.selected?.id_description);
            check("displays: the map shows it picked", boxes.length === 2 && boxes.filter(b => b.selected).map(b => b.modelData.id).join() === other?.id_description, boxes.filter(b => b.selected).map(b => b.modelData.id).join());
        }
    }
}
