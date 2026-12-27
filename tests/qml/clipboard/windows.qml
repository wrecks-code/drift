import QtQuick
import QtTest
import Quickshell
import Quickshell.Io

// Headless test of the clipboard picker on three monitors with real keys and clicks: open,
// Escape, a toggle, a click on another monitor, and Enter followed by Super+V during the exit
// animation and Escape, which must paste nothing. `drift test` runs it offscreen with three screens
// named like a laptop's (DP-4, DP-9, DP-6), surfaces/clipboard linked in next to it and the
// clipboard suite's stand-ins for cliphist, hyprctl and systemd-run (the paste only lands in
// calls.log). StandInOverlay is kit's Overlay.qml itself with a plain window
// for its layer (bin/drift_lib/testing.py: overlay_stand_in).
ShellRoot {
    id: shell

    readonly property alias picker: picker

    ClipboardState {
        id: picker
        unmapMs: 300
    }

    Variants {
        id: windows
        model: Quickshell.screens

        StandInOverlay {
            id: win
            owner: picker
            boxWidth: 1000
            boxHeight: 620
            readonly property alias panel: panel

            Card {
                id: panel
                // Not `picker: picker`: inside the Variants that names the panel's own property.
                picker: shell.picker
                anchors.fill: parent
                focusOnShow: win.active
            }
        }
    }

    TestCase {
        id: input
        name: "clipboard-windows"
        when: false
    }

    FileView {
        id: log
        path: Quickshell.env("HOME") + "/calls.log"
        blockAllReads: true
        printErrors: false
    }

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 8000
    }

    Item {
        id: t
        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        function win(name) {
            return windows.instances.find(w => w.modelData.name === name) ?? null;
        }
        function windowsOn() {
            return windows.instances.filter(w => w.visible).map(w => w.modelData.name).join(",");
        }
        function pastes() {
            log.reload();
            return log.text().split("\n").filter(l => l.includes("wl-copy")).length;
        }
        // The panel up on `name` with the search field's keyboard; nothing on the other two monitors.
        function up(what, name) {
            const w = win(name);
            t.check(what + ": shown on " + name, picker.shown && picker.screenName === name && w?.box.visible, windowsOn());
            t.check(what + ": a window only on " + name + "", windowsOn() === name && windows.instances.filter(x => x.box.visible).length === 1, windowsOn());
            t.check(what + ": the keyboard on " + name, w?.qw.active && w.qw.activeFocusItem !== null, w?.qw.activeFocusItem);
        }
        // STANDARDS → Behaviour's key table.
        function keyTable() {
            const n = picker.shownEntries.length;
            t.check("keys: entries to move through", n >= 3, n);
            picker.selected = 0;
            input.keyClick(Qt.Key_Tab);
            t.check("keys: Tab the next entry", picker.selected === 1, picker.selected);
            input.keyClick(Qt.Key_Down);
            t.check("keys: Down the next", picker.selected === 2, picker.selected);
            input.keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
            input.keyClick(Qt.Key_Up);
            t.check("keys: Shift+Tab and Up back", picker.selected === 0, picker.selected);
            input.keyClick(Qt.Key_Up);
            t.check("keys: Up on the first goes round to the last", picker.selected === n - 1, picker.selected);
            input.keyClick(Qt.Key_Home);
            t.check("keys: Home the first", picker.selected === 0, picker.selected);
            input.keyClick(Qt.Key_End);
            t.check("keys: End the last", picker.selected === n - 1, picker.selected);
            input.keyClick(Qt.Key_PageUp);
            t.check("keys: Page Up six back", picker.selected === Math.max(0, n - 7), picker.selected);
            input.keyClick(Qt.Key_PageDown);
            t.check("keys: Page Down six on", picker.selected === Math.min(n - 1, Math.max(0, n - 7) + 6), picker.selected);
            const kind = picker.kind;
            input.keyClick(Qt.Key_Tab, Qt.ControlModifier);
            t.check("keys: Ctrl+Tab the next filter", picker.kind !== kind, picker.kind);
            input.keyClick(Qt.Key_Backtab, Qt.ControlModifier | Qt.ShiftModifier);
            t.check("keys: Ctrl+Shift+Tab back", picker.kind === kind, picker.kind);
            picker.selected = 0;
        }
        // What the steps wait for: the panel up on a monitor with the keyboard, or no window anywhere.
        function isUp(name) {
            return picker.shown && picker.screenName === name && t.win(name)?.box.visible && t.win(name)?.qw.active;
        }
        // A toggle that counts: the steps follow each other faster than the 200 ms debounce.
        function toggle(name) {
            picker.lastToggle = 0;
            picker.toggleOn(name);
        }
        function isGone() {
            return windowsOn() === "" && !picker.mapped;
        }
        function unmapped(what) {
            t.check(what + ": no window left on any monitor", windowsOn() === "" && !picker.mapped, windowsOn());
        }

        Component.onCompleted: run.steps([
            [() => Quickshell.screens.length === 3, () => t.toggle("DP-9")],
            [() => t.isUp("DP-9"), () => {
                    up("Super+V", "DP-9");
                    t.keyTable();
                }],
            // Ctrl+P pins the picked entry (to the top), again unpins it; P alone is typed.
            [() => picker.history.state.ready, () => {
                    input.keyClick(Qt.Key_End);
                    const line = picker.current?.preview;
                    input.keyClick(Qt.Key_P, Qt.ControlModifier);
                    t.check("Ctrl+P: the entry pinned, first and picked, nothing typed", picker.history.pinned.length === 1 && picker.current?.pinned && picker.current.preview === line && picker.selected === 0 && picker.query === "", picker.history.pinned.length + " " + picker.selected + " " + JSON.stringify(picker.query));
                    input.keyClick(Qt.Key_P, Qt.ControlModifier);
                    t.check("Ctrl+P again: unpinned", picker.history.pinned.length === 0, picker.history.pinned.length);
                    picker.query = "no such entry";
                }],
            // With no entry Tab once moved the focus on to the filter chips, and then
            // neither typing nor Escape reached the panel.
            [() => picker.shownEntries.length === 0, () => {
                    const w = t.win("DP-9");
                    input.keyClick(Qt.Key_Tab);
                    t.check("no entry: Tab keeps the focus in the search", w.qw.activeFocusItem === w.panel.input, String(w.qw.activeFocusItem));
                    input.keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
                    t.check("no entry: Shift+Tab keeps the focus in the search", w.qw.activeFocusItem === w.panel.input, String(w.qw.activeFocusItem));
                    input.keyClick(Qt.Key_X);
                    t.check("no entry: after Tab typing lands in the search", picker.query === "no such entryx", picker.query);
                    input.keyClick(Qt.Key_Tab);
                    // Escape is the window's, wherever the focus went (a click on a chip takes it).
                    w.qw.contentItem.forceActiveFocus();
                    input.keyClick(Qt.Key_Escape);
                    t.check("Escape: the panel leaves, the focus away from the search too", !picker.shown, windowsOn());
                }],
            [() => t.isGone(), () => {
                    unmapped("Escape");
                    t.toggle("DP-4");
                }],
            [() => t.isUp("DP-4"), () => {
                    up("on the left monitor", "DP-4");
                    // Hyprland hands the window holding the keyboard a press on another monitor, at
                    // a point outside it: here one right of DP-4's window, on DP-6.
                    input.mouseClick(t.win("DP-4").contentItem, t.win("DP-4").width + 40, 40);
                    t.check("a click on another monitor closes it", !picker.shown);
                }],
            [() => t.isGone(), () => {
                    unmapped("a click on another monitor");
                    t.toggle("DP-6");
                }],
            [() => t.isUp("DP-6"), () => {
                    up("on the right monitor", "DP-6");
                    t.toggle("DP-6");
                    t.check("Super+V again: closes", !picker.shown);
                }],
            [() => t.isGone(), () => {
                    unmapped("Super+V again");
                    t.toggle("DP-4");
                    picker.toggleOn("DP-4");
                    t.check("a second toggle within 200 ms is the same key", picker.shown || picker.wanted);
                }],
            [() => t.isUp("DP-4"), () => {
                    up("after a doubled toggle", "DP-4");
                    t.check("the history is there to pick from", picker.current !== null, picker.history.entries.length);
                    input.keyClick(Qt.Key_Return);
                    t.check("Enter: the panel leaves, the paste waits for it", !picker.shown && typeof picker.deferred === "function");
                    // Super+V during the exit animation (kit's real Overlay ends it with finish(),
                    // No fixed time is sure to fall inside it), then Escape.
                    t.check("still leaving", picker.mapped && !picker.shown);
                    t.toggle("DP-4");
                    t.check("Super+V while it leaves: back, the paste dropped", picker.wanted && picker.deferred === null);
                }],
            [() => t.isUp("DP-4"), () => {
                    up("back during the exit animation", "DP-4");
                    input.keyClick(Qt.Key_Escape);
                }],
            [() => t.isGone(), () => {
                    unmapped("Escape after Super+V during the exit");
                    t.check("… and nothing was pasted", t.pastes() === 0, t.pastes());
                    t.toggle("DP-9");
                }],
            [() => t.isUp("DP-9"), () => {
                    up("once more", "DP-9");
                    input.keyClick(Qt.Key_Return);
                }],
            [() => t.isGone() && t.pastes() >= 1, () => {
                    unmapped("Enter");
                    t.check("Enter left alone: pastes once the panel is gone", t.pastes() === 1, t.pastes());
                    // `holding` (the launcher's launch animation): the unmap and the paste wait
                    // for it after the panel left; the guard does not.
                    picker.unmapMs = 1500;
                    t.toggle("DP-9");
                }],
            [() => t.isUp("DP-9"), () => {
                    up("held", "DP-9");
                    picker.holding = true;
                    input.keyClick(Qt.Key_Return);
                }],
            // kit's Overlay (the real file): its Appear calls finish() once the panel has left.
            // step-exempt: after the panel left, the window and the paste must still wait for `holding`
            [700, () => {
                    t.check("holding: the panel left, the window and the paste wait", picker.mapped && !picker.shown && typeof picker.deferred === "function" && t.pastes() === 1, t.pastes());
                    picker.holding = false;
                    unmapped("holding ended");
                }],
            [() => t.pastes() === 2, () => {
                    t.check("holding ended: pastes then", t.pastes() === 2, t.pastes());
                    t.toggle("DP-4");
                }],
            [() => t.isUp("DP-4"), () => {
                    up("held again", "DP-4");
                    picker.holding = true;
                    input.keyClick(Qt.Key_Escape);
                }],
            // step-exempt: held, the window must stay mapped after the panel left
            [700, () => {
                    t.check("held after Escape", picker.mapped && !picker.shown);
                }],
            [() => t.isGone(), () => {
                    unmapped("the guard, while still holding");
                    picker.holding = false;
                    t.check("… and nothing was pasted", t.pastes() === 2, t.pastes());
                }]
        ])
    }
}
