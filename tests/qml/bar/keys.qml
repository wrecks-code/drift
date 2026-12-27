import QtQuick
import QtTest
import Quickshell
import qs
import qs.bar
import "kit/qs"

// Headless test of the popouts with the keyboard: real key events, offscreen. The popout
// blocks answer Enter and Space; then every built-in widget's popout in turn, in a card inside a
// focus scope as PopoutLayer has it: Tab goes round everything in it and reaches every button and
// row, and every click target sits on something Tab reaches. Only the focus moves through the
// popouts: nothing in them is pressed (their actions would reach the machine's own Wi-Fi and sound).
ShellRoot {
    FloatingWindow {
        id: win

        readonly property var qw: contentItem.Window.window

        implicitWidth: 2560
        implicitHeight: 1400
        color: "black"

        BarStrip {
            id: strip
            width: 2560
            height: 56
            start: (cmd, name) => {}
        }

        FocusScope {
            id: scope
            y: 80
            width: 2560
            height: 1300
            focus: true
            Keys.onEscapePressed: t.escaped++

            // Where a Tab round starts: the focus on nothing in the card, as when a popout opens.
            Item {
                id: start
                focus: true
            }

            PopoutCard {
                id: card
                x: 40
                height: implicitHeight
                maxHeight: 1280
            }

            // The blocks on their own, each with a counter.
            Column {
                x: 1200
                width: 400
                PillButton {
                    id: pill
                    property int n: 0
                    text: "Pill"
                    onClicked: n++
                }
                MenuRow {
                    id: menuRow
                    property int n: 0
                    text: "Row"
                    onClicked: n++
                }
                MenuRow {
                    id: subRow
                    property int n: 0
                    text: "More"
                    more: true
                    onClicked: n++
                }
                PopoutRow {
                    id: popRow
                    property int n: 0
                    name: "Popout row"
                    onClicked: n++
                    PopoutText {
                        text: "Popout row"
                    }
                    PillButton {
                        id: inRow
                        property int n: 0
                        x: 200
                        text: "Join"
                        onClicked: n++
                    }
                }
            }
        }

        TestCase {
            id: input
            name: "bar-keys"
            when: false
        }

        TestRun {
            id: run
            // Each step waits for its condition; past this it runs anyway, so its checks fail.
            patience: 15000
        }

        Item {
            id: t
            property int escaped: 0
            function check(name, ok, info) {
                run.check(name, ok, info);
            }

            function slots() {
                return Array.from(strip.sections).reduce((all, z) => all.concat(Array.from(z.children).filter(c => c.slotId !== undefined)), []);
            }
            function shown(item, root) {
                for (let i = item; i && i !== root; i = i.parent)
                    if (!i.visible || i.opacity === 0 || !i.enabled)
                        return false;
                return true;
            }
            function walk(item, fn) {
                for (const c of Array.from(item.children ?? [])) {
                    fn(c);
                    walk(c, fn);
                }
            }
            function focusable(item, root) {
                for (let i = item; i && i !== root.parent; i = i.parent)
                    if (i.activeFocusOnTab && i.enabled)
                        return i;
                return null;
            }
            function label(item) {
                return (item.text || item.name || item.objectName || String(item)).toString().slice(0, 40);
            }
            // What the keyboard must reach in `root`: every shown control of the kit (a PillButton,
            // MenuRow, PopoutRow: they have `tapped` or `activated`) and every shown, enabled
            // MouseArea that does something on a click.
            function targets(root) {
                const out = [];
                walk(root, c => {
                    if (!shown(c, root) || !c.enabled || c.clickable === false || c.separator === true)
                        return;
                    const control = typeof c.clicked === "function" && c.actionText === undefined;
                    const area = typeof c.pressAndHold === "function" && c.containsMouse !== undefined && c.width > 0;
                    if (control || area)
                        out.push(c);
                });
                return out;
            }
            // Tab from the scope round everything; the items it lands on, in order.
            function tabRound(max) {
                start.forceActiveFocus();
                const seen = [];
                for (let i = 0; i < max; i++) {
                    input.keyClick(Qt.Key_Tab);
                    const f = win.qw.activeFocusItem;
                    if (!f || seen.includes(f))
                        break;
                    seen.push(f);
                }
                return seen;
            }

            // The ring that shows this item's focus (not one of a button inside it).
            function ringOf(item) {
                let hit = null;
                walk(item, c => {
                    if (!hit && c.objectName === "focusRing" && c.parent?.target === item)
                        hit = c;
                });
                return hit;
            }
            function find(item, name) {
                let hit = null;
                walk(item, c => {
                    if (!hit && c.objectName === name)
                        hit = c;
                });
                return hit;
            }
            // The timer set and started with the keyboard alone.
            function keyboardOnly() {
                const s = slots().find(s => s.slotId === "time");
                card.spec = { key: "time", title: s.popoutTitle, width: s.popoutWidth, content: s.popout };
                run.queue.unshift([() => !!card.content.item && !!find(card.content.item, "timerReadout"), () => {
                        const p = card.content.item;
                        find(p, "timerReadout").forceActiveFocus(Qt.TabFocusReason);
                        input.keyClick(Qt.Key_Return);
                    }], [() => card.content.item.editing === "timer", () => {
                        const p = card.content.item;
                        t.check("timer: Enter on it opens the field with the keyboard in it", p.editing === "timer" && win.qw.activeFocusItem === find(p, "timerField").input, win.qw.activeFocusItem);
                        input.keyClick(Qt.Key_2);
                        input.keyClick(Qt.Key_Return);
                        t.check("timer: \"2\" and Enter start two minutes", p.ts === "running" && p.readoutText.startsWith("0"), [p.ts, p.readoutText]);
                        card.spec = null;
                    }]);
            }

            // What a popout's step waits for: its content there, the buttons and rows in it the same
            // for 300 ms (a list that fills from a service has filled). A fresh look per popout.
            function contentSteady() {
                let last = -1, since = 0;
                return () => {
                    const item = card.content.item;
                    if (!item)
                        return false;
                    const n = targets(item).length;
                    if (n !== last) {
                        last = n;
                        since = Date.now();
                        return false;
                    }
                    return Date.now() - since >= 300;
                };
            }
            Timer {
                running: true
                interval: 50000 * (Number(Quickshell.env("DRIFT_TEST_SLOWER")) || 1)
                onTriggered: {
                    t.check("finished in time", false);
                    run.done();
                }
            }

            property var popouts: []
            function nextPopout() {
                const s = popouts.shift();
                if (!s) {
                    keyboardOnly();
                    return;
                }
                card.spec = { key: s.slotId, title: s.popoutTitle, width: s.popoutWidth, content: s.popout, actions: s.popoutActions };
                run.queue.unshift([t.contentSteady(), () => {
                        const actions = Array.from(card.actionRow.children).filter(c => c.modelData !== undefined);
                        const want = targets(card.content.item ?? card).concat(actions);
                        const reached = tabRound(want.length * 3 + 20);
                        const missed = want.filter(w => {
                            const f = focusable(w, card);
                            return !f || !reached.includes(f);
                        });
                        t.check(s.slotId + ": Tab reaches every button and row in its popout (" + want.length + ")", missed.length === 0, missed.map(label).join(", "));
                        const unringed = actions.filter(a => {
                            a.forceActiveFocus(Qt.TabFocusReason);
                            return ringOf(a)?.visible !== true;
                        });
                        t.check(s.slotId + ": a focused heading action shows the focus ring", unringed.length === 0, unringed.map(label).join(", "));
                        // Every IconButton: Tab reaches it (above), focused it names itself in its tooltip.
                        const icons = want.filter(w => w.tipAlign !== undefined && w.showTip);
                        const untipped = icons.filter(b => {
                            b.forceActiveFocus(Qt.TabFocusReason);
                            let tip = null;
                            walk(b, c => {
                                if (c.objectName === "iconButtonTip")
                                    tip = c;
                            });
                            return !tip || !tip.shown || tip.text === "" || tip.text !== b.Accessible.name;
                        });
                        if (icons.length > 0)
                            t.check(s.slotId + ": a focused IconButton shows its name as a tooltip (" + icons.length + ")", untipped.length === 0, untipped.map(label).join(", "));
                        const before = t.escaped;
                        input.keyClick(Qt.Key_Escape);
                        t.check(s.slotId + ": Escape reaches the popout's scope from inside it", t.escaped === before + 1, win.qw.activeFocusItem);
                        t.nextPopout();
                    }]);
            }

            Component.onCompleted: run.steps([[() => win.qw.active, () => {
                        t.check("the window has the keyboard", win.qw.active, win.qw.active);
                        for (const [item, key] of [[pill, Qt.Key_Return], [pill, Qt.Key_Space], [menuRow, Qt.Key_Return], [subRow, Qt.Key_Right], [popRow, Qt.Key_Enter], [popRow, Qt.Key_Space]]) {
                            item.forceActiveFocus(Qt.TabFocusReason);
                            input.keyClick(key);
                        }
                        t.check("PillButton: Enter and Space press it", pill.n === 2, pill.n);
                        t.check("MenuRow: Enter chooses it", menuRow.n === 1, menuRow.n);
                        t.check("MenuRow: Right opens its submenu", subRow.n === 1, subRow.n);
                        t.check("PopoutRow: Enter and Space run it", popRow.n === 2, popRow.n);
                        const before = popRow.n;
                        const at = inRow.mapToItem(win.contentItem, inRow.width / 2, inRow.height / 2);
                        input.mouseClick(win.contentItem, at.x, at.y);
                        t.check("a button in a PopoutRow: a click presses the button, not the row too", inRow.n === 1 && popRow.n === before, inRow.n + "/" + (popRow.n - before));
                        // The focus is a ring, not the hover's fill.
                        const looks = [pill, menuRow, popRow].map(item => {
                            start.forceActiveFocus();
                            const fill = String(item.color ?? "");
                            item.forceActiveFocus(Qt.TabFocusReason);
                            return { ring: ringOf(item)?.visible === true, same: String(item.color ?? "") === fill };
                        });
                        t.check("PillButton, MenuRow, PopoutRow: the focus shows a ring and keeps the fill", looks.every(l => l.ring && l.same), JSON.stringify(looks));
                        menuRow.forceActiveFocus(Qt.TabFocusReason);
                        input.keyClick(Qt.Key_Down);
                        t.check("MenuRow: Down moves to the next row", subRow.activeFocus, win.qw.activeFocusItem);
                        input.keyClick(Qt.Key_Up);
                        t.check("MenuRow: Up moves back", menuRow.activeFocus, win.qw.activeFocusItem);
                        // Something in the lists: a meeting now and one later, an all-day event.
                        const now = Date.now(), iso = ms => new Date(ms).toISOString(), today = Qt.formatDate(new Date(), "yyyy-MM-dd");
                        for (const s of t.slots()) {
                            if (s.slotId === "nextMeeting")
                                s.pill.meetings.feed = [{ summary: "Weekly sync", start: iso(now - 600000), end: iso(now + 1200000), location: "https://meet.example.org/abc" }, { summary: "Review", start: iso(now + 3600000), end: iso(now + 5400000) }];
                            else if (s.slotId === "runningTasks")
                                s.pill.tasksData.tasks = [{ id: "a", title: "Nightly build", state: "waiting", since: now, changed: now, chain: [] }, { id: "b", title: "Photo export", state: "done", since: now, changed: now, chain: [] }];
                            else if (s.slotId === "allDayEvents")
                                s.pill.days.feed = [{ allDay: true, summary: "Holiday", start: today, end: iso(now + 86400000).slice(0, 10) }];
                        }
                        // The blocks out of the way of the popouts' Tab round.
                        pill.parent.destroy();
                        t.popouts = t.slots().filter(s => s.popout !== null);
                        t.check("every widget with a popout is in the bar", t.popouts.length >= 12, t.popouts.map(s => s.slotId).join());
                        t.nextPopout();
                    }]])
        }
    }
}
