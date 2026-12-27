import QtQuick
import Quickshell
import Quickshell.Io
import "common"

// Headless test: the power menu's state and card without its windows, with stand-ins for
// systemctl, systemd-run, hyprctl, busctl, notify-send, systemd-inhibit, hyprlock and drift-lock, so nothing suspends,
// reboots, logs out, closes a window, takes the power key or shows a notification.
// `drift test` links every file of surfaces/power in next to this one.
ShellRoot {
    TestRun {
        id: run
        // Each step waits for its condition (and the shell steps before it); past this it runs
        // anyway, so its checks fail.
        patience: 20000
    }

    Item {
        id: t

        readonly property string home: Quickshell.env("HOME")

        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        function done() {
            run.done();
        }

        width: 400
        height: 480

        PowerState {
            id: menu
        }

        Card {
            id: panel
            menu: menu
            width: implicitWidth
            height: implicitHeight
            focusOnShow: false
        }

        // Only the stand-ins may answer: checked before anything is pressed.
        Process {
            id: guard
            property string found: ""
            running: true
            // notify-send first becomes a stand-in too: the suite keeps the session's bus.
            command: ["sh", "-c", 'd=$(dirname "$(command -v systemctl)"); cp "$d/systemctl" "$d/notify-send"; mkdir -p "$HOME/clients"; '
                + "command -v systemctl; command -v systemd-run; command -v hyprctl; command -v notify-send; command -v systemd-inhibit; command -v busctl"]
            stdout: StdioCollector {
                onStreamFinished: guard.found = text.trim()
            }
        }

        FileView {
            id: log
            path: t.home + "/calls.log"
            printErrors: false
        }
        function lines() {
            log.reload();
            log.waitForJob();
            return log.text().split("\n").filter(l => l !== "");
        }
        // What was run so far: no inhibitor, no close requests, no notifications.
        function ran() {
            return lines().filter(l => !/^(systemd-inhibit|notify-send|hyprctl dispatch hl\.dsp\.window\.close)/.test(l)).join(" | ");
        }
        function notes() {
            return lines().filter(l => l.startsWith("notify-send "));
        }
        // What the test's own shell steps say they finished ($HOME/ready, a word per line).
        FileView {
            id: readyFile
            path: t.home + "/ready"
            printErrors: false
        }
        function ready(word) {
            readyFile.reload();
            readyFile.waitForJob();
            return readyFile.text().split("\n").includes(word);
        }
        function exits() {
            return ran().split(" | ").filter(l => l.endsWith("exit()")).length;
        }
        // The shell steps started so far have finished (each says so in $HOME/ready).
        function shDone() {
            return shWaiting === "" || ready(shWaiting);
        }
        function closes() {
            return lines().filter(l => l.startsWith("hyprctl dispatch hl.dsp.window.close")).length;
        }
        // A shell step, detached: it says in $HOME/ready when it has finished, and the next step
        // waits for that (a menu opened right after `rm canhibernate` still saw the file).
        property int shCount: 0
        property string shWaiting: ""
        function sh(script, ...args) {
            const word = "sh" + (++shCount);
            Quickshell.execDetached(["sh", "-c", script + '\necho ' + word + ' >> "$HOME/ready"', "sh", ...args]);
            shWaiting = word;
        }
        // Windows for the log out: [address, title, refuses to close].
        function windows(list) {
            sh('rm -f "$HOME"/clients/* "$HOME/refuse"; ' + list.map(w => `printf %s '${w[1]}' > "$HOME/clients/${w[0]}"; ` + (w[2] ? `echo ${w[0]} >> "$HOME/refuse"; ` : "")).join(""));
        }

        // drift · Power Menu as the settings app writes it (everything reads the file live).
        function setConf(conf) {
            sh('printf "%s" "$2" > "$1.tmp" && mv "$1.tmp" "$1"', home + "/.config/drift/settings.json", JSON.stringify({ "$version": 1, driftPower: conf }));
        }

        function ids() {
            return menu.actions.map(a => a.id).join();
        }
        function open() {
            menu.open("TEST-1");
        }
        // The window would call finish() once the menu has left.
        function leave() {
            if (!menu.shown)
                menu.finish();
        }

        Component.onCompleted: run.steps([[() => guard.found !== "", () => {
                        const paths = guard.found.split("\n");
                        if (paths.length !== 6 || !paths.every(p => p.startsWith(t.home + "/"))) {
                            t.check("stand-ins on PATH", false, guard.found);
                            t.done();
                        }
                        t.open();
                    }], [() => menu.shown, () => {
                        // The window types exist only on a Wayland connection: drift test's own headless sway.
                        const win = Qt.createComponent("Power.qml");
                        t.check("the surface with its window compiles", win.status === Component.Ready, win.errorString());
                        t.check("nothing held yet: no water in a row", panel.held === 0, panel.held);
                        t.check("actions without a locker", t.ids() === "reboot,logout,poweroff,suspend", t.ids());
                        t.check("open: on the monitor asked for, Power off picked", menu.mapped && menu.shown && menu.screenName === "TEST-1" && menu.current.id === "poweroff");
                        t.check("card: a row per action", panel.rows.count === 4, panel.rows.count);

                        for (const key of [Qt.Key_P, Qt.Key_X, Qt.Key_S, Qt.Key_R, Qt.Key_Return]) {
                            panel.keyDown(key, Qt.NoModifier, false);
                            menu.release(key);
                        }
                        t.check("a tap runs nothing and keeps the menu open", menu.shown && menu.chosen === null && menu.pressing === "");
                        t.check("a tap says to hold", panel.hint.startsWith("Too short"), panel.hint);

                        panel.keyDown(Qt.Key_X, Qt.MetaModifier, false);
                        panel.keyDown(Qt.Key_P, Qt.ControlModifier, false);
                        panel.keyDown(Qt.Key_P, Qt.NoModifier, true);
                        t.check("shortcuts with modifiers and key repeat start no hold", menu.pressing === "");

                        t.check("the tapped letter's row is picked", menu.current.id === "reboot", menu.current.id);
                        menu.select("poweroff");
                        panel.keyDown(Qt.Key_Down, Qt.NoModifier, false);
                        t.check("down: the next row", menu.current.id === "suspend", menu.current.id);
                        panel.keyDown(Qt.Key_Down, Qt.NoModifier, false);
                        t.check("down wraps", menu.current.id === "reboot", menu.current.id);

                        panel.keyDown(Qt.Key_P, Qt.NoModifier, false);
                        menu.release(Qt.Key_X);
                        t.check("another key's release leaves the hold", menu.pressing === "poweroff");
                        panel.keyDown(Qt.Key_Up, Qt.NoModifier, false);
                        t.check("moving away cancels the hold", menu.pressing === "");
                        menu.press("poweroff", menu.mouse);
                        panel.keyDown(Qt.Key_Escape, Qt.NoModifier, false);
                        t.check("Escape cancels and closes", !menu.shown && menu.pressing === "" && menu.chosen === null);
                        t.leave();
                    }], 
                    // step-exempt: nothing may have run by now
                    [500, () => {
                        t.check("nothing ran so far", t.ran() === "", t.ran());
                        // The launcher's Power off row: the menu opens with it picked, nothing runs.
                        menu.openWith("TEST-1", "reboot");
                    }], [() => menu.shown, () => {
                        t.check("open with a row picked (launcher): Reboot, not run", menu.shown && menu.current.id === "reboot" && menu.pressing === "" && menu.chosen === null);
                        menu.openWith("TEST-1", "logout");
                        t.check("a second pick while open moves the pick, keeps the menu", menu.shown && menu.current.id === "logout");
                        menu.openWith("TEST-1", "nonsense");
                        t.check("an unknown row leaves the pick", menu.current.id === "logout");
                        menu.close();
                        t.leave();
                    }], 
                    // step-exempt: the launcher's rows must run nothing in this time
                    [500, () => {
                        t.check("the launcher's rows ran nothing", t.ran() === "", t.ran());
                        t.open();
                    }], [() => menu.shown, () => {
                        panel.keyDown(Qt.Key_Return, Qt.NoModifier, false);
                        t.check("holding Enter: the picked action fills", menu.pressing === "poweroff" && panel.hint.startsWith("Keep holding"), panel.hint);
                    }], [() => !menu.shown && menu.chosen !== null, () => {
                        t.check("held long enough: the menu leaves first", !menu.shown && menu.chosen?.id === "poweroff" && t.ran() === "", t.ran());
                        t.leave();
                    }], [() => t.ran() !== "", () => {
                        t.check("… and then powers off", t.ran() === "systemctl poweroff", t.ran());
                        t.open();
                    }], [() => menu.shown, () => {
                        panel.keyDown(Qt.Key_S, Qt.NoModifier, false);
                    }], [() => menu.armed === "suspend", () => {
                        t.check("suspend by key waits for the release", menu.shown && menu.armed === "suspend" && panel.hint === "Release to suspend", panel.hint);
                        menu.release(Qt.Key_S);
                        t.leave();
                    }], [() => /systemctl suspend$/.test(t.ran()), () => {
                        t.check("released: suspends", t.ran().endsWith("| systemctl suspend"), t.ran());
                        t.open();
                    }], [() => menu.shown, () => {
                        menu.press("logout", menu.mouse);
                    }], [() => !menu.shown, () => {
                        t.leave();
                    }], [() => /hl\.dsp\.exit\(\)$/.test(t.ran()), () => {
                        t.check("holding the mouse on Log out ends the session", t.ran().endsWith("| hyprctl dispatch hl.dsp.exit()"), t.ran());
                        t.open();
                    }], [() => menu.shown, () => {
                        menu.press("reboot", menu.mouse);
                        menu.close();
                    }], [450, () => {
                        t.leave();
                    }], 
                    // step-exempt: the hold closed midway must run nothing in this time
                    [500, () => {
                        t.check("closing mid-hold runs nothing", t.ran().split(" | ").length === 3, t.ran());
                        // A locker on PATH, and drift-lock where `drift install` links it.
                        Quickshell.execDetached(["sh", "-c", "s=\"$(command -v systemctl)\"; cp \"$s\" \"$(dirname \"$s\")/drift-test-locker\" && cp \"$s\" \"$HOME/.local/bin/drift-lock\" && echo locker >> \"$HOME/ready\""]);
                    }], [() => t.ready("locker"), () => {
                        t.open();
                    }], [() => t.ids() === "reboot,logout,poweroff,lock,suspend", () => {
                        t.check("with a locker: Lock", t.ids() === "reboot,logout,poweroff,lock,suspend", t.ids());
                        panel.keyDown(Qt.Key_L, Qt.NoModifier, false);
                        t.check("lock needs no holding", !menu.shown && menu.chosen?.id === "lock");
                        t.leave();
                    }], [() => /\| drift-lock\s*$/.test(t.ran()), () => {
                        t.check("… and locks through drift-lock", /\| drift-lock\s*$/.test(t.ran()), t.ran());
                        // Logind says it can hibernate: the entry shows, and runs like Suspend (on the release).
                        t.sh('echo yes > "$HOME/canhibernate"');
                    }], [t.shDone, () => {
                        t.open();
                    }], [() => t.ids().endsWith(",hibernate"), () => {
                        t.check("CanHibernate yes: Hibernate is listed last", t.ids() === "reboot,logout,poweroff,lock,suspend,hibernate", t.ids());
                        panel.keyDown(Qt.Key_H, Qt.NoModifier, false);
                    }], [() => menu.armed === "hibernate", () => {
                        t.check("hibernate by key waits for the release", menu.shown && menu.armed === "hibernate" && panel.hint === "Release to hibernate", panel.hint);
                        menu.release(Qt.Key_H);
                        t.leave();
                    }], [() => /systemctl hibernate$/.test(t.ran()), () => {
                        t.check("released: hibernates", t.ran().endsWith("| systemctl hibernate"), t.ran());
                        t.sh('rm -f "$HOME/canhibernate"');
                    }], [t.shDone, () => {
                        t.open();
                    }], [() => t.ids() === "reboot,logout,poweroff,lock,suspend", () => {
                        t.check("CanHibernate no: Hibernate is gone again", t.ids() === "reboot,logout,poweroff,lock,suspend", t.ids());
                        menu.close();
                    }], [450, () => {
                        t.leave();
                        t.setConf({ actions: ["poweroff", "reboot"], defaultAction: "suspend" });
                    }], [() => t.shDone() && t.ids() === "reboot,poweroff", () => {
                        t.open();
                    }], [() => menu.shown, () => {
                        t.check("Actions shown: only those, in the menu's order", t.ids() === "reboot,poweroff", t.ids());
                        t.check("card: a row per shown action", panel.rows.count === 2, panel.rows.count);
                        t.check("a hidden default: the first shown one is picked", menu.current.id === "reboot", menu.current?.id);
                        panel.keyDown(Qt.Key_S, Qt.NoModifier, false);
                        t.check("a hidden action's letter does nothing", menu.pressing === "" && menu.armed === "", menu.pressing);
                        menu.close();
                        t.leave();
                        t.setConf({ actions: [] });
                    }], [() => t.shDone() && t.ids() === "reboot,logout,poweroff,lock,suspend", () => {
                        t.check("no actions at all: every one", t.ids() === "reboot,logout,poweroff,lock,suspend", t.ids());
                        t.check("the power key is the menu's while it runs", t.lines().includes("systemd-inhibit --what=handle-power-key --who=Drift --why=Drift's power menu handles the power key --mode=block sleep infinity"), t.lines().filter(l => l.startsWith("systemd-inhibit")));
                        // A running upgrade blocks power off: logind's answer, as systemctl writes it.
                        t.sh(`printf '%s\\n' 'Operation inhibited by "Software Updater" (PID 1234 "unattended-upgr", user root), reason is "Installing updates".' 'Please retry operation after closing inhibitors and logging out other users.' > "$HOME/fail-systemctl"`);
                    }], [t.shDone, () => {
                        t.open();
                    }], [() => menu.shown, () => {
                        panel.keyDown(Qt.Key_P, Qt.NoModifier, false);
                    }], [() => !menu.shown, () => {
                        t.leave();
                    }], [() => t.notes().length >= 1, () => {
                        const n = t.notes();
                        t.check("power off blocked: a notification names what blocks it", n.length === 1 && n[0].includes("Could not power off") && n[0].includes("Blocked by Software Updater (Installing updates)."), n);
                        t.sh(`echo 'Call to Reboot failed: Access denied' > "$HOME/fail-systemctl"`);
                    }], [t.shDone, () => {
                        t.open();
                    }], [() => menu.shown, () => {
                        menu.press("reboot", menu.mouse);
                    }], [() => !menu.shown, () => {
                        t.leave();
                    }], [() => t.notes().length >= 2, () => {
                        const n = t.notes();
                        t.check("reboot refused by polkit: says it is not allowed", n.length === 2 && n[1].includes("Could not reboot") && n[1].includes("Not allowed: the system's policy (polkit) refused it."), n[1]);
                        t.sh('rm -f "$HOME/fail-systemctl"');
                        // Log out with a terminal that closes and notes that ask about unsaved work.
                        t.windows([["0x1a", "Terminal", false], ["0x2b", "Notes - unsaved", true]]);
                        // Long enough for both close requests on a busy machine; the steps below
                        // wait for them and for the list, not for a time.
                        menu.askMs = 2500;
                    }], [t.shDone, () => {
                        t.open();
                    }], [() => menu.shown, () => {
                        menu.press("logout", menu.mouse);
                    }], [() => !menu.shown, () => {
                        t.leave();
                    }], [() => t.closes() === 2, () => {
                        t.check("log out: every window is asked to close, the session stays", menu.closing === "asking" && t.closes() === 2 && !t.ran().endsWith("hl.dsp.exit()") && !menu.shown, `${menu.closing} ${t.closes()} ${t.ran()}`);
                    }], [() => menu.shown && menu.closing === "list" && panel.listing, () => {
                        t.check("… a window still open after the wait: the menu lists it", menu.shown && panel.listing && menu.stillOpen.map(w => w.name).join() === "Notes - unsaved", menu.stillOpen.map(w => w.name));
                        t.check("… with Wait and Log out anyway, and no log out yet", panel.leftovers.visible && panel.hint.startsWith("W waits") && !t.ran().endsWith("hl.dsp.exit()"), panel.hint);
                        t.check("… the list's own height", panel.wantHeight === panel.leftovers.y + panel.leftovers.height + panel.footRoom, panel.wantHeight);
                        panel.keyDown(Qt.Key_P, Qt.NoModifier, false);
                        t.check("… the action letters do nothing there", menu.pressing === "");
                        panel.keyDown(Qt.Key_W, Qt.NoModifier, false);
                        t.check("Wait: the menu goes, log out keeps waiting", !menu.shown && menu.closing === "waiting");
                        t.leave();
                    }], 
                    // step-exempt: no log out may come while the notes are open
                    [600, () => {
                        t.check("… still no log out while the notes are open", !t.ran().endsWith("hl.dsp.exit()"), t.ran());
                        // The user saves and closes the notes.
                        t.sh('rm -f "$HOME/clients/0x2b"');
                    }], [() => t.shDone() && t.ran().endsWith("| hyprctl dispatch hl.dsp.exit()") && menu.closing === "", () => {
                        t.check("… the last window gone: logs out", t.ran().endsWith("| hyprctl dispatch hl.dsp.exit()") && menu.closing === "", t.ran());
                        t.windows([["0x3c", "Editor", true]]);
                        menu.askMs = 700;
                        menu.waitMs = 600;
                    }], [t.shDone, () => {
                        menu.go(menu.action("logout"));
                    }], [() => menu.shown && menu.closing === "list" && panel.listing, () => {
                        t.check("a refusing window again: listed", panel.listing, menu.closing);
                        menu.waitForWindows();
                        t.check("Wait: the card keeps the list while it fades", !menu.shown && panel.listing && menu.closing === "waiting", menu.closing);
                    }], [() => menu.closing === "" && (t.notes().slice(-1)[0] ?? "").includes("Log out stopped"), () => {
                        const n = t.notes();
                        t.check("Wait running out: log out stops and says why", menu.closing === "" && n[n.length - 1]?.includes("Log out stopped") && n[n.length - 1]?.includes("Still open: Editor") && t.ran().split(" | ").filter(l => l.endsWith("exit()")).length === 2, n[n.length - 1]);
                        menu.go(menu.action("logout"));
                    }], [() => menu.shown && menu.closing === "list" && panel.listing, () => {
                        panel.keyDown(Qt.Key_Escape, Qt.NoModifier, false);
                        t.check("Escape on the list: the card keeps the list while it fades", !menu.shown && panel.listing && panel.implicitHeight === panel.leftovers.y + panel.leftovers.height + panel.footRoom, menu.closing);
                        t.leave();
                        t.check("… once it has left, log out is off", menu.closing === "", menu.closing);
                    }], 
                    // step-exempt: no more log out may come in this time
                    [700, () => {
                        t.check("… and nothing more runs", t.ran().split(" | ").filter(l => l.endsWith("exit()")).length === 2, t.ran());
                        menu.go(menu.action("logout"));
                    }], [() => menu.shown && menu.closing === "list" && panel.listing, () => {
                        t.check("listed once more", panel.listing);
                        panel.keyDown(Qt.Key_X, Qt.NoModifier, false);
                        t.check("Log out anyway: the menu leaves first, with the list", !menu.shown && panel.listing && (panel.stillOpen?.length ?? -1) === 1 && t.ran().split(" | ").filter(l => l.endsWith("exit()")).length === 2, JSON.stringify(panel.view.kept));
                        t.leave();
                    }], [() => t.exits() === 3, () => {
                        t.check("… then logs out with the window still open", t.ran().split(" | ").filter(l => l.endsWith("exit()")).length === 3, t.ran());
                        // A window that takes its time: it goes while the list shows.
                        t.windows([["0x4d", "Slow app", true]]);
                    }], [t.shDone, () => {
                        menu.go(menu.action("logout"));
                    }], [() => menu.shown && menu.closing === "list" && panel.listing, () => {
                        t.check("listed", panel.listing);
                        t.sh('rm -f "$HOME/clients/0x4d"');
                    }], [() => t.shDone() && !menu.shown, () => {
                        t.check("gone while listed: the menu leaves, the list held", !menu.shown && panel.listing, menu.closing);
                        t.leave();
                        t.check("… and goes once it has left", menu.closing === "", menu.closing);
                    }], [() => t.exits() === 4, () => {
                        t.check("… then logs out", t.ran().split(" | ").filter(l => l.endsWith("exit()")).length === 4, t.ran());
                        // An update blocks shutdown; a delay lock and Drift's own lock do not count.
                        t.sh(`printf '%s' '{"type":"a(ssssuu)","data":[[["shutdown:sleep","Software Updater","Installing updates","block",0,12],["sleep","UPower","Pause device polling","delay",0,13],["handle-power-key","Drift","Drift handles the power key","block",1000,14]]]}' > "$HOME/inhibitors"`);
                    }], [t.shDone, () => {
                        t.open();
                    }], [() => menu.shown && menu.blockedBy("poweroff").length > 0, () => {
                        t.check("blockers read on opening", JSON.stringify(menu.blockedBy("poweroff")) === '["Software Updater (Installing updates)"]' && menu.blockedBy("reboot").length === 1, JSON.stringify(menu.blocked));
                        t.check("… sleep only by a block lock, never by Drift's own or a delay", JSON.stringify(menu.blockedBy("suspend")) === '["Software Updater (Installing updates)"]' && menu.blockedBy("logout").length === 0, JSON.stringify(menu.blocked));
                        panel.keyDown(Qt.Key_P, Qt.NoModifier, false);
                    }], [() => menu.asking === "poweroff", () => {
                        menu.release(Qt.Key_P);
                        t.check("a blocked action held to the end asks instead of running", menu.shown && menu.asking === "poweroff" && panel.question.visible && !t.ran().endsWith("systemctl poweroff --check-inhibitors=no"), menu.asking);
                        t.check("… with who blocks it, and its own height", panel.hint.startsWith("A: power off anyway") && panel.wantHeight === panel.question.y + panel.question.height + panel.footRoom, panel.hint);
                        panel.keyDown(Qt.Key_R, Qt.NoModifier, false);
                        t.check("… the action letters do nothing there", menu.pressing === "" && menu.asking === "poweroff");
                        menu.stopAsking();
                        t.check("Cancel: back to the list", menu.shown && menu.asking === "" && !panel.askingFor && panel.rows.count > 0);
                        panel.keyDown(Qt.Key_P, Qt.NoModifier, false);
                    }], [() => menu.asking === "poweroff" && panel.question.visible && panel.implicitHeight === panel.question.y + panel.question.height + panel.footRoom, () => {}],
                    // A key is never pressed in the same pass of the event loop as the hold's end
                    // (Held, kit/qs/Held.qml, takes the two as one change): the next pass.
                    [() => true, () => {
                        menu.release(Qt.Key_P);
                        panel.keyDown(Qt.Key_A, Qt.NoModifier, false);
                        const h = panel.implicitHeight;
                        t.check("A: the menu leaves first, the question held with its height", !menu.shown && panel.question.visible && h === panel.question.y + panel.question.height + panel.footRoom, menu.asking);
                        t.leave();
                        t.check("… the question goes once it has left", menu.asking === "", menu.asking);
                    }], [() => t.ran().endsWith("| systemctl poweroff --check-inhibitors=no"), () => {
                        t.check("… then powers off past the block", t.ran().endsWith("| systemctl poweroff --check-inhibitors=no"), t.ran());
                        t.sh('rm -f "$HOME/inhibitors"');
                    }], [t.shDone, () => {
                        t.open();
                    }], [() => menu.shown && menu.blockedBy("poweroff").length === 0, () => {
                        t.check("nothing blocks: no line under a row", menu.blockedBy("poweroff").length === 0, JSON.stringify(menu.blocked));
                        panel.keyDown(Qt.Key_P, Qt.NoModifier, false);
                    }], [() => !menu.shown, () => {
                        t.leave();
                    }], [() => t.ran().endsWith("| systemctl poweroff"), () => {
                        t.check("… and power off runs as before", t.ran().endsWith("| systemctl poweroff"), t.ran());
                        menu.screenNames = ["TEST-1", "TEST-2"];
                        t.open();
                    }], [() => menu.shown, () => {
                        menu.screenNames = ["TEST-2"];
                    }], [() => !menu.mapped, () => {
                        t.check("its monitor gone: the menu closes at once, no window left to come back with it", !menu.mapped && !menu.shown && !menu.wanted, [menu.mapped, menu.shown, menu.wanted]);
                    }]])
    }
}
