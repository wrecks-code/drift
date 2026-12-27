import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"
import "kit/qs/power.js" as P
import "kit/qs/notify.js" as Notify
import "kit/qs/listkeys.js" as ListKeys

// The power menu's state without any window (tests load it as it is): open or not, the selection,
// the hold that confirms an action, and running it once the menu has left and given the keyboard
// back. Nothing but lock runs from a tap: the key or the mouse button has to stay down.
// A failed action says why in a notification. Log out first asks every window to close; what is
// still open after `askMs` is listed in the menu ("Wait" / "Log out anyway").
// While it runs it holds logind's power key inhibitor: the power key opens it (hypr/drift/binds.lua).
// On opening it asks logind what blocks an action (an update, a disc being written): the row says
// who, and a blocked action held to the end asks once "… anyway?" before it runs past the block.
// Open, close, the monitor and running the action once the menu has left: SurfaceState.
SurfaceState {
    id: root
    clickAppid: "driftpower"

    // The picked row, by id: the list can change while the menu is open.
    property string selected: ""
    // The action being held, what holds it (a Qt key, or `mouse`) and how far it is (0–1).
    property string pressing: ""
    property int holder: 0
    property real progress: 0
    // Held long enough, waiting for the key to come up (suspend).
    property string armed: ""
    // Let go too early: the foot says so for a moment.
    property bool tooShort: false
    // The action picked, run once the menu has left (opening again drops it).
    property var chosen: null
    // Run it without asking the windows first ("Log out anyway").
    property bool force: false
    // What logind blocks right now (power.js `blockers`), read on opening.
    property var blocked: ({})
    // A blocked action held to the end: the card asks "… anyway?" ("" = not asking).
    property string asking: ""
    // Run it past logind's inhibitors (the answer to that question).
    property bool anyway: false

    function blockedBy(id) {
        return P.blockedBy(action(id), blocked);
    }

    // Log out's windows: "" (nothing going on), "asking" (close requests sent, menu gone),
    // "list" (the menu shows `stillOpen`), "waiting" (the user chose Wait: menu gone, asked again).
    property string closing: ""
    property var closingAction: null
    property var stillOpen: []
    // How long the windows get before the list shows, and after Wait before it gives up.
    property int askMs: 5000
    property int waitMs: 60000

    readonly property int mouse: -1
    // What the machine can do, less what the user took out of the menu.
    readonly property var actions: {
        const kept = system.actions.filter(a => Config.actions.includes(a.id));
        return kept.length > 0 ? kept : system.actions;
    }

    function action(id) {
        return actions.find(a => a.id === id) ?? null;
    }
    readonly property var current: action(selected) ?? action(Config.conf.defaultAction) ?? actions[0] ?? null

    // Opened from closed or while leaving: a fresh menu. Opened again while log out waits for its
    // windows: show what is still open.
    onOpening: {
        if (dropList)
            stopClosing();
        dropList = false;
        if (closing === "asking" || closing === "waiting")
            closing = "list";
        cancel();
        chosen = null;
        tooShort = false;
        asking = "";
        anyway = false;
        selected = Config.conf.defaultAction;
        system.refresh();
        inhibitors.running = true;
    }

    // Opened with a row picked (the launcher sends Reboot, Power off, Log out here); open already:
    // the pick moves.
    function openWith(name, pick) {
        open(name);
        if (pick && action(pick))
            select(pick);
    }

    // Escape, a click outside: with the list showing, log out is off. The card keeps what it shows
    // (the list, the question) while it fades: the view resets once it has left, or on opening again.
    property bool dropList: false
    onLeaving: {
        cancel();
        if (closing === "list")
            leaveList();
    }
    // The list leaves: nothing looks at the windows any more, log out's state goes once it has left.
    function leaveList() {
        dropList = true;
        deadline.stop();
        look.stop();
    }
    onFinished: {
        asking = "";
        if (dropList)
            stopClosing();
        dropList = false;
    }

    function select(id) {
        if (id === selected || !action(id))
            return;
        cancel();
        tooShort = false;
        selected = id;
    }

    function move(by) {
        const n = actions.length;
        if (n > 0)
            select(actions[ListKeys.wrap(actions.indexOf(current), by, n)].id);
    }

    // A key or the mouse button went down on an action.
    function press(id, by) {
        const a = action(id);
        if (!a || !shown || pressing !== "" || armed !== "")
            return;
        selected = id;
        tooShort = false;
        if (a.instant) {
            run(a);
            return;
        }
        pressing = id;
        holder = by;
        hold.restart();
        fill.restart();
    }

    // … and came up again.
    function release(by) {
        if (by !== holder)
            return;
        if (armed !== "") {
            run(action(armed));
        } else if (pressing !== "") {
            cancel();
            tooShort = true;
            forget.restart();
        }
    }

    function cancel() {
        hold.stop();
        fill.stop();
        patience.stop();
        pressing = "";
        armed = "";
        progress = 0;
    }

    // A blocked action asks first; the answer is runAnyway().
    function run(a) {
        if (blockedBy(a.id).length > 0) {
            cancel();
            tooShort = false;
            asking = a.id;
            return;
        }
        leaveThenRun(a, false);
    }

    // The question's yes: run it past the block.
    function runAnyway() {
        const a = action(asking);
        if (!a)
            return;
        anyway = true;
        leaveThenRun(a, false);
    }

    // The question's no: back to the list.
    function stopAsking() {
        asking = "";
    }

    // The menu leaves, then `a` runs; `forced`: without asking the windows first.
    function leaveThenRun(a, forced) {
        force = forced;
        chosen = a;
        closeThen(() => root.go(a));
    }

    // The keyboard is released: now do it.
    function go(a) {
        chosen = null;
        const past = anyway;
        anyway = false;
        if (a.closeFirst && !force)
            startClosing(a);
        else
            execute(a, past);
        force = false;
    }

    // Runs the command and reads its answer: a refusal becomes a notification.
    function execute(a, past) {
        stopClosing();
        if (system.busy) {
            console.warn("power: an action is still running, " + a.id + " not started");
            return;
        }
        system.run(a, past);
    }

    // Log out: every window gets its close request, then Drift looks until none is left.
    function startClosing(a) {
        closingAction = a;
        stillOpen = [];
        closing = "asking";
        firstLook = true;
        clients.run();
        deadline.interval = askMs;
        deadline.restart();
    }

    function stopClosing() {
        closing = "";
        closingAction = null;
        stillOpen = [];
        firstLook = false;
        deadline.stop();
        look.stop();
    }

    // The list's "Wait": the menu goes, so the windows can ask about unsaved work; once the last
    // one is gone the session ends. After `waitMs` it gives up and says so.
    function waitForWindows() {
        if (closing !== "list")
            return;
        cancel();
        hide();
        closing = "waiting";
        deadline.interval = waitMs;
        deadline.restart();
        look.restart();
    }

    // The list's "Log out anyway".
    function closeAnyway() {
        if (closing !== "list")
            return;
        leaveList();
        leaveThenRun(closingAction, true);
    }

    property bool firstLook: false

    function looked(r) {
        if (closing === "")
            return;
        if (!r) {
            // hyprctl gave nothing readable: better the list than a session ended blind.
            if (firstLook) {
                firstLook = false;
                look.restart();
            }
            return;
        }
        const left = P.closeTargets(r.clients);
        if (firstLook) {
            firstLook = false;
            if (left.length > 0) {
                closer.command = P.closeCommand(left);
                closer.running = true;
                look.restart();
            }
        }
        if (left.length === 0) {
            const a = closingAction;
            if (shown) {
                // The list is showing: leave first, then end the session.
                leaveList();
                leaveThenRun(a, true);
            } else {
                execute(a);
            }
            return;
        }
        stillOpen = left;
    }

    PowerActions {
        id: system
    }

    // Who blocks what, asked once per opening (power.js).
    Process {
        id: inhibitors
        command: P.INHIBITORS
        stdout: StdioCollector {
            onStreamFinished: root.blocked = P.blockers(text)
        }
    }

    // The power key is the menu's while it runs (power.js).
    Process {
        id: powerKey
        running: true
        command: P.POWER_KEY_INHIBITOR
        onExited: code => {
            console.warn("power: the power key inhibitor ended (" + code + "), held again in 5 s");
            retake.restart();
        }
    }
    Timer {
        id: retake
        interval: 5000
        onTriggered: powerKey.running = true
    }

    HyprQuery {
        id: clients
        what: ["clients"]
        onDone: r => root.looked(r)
    }
    Process {
        id: closer
    }
    // Look again every half second while windows are closing.
    Timer {
        id: look
        interval: 500
        repeat: true
        onTriggered: clients.run()
    }
    Timer {
        id: deadline
        onTriggered: {
            if (root.closing === "asking") {
                // Time is up: the menu comes back on the same monitor with the list.
                if (root.stillOpen.length === 0)
                    root.stillOpen = [{ address: "", name: "A window" }];
                root.closing = "list";
                root.open(root.screenName);
            } else if (root.closing === "waiting") {
                const line = P.stillOpenLine(root.stillOpen);
                root.stopClosing();
                Quickshell.execDetached(Notify.args({ icon: "system-log-out", summary: "Log out stopped", body: "Still open: " + line }));
            }
        }
    }

    Timer {
        id: hold
        interval: Config.holdMs
        onTriggered: {
            const a = root.action(root.pressing);
            if (!a) {
                root.cancel();
            } else if (a.onRelease && root.holder !== root.mouse) {
                fill.stop();
                root.progress = 1;
                root.armed = a.id;
                root.pressing = "";
                patience.restart();
            } else {
                root.run(a);
            }
        }
    }
    // The bar that fills while holding; the timer above decides, not the animation.
    // motion-exempt: it shows how long to keep pressing, a status that "Reduce motion" must keep
    NumberAnimation {
        id: fill
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: Config.holdMs
    }
    // A key that never comes up is something lying on the keyboard: give up.
    Timer {
        id: patience
        interval: 5000
        onTriggered: root.cancel()
    }
    Timer {
        id: forget
        interval: 2000
        onTriggered: root.tooShort = false
    }
}
