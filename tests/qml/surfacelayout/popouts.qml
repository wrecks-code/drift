import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.bar
import "kit/qs"
import qs.notifications
import "parts/notificationBell/defaults.js" as BellD

// Headless layout check of every bar popout on real-shaped content: each built-in widget's
// popout in a PopoutCard as PopoutLayer shows it, offscreen, at the bar Size of settings.json;
// `drift test popoutlayout` (popoutlayout2x: QT_SCALE_FACTOR 2) runs it at Small, Normal and Large, on the
// fixture monitors (tests/fixtures/real: $DRIFT_FIXTURE_MONITORS through its hyprctl stand-in).
// The lists are filled from the fixtures: meetings and all-day events titled like real windows
// (window-titles.json); last the list behind the bell with notifications.json. The checks
// are tests/qml/surfacelayout/layout.js's, one per kind (LayoutCheck.qml). $DRIFT_POPOUTS names every
// widget with a popout (bin/drift_lib/testing.py `popout_widgets`): one that does not load fails the
// run. Quick Settings' pages are laid out after its tiles.
ShellRoot {
    FloatingWindow {
        id: win

        implicitWidth: 2560
        implicitHeight: 1400
        color: "black"

        BarStrip {
            id: strip
            width: 2560
            height: 56
            start: (cmd, name) => {}
        }

        PopoutCard {
            id: card
            x: 40
            y: 80
            height: implicitHeight
            maxHeight: 1280
        }
    }

    TestRun {
        id: run
        patience: 30000
    }

    Item {
        id: t

        readonly property string where: "size " + (Quickshell.env("DRIFT_LAYOUT_SIZE") || "?") + ", scale " + (Quickshell.env("QT_SCALE_FACTOR") || "1")

        FileView {
            id: titles
            path: Quickshell.env("DRIFT_FIXTURES") + "/window-titles.json"
            blockLoading: true
        }
        FileView {
            id: notifications
            path: Quickshell.env("DRIFT_FIXTURES") + "/notifications.json"
            blockLoading: true
        }
        LayoutCheck {
            id: check
            runner: run
            where: t.where
        }
        function slots() {
            return Array.from(strip.sections).reduce((all, z) => all.concat(Array.from(z.children).filter(c => c.slotId !== undefined)), []);
        }
        // The lists filled with real-shaped titles: one meeting now, others later; all-day events.
        function fill() {
            const names = JSON.parse(titles.text()).filter(s => s !== "");
            const now = Date.now(), iso = ms => new Date(ms).toISOString(), today = Qt.formatDate(new Date(), "yyyy-MM-dd");
            for (const s of slots()) {
                if (s.slotId === "nextMeeting")
                    s.pill.meetings.feed = names.slice(0, 4).map((n, i) => ({ summary: n, start: iso(now + (i - 1) * 1800000), end: iso(now + (i * 1800000) + 1200000), location: i === 1 ? "https://meet.example.org/" + "x".repeat(60) : names[(i + 4) % names.length] }));
                else if (s.slotId === "runningTasks")
                    s.pill.tasksData.tasks = names.slice(0, 5).map((n, i) => ({ id: "t" + i, title: n, state: ["waiting", "running", "running", "failed", "done"][i], since: now - i * 5400000, changed: now - i * 60000, chain: [] }));
                else if (s.slotId === "allDayEvents")
                    s.pill.days.feed = names.slice(0, 3).map(n => ({ allDay: true, summary: n, start: today, end: iso(now + 86400000).slice(0, 10) }));
            }
        }

        // Every widget with a popout, from the registry (testing.py `popout_widgets`).
        readonly property var expected: (Quickshell.env("DRIFT_POPOUTS") || "").split(",").filter(id => id !== "")
        // Quick Settings' own pages (Popout.qml `page`): both sides of the audio page, power, Wi-Fi, Bluetooth.
        readonly property var quickPages: ["output", "input", "power", "wifi", "bluetooth"]
        function missing() {
            return expected.filter(id => !slots().some(s => s.slotId === id && s.popout !== null));
        }
        property var popouts: []
        function open(s) {
            // As the bar does: this one lists its apps only while open.
            if (s.slotId === "performanceMonitor") {
                s.pill.popoutOpen = true;
                // This full bar has no room for it, and a dropped widget reads no processes.
                s.pill.loadData.running = true;
            }
            card.spec = { key: s.slotId, title: s.popoutTitle, width: s.popoutWidth, content: s.popout, actions: s.popoutActions };
        }
        function nextPopout() {
            const s = popouts.shift();
            if (!s) {
                fillList();
                return;
            }
            open(s);
            // Loaded and laid out: the content is there (some are empty here: no traffic, nothing in
            // use) and the card took its height.
            run.waitFor(() => card.content.item && card.content.item.width > 0 && Math.abs(card.height - card.implicitHeight) < 1, () => {
                Qt.callLater(() => {
                    check.measure(card, s.slotId);
                    rowsStay(s.slotId, () => s.slotId === "performanceMonitor" ? loadTabs(s, s.pill.loadData.tabs.slice(), false)
                        : s.slotId === "quickSettings" ? quickPage(quickPages.slice()) : nextPopout());
                });
            });
        }
        // The rows of every KeyedColumn in the open popout are there and stay, also those that
        // were there when it opened.
        function columns(item, out) {
            for (const c of item?.children ?? []) {
                if (c.rowItems)
                    out.push(c);
                columns(c, out);
            }
            return out;
        }
        function rowsIn(c) {
            return c._ready && Array.from(c.children).filter(r => r.item && !r.leaving).every(r => r.entered && (r.height > 0 || r.item.height === 0));
        }
        function rowsStay(what, then) {
            const all = () => columns(card, []);
            run.waitFor(() => all().every(rowsIn), () => {
                run.check("rows stay in place: " + what + " (" + t.where + ")", all().every(rowsIn), all().map(c => Array.from(c.children).filter(r => r.item).map(r => r.height).join()).join(" | "));
                then();
            }, 3000);
        }
        // Each page of Quick Settings in the same card, as its tiles' arrows open it; back to
        // the tiles at the end.
        function quickPage(pages) {
            const cc = card.content.item;
            const page = pages.shift();
            if (!page) {
                cc.page = "main";
                return run.waitFor(() => !cc.turning, () => {
                    run.check("Quick Settings back on its tiles, at rest (" + t.where + ")", cc.page === "main" && !cc.turning, [cc.settledPage, cc.turning]);
                    nextPopout();
                });
            }
            cc.page = page;
            run.waitFor(() => !cc.turning && cc.shownPage && cc.shownPage.width > 0 && Math.abs(card.height - card.implicitHeight) < 1 && check.settled(card), () => {
                run.check("Quick Settings opens its page " + page + " and comes to rest (" + t.where + ")", cc.page === page && !!cc.shownPage && !cc.turning, [cc.page, cc.settledPage, cc.turning]);
                check.measure(card, "quickSettings page " + page);
                quickPage(pages);
            });
        }
        // Performance Monitor with "Top app's icon" on: its processes are read before the popout
        // opens, so each tab has its apps at once, also when it opens again.
        function loadTabs(s, tabs, again) {
            const tab = tabs.shift();
            if (!tab) {
                if (again)
                    return nextPopout();
                card.spec = null;
                s.pill.popoutOpen = false;
                return run.waitFor(() => !card.content.item, () => {
                    open(s);
                    run.check("performance monitor, opened again: its apps are there from the start", columns(card, [])[0]?.live > 0);
                    loadTabs(s, s.pill.loadData.tabs.slice(), true);
                });
            }
            s.pill.loadData.tab = tab;
            run.waitFor(() => columns(card, [])[0]?.live > 0, () => {
                run.check("performance monitor lists apps: " + tab + (again ? ", opened again" : ""), columns(card, [])[0]?.live > 0);
                rowsStay("performance monitor, " + tab + (again ? ", opened again" : ""), () => loadTabs(s, tabs, again));
            }, 8000);
        }
        // The list behind the bell: 40 from one app, a body with line breaks and a link, no
        // summary, three long action labels (notifications.json), handed to NotifLink as the server would.
        function fillList() {
            const f = JSON.parse(notifications.text());
            const rows = [].concat(f.manyFromOne, f.body, f.noSummary, f.longActions).map((n, i) => ({
                        key: "n" + i,
                        time: Date.now() - i * 60000,
                        appName: n.app,
                        summary: n.summary,
                        body: n.body,
                        urgency: 1,
                        read: true,
                        actions: (n.actions ?? []).map((a, j) => ({ id: "a" + j, text: a }))
                    }));
            NotifLink.apply(JSON.stringify({ list: rows, unread: 0 }));
            card.spec = { key: "notifications", title: "Notifications", width: 420, content: centre, actions: NotifLink.listActions };
            run.waitFor(() => card.content.item && card.content.item.list?.count > 0 && Math.abs(card.height - card.implicitHeight) < 1, () => {
                Qt.callLater(() => {
                    run.check("the notification list is filled (" + t.where + ")", card.content.item?.list?.count > 0, card.content.item?.list?.count);
                    check.measure(card, "notification list");
                    finish();
                });
            });
        }
        Component {
            id: centre
            NotifCentre {
                strip: strip
                shownAtOnce: BellD.defaults.listShown
            }
        }
        function finish() {
            // Every popout, Quick Settings' pages and the list behind the bell.
            check.report(expected.length + quickPages.length + 1);
            run.done();
        }

        Component.onCompleted: run.waitFor(() => expected.length > 0 && missing().length === 0, () => {
            fill();
            // One of each (the laptop's layout has some of them already).
            popouts = slots().filter((s, i, all) => s.popout !== null && all.findIndex(o => o.slotId === s.slotId) === i);
            run.check("every widget with a popout is in the bar with its popout (" + t.where + ")", expected.length > 0 && missing().length === 0,
                      expected.length === 0 ? "DRIFT_POPOUTS is empty" : "missing: " + missing().join());
            nextPopout();
        })
    }
}
