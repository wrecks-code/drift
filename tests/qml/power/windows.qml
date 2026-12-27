import QtQuick
import QtTest
import Quickshell
import Quickshell.Io

// Headless test of the power menu on three monitors with real keys and clicks: open,
// Escape, a click on another monitor, and a held action followed by Super+X during the exit
// animation and Escape, which must run nothing. `drift test` runs it offscreen with three screens
// named like a laptop's (DP-4, DP-9, DP-6), surfaces/power linked in next to it and the power
// suite's stand-ins (nothing powers off, it only lands in calls.log). StandInOverlay is kit's
// Overlay.qml itself with a plain window for its layer (testing.py: overlay_stand_in).
ShellRoot {
    id: shell

    readonly property alias menu: menu

    PowerState {
        id: menu
        unmapMs: 300
    }

    Variants {
        id: windows
        model: Quickshell.screens

        StandInOverlay {
            id: win
            owner: menu
            boxWidth: panel.implicitWidth
            boxHeight: panel.implicitHeight

            Card {
                id: panel
                // Not `menu: menu`: inside the Variants that names the panel's own property.
                menu: shell.menu
                anchors.fill: parent
                focusOnShow: win.active
            }
        }
    }

    TestCase {
        id: input
        name: "power-windows"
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
        function poweroffs() {
            log.reload();
            return log.text().split("\n").filter(l => l === "systemctl poweroff").length;
        }
        function up(what, name) {
            const w = win(name);
            t.check(what + ": shown on " + name, menu.shown && menu.screenName === name && w?.box.visible, windowsOn());
            t.check(what + ": a window only on " + name + "", windowsOn() === name && windows.instances.filter(x => x.box.visible).length === 1, windowsOn());
            t.check(what + ": the keyboard on " + name, w?.qw.active && w.qw.activeFocusItem !== null, w?.qw.activeFocusItem);
        }
        // STANDARDS → Behaviour's key table; the menu is one page.
        function keyTable() {
            const ids = menu.actions.map(a => a.id);
            // A row's key hint is the kit's Keycap, the Keys page's cap.
            const caps = [];
            const walk = item => {
                if (item?.objectName === "keycap" && item.visible)
                    caps.push(item.text);
                for (const c of item?.children ?? [])
                    walk(c);
            };
            walk(windows.instances.find(w => w.visible)?.box);
            t.check("each action's key hint is a Keycap", caps.length > 0 && caps.length >= menu.actions.filter(a => !!a.key).length, caps.join());
            const at = () => menu.current?.id ?? "";
            input.keyClick(Qt.Key_End);
            t.check("End: the last action", at() === ids[ids.length - 1], at());
            input.keyClick(Qt.Key_Tab);
            t.check("Tab on the last: round to the first", at() === ids[0], at());
            input.keyClick(Qt.Key_Down);
            t.check("Down: the next", at() === ids[1], at());
            input.keyClick(Qt.Key_Backtab, Qt.ShiftModifier);
            t.check("Shift+Tab: back", at() === ids[0], at());
            input.keyClick(Qt.Key_Up);
            t.check("Up on the first: round to the last", at() === ids[ids.length - 1], at());
            input.keyClick(Qt.Key_PageUp);
            t.check("Page Up: the first", at() === ids[0], at());
            input.keyClick(Qt.Key_PageDown);
            t.check("Page Down: the last", at() === ids[ids.length - 1], at());
            input.keyClick(Qt.Key_Home);
            t.check("Home: the first", at() === ids[0], at());
        }
        // What the steps wait for: the menu up on a monitor with the keyboard, or no window anywhere.
        function isUp(name) {
            return menu.shown && menu.screenName === name && t.win(name)?.box.visible && t.win(name)?.qw.active;
        }
        function isGone() {
            return windowsOn() === "" && !menu.mapped;
        }
        // A toggle that counts: the steps follow each other faster than the 200 ms debounce.
        function toggle(name) {
            menu.lastToggle = 0;
            menu.toggleOn(name);
        }
        function unmapped(what) {
            t.check(what + ": no window left on any monitor", windowsOn() === "" && !menu.mapped, windowsOn());
        }

        Component.onCompleted: run.steps([
            [() => Quickshell.screens.length === 3, () => t.toggle("DP-9")],
            [() => t.isUp("DP-9"), () => {
                    up("Super+X", "DP-9");
                    t.keyTable();
                    input.keyClick(Qt.Key_Escape);
                    t.check("Escape: the menu leaves", !menu.shown, windowsOn());
                }],
            [() => t.isGone(), () => {
                    unmapped("Escape");
                    t.toggle("DP-4");
                }],
            [() => t.isUp("DP-4"), () => {
                    up("on the left monitor", "DP-4");
                    // Hyprland hands the window holding the keyboard a press on another monitor, at
                    // a point outside it: here one right of DP-4's window, on DP-9.
                    input.mouseClick(t.win("DP-4").contentItem, t.win("DP-4").width + 40, 40);
                    t.check("a click on another monitor closes it", !menu.shown);
                }],
            [() => t.isGone(), () => {
                    unmapped("a click on another monitor");
                    t.toggle("DP-6");
                }],
            [() => t.isUp("DP-6"), () => {
                    up("on the right monitor", "DP-6");
                    input.keyPress(Qt.Key_P);
                }],
            // Held past holdMs: the menu leaves, power off waits for it. Caught as it starts to leave:
            // kit's real Overlay ends the exit animation with finish(), which runs power off.
            [() => menu.chosen !== null, () => {
                    input.keyRelease(Qt.Key_P);
                    t.check("held: the menu leaves with power off picked", !menu.shown && menu.chosen?.id === "poweroff", menu.chosen?.id);
                    t.toggle("DP-6");
                    t.check("Super+X while it leaves: back, power off dropped", menu.wanted && menu.chosen === null && menu.deferred === null);
                }],
            [() => t.isUp("DP-6"), () => {
                    up("back during the exit animation", "DP-6");
                    input.keyClick(Qt.Key_Escape);
                }],
            [() => t.isGone(), () => {
                    unmapped("Escape after Super+X during the exit");
                    t.check("… and nothing ran", t.poweroffs() === 0, t.poweroffs());
                    t.toggle("DP-9");
                }],
            [() => t.isUp("DP-9"), () => {
                    up("once more", "DP-9");
                    input.keyPress(Qt.Key_P);
                }],
            [() => menu.chosen !== null, () => input.keyRelease(Qt.Key_P)],
            [() => t.isGone() && t.poweroffs() >= 1, () => {
                    unmapped("power off");
                    t.check("held and left alone: powers off once the menu is gone", t.poweroffs() === 1, t.poweroffs());
                }]
        ])
    }
}
