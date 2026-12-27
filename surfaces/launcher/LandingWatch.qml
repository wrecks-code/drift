import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"
import "landing.js" as Landing
import "kit/qs/hypr.js" as Hypr

// drift · Landing, the watcher: brings the launcher up on a workspace without windows. Shown when
// the focused monitor switches to an empty workspace and stays there for a moment (SUPER+wheel
// scrolls through empty ones on the way). Not when only the focus moved to another monitor, not
// right after a window closed (drift · Workspaces sends you back to the default workspace then;
// Config.landingConf.afterClose), not after the launcher's own jump to an empty workspace. Decisions live in
// landing.js (unit-tested); the launcher (`l`) holds what Landing shows.
Scope {
    id: watch

    required property var l
    property double suppressUntil: 0
    property double lastWindowClose: 0
    // Monitor name -> { ws: shown workspace id, empty } at the last check; null until the first.
    property var lastActive: null
    // What last took a window away: "move" (to another screen or workspace) or "close".
    property string landingCause: ""
    // The pointer: the monitor it is on (Hyprland's focusedmon), the one the dwell looks at,
    // whether the Landing up now came from it, and the monitor Landing was closed on while the
    // pointer has not left it since (Escape keeps it away until the pointer comes back).
    property string pointerOn: ""
    property string pointerTarget: ""
    property bool byPointer: false
    property string dismissedOn: ""
    // Monitor name -> workspace ids it showed, latest first (Landing.remember).
    property var recentWs: ({})

    function landingOpen(st) {
        if (!st)
            return;
        // Still fading out of the last one: look again once it is gone.
        if (l.mapped && !l.shown) {
            landingDwell.restart();
            return;
        }
        const prev = lastActive;
        const now = Landing.snapshot(st);
        lastActive = now;
        recentWs = Landing.remember(recentWs, now);
        dismissedOn = Landing.dismissedNow(dismissedOn, now);
        const cause = landingCause;
        landingCause = "";
        // Landing up on one screen doesn't block it on another: it moves to the screen that just
        // went empty (one launcher surface, one Landing; it used to stay in the middle while the
        // user went to an empty workspace on the left).
        const onLanding = l.mapped && l.mode === "landing";
        if ((l.mapped && !onLanding) || !Config.landingConf.showOnEmpty || Date.now() < suppressUntil)
            return;
        const d = Landing.decide(prev, now, st, cause, Date.now() - lastWindowClose < 1500, Config.landingConf.afterClose, Config.landingConf.toLastWorkspace, recentWs);
        if (!d)
            return;
        const m = d.mon;
        // Its window moved away and it has others: back to them, Landing stays where it is.
        if (d.ws > 0) {
            const back = st.mons.find(x => x.focused)?.name ?? "";
            console.info("launcher: landing: emptied", m.name, "goes to workspace", d.ws);
            Hyprland.dispatch(Landing.switchCommand(m.name, d.ws, back));
            return;
        }
        if (onLanding && m.name === l.targetScreen?.name)
            return;
        if (onLanding)
            l.drop();
        l.landOn(m);
        l.landingKeys = m.focused === true;
        l.setSides(st, m);
        console.info("launcher: landing on", m.name, "workspace", l.landingWs, l.landingKeys ? "" : "(passive)");
        l.show(m.name, "landing");
    }

    // While the view is up: another empty workspace on the same screen takes it along, anything
    // else (a window arrived, a workspace with windows) closes it.
    function landingFollow(st) {
        if (!st || l.mode !== "landing" || !l.mapped || !l.shown)
            return;
        const m = st.mons.find(x => x.name === l.targetScreen?.name);
        if (!m) {
            l.close("its monitor is gone");
            return;
        }
        const la = Object.assign({}, lastActive ?? {});
        la[m.name] = Landing.snapshot(st)[m.name];
        lastActive = la;
        if (!la[m.name].empty) {
            l.close("its workspace is not empty (" + JSON.stringify(m.activeWorkspace?.name ?? "") + (m.specialWorkspace?.name ? ", special " + m.specialWorkspace.name + " shown" : "") + ")");
            return;
        }
        if (la[m.name].ws !== l.landingWs) {
            l.landOn(m);
            l.setSides(st, m);
            return;
        }
        // Another screen scrolled: the frame follows at once; the cards are keyed by window
        // (SideColumns), so only a card whose window came or went changes.
        l.shownWs = Landing.shownWs(st);
        l.sideWindows = Landing.sides(st, m, Config.landingConf.sideScreens, Config.landingConf.order, Config.landingWindowCount);
    }

    // A window opened on (or moved onto) Landing's workspace: Landing goes, and once it has let go of
    // the keyboard the window gets the focus, as long as Landing's monitor still has it (a window
    // dragged onto a passive Landing elsewhere must not pull the focus over).
    function windowArrived(addr) {
        const on = l.targetScreen?.name ?? "";
        console.info("launcher: landing: window", addr, "arrived on workspace", l.landingWs);
        l.closeThen(() => {
            // monitor-exempt: whether Landing's monitor holds the focus at this moment, as Quickshell follows focusedmon; a list read before would be late
            if ((Hyprland.focusedMonitor?.name ?? "") === on)
                Hyprland.dispatch(`hl.dsp.focus({ window = "address:${addr}" })`);
        }, "a window arrived");
        // Not the user sending Landing away (Landing.dismissedNow would end it at the next look).
        dismissedOn = "";
    }

    // The pointer moved onto monitor `name`: a Landing it brought up elsewhere closes (unless
    // something was typed), and after the dwell Landing may come up here.
    // Hyprland's focusedmon follows the keyboard too: a bar popout that closes hands it back to
    // the last window, maybe on another monitor, while the pointer stays put. So a Landing
    // the pointer brought up closes only once Hyprland says the pointer really is elsewhere.
    function pointerMoved(name) {
        if (name === pointerOn)
            return;
        pointerOn = name;
        if (l.mapped && l.shown && l.mode === "landing" && Landing.pointerLeaveCloses(l.targetScreen?.name ?? "", byPointer, l.query !== "", name))
            leaveProc.run();
        dismissedOn = Landing.stillDismissed(dismissedOn, name);
        pointerTarget = name;
        pointerDwell.restart();
    }

    function pointerLeft(r) {
        const at = Hypr.monitorAt(r);
        if (!at || !(l.mapped && l.shown && l.mode === "landing"))
            return;
        if (Landing.pointerLeaveCloses(l.targetScreen?.name ?? "", byPointer, l.query !== "", at))
            l.close("the pointer left for " + at);
    }
    HyprQuery {
        id: leaveProc
        what: ["cursorpos", "monitors"]
        onDone: r => watch.pointerLeft(r)
    }

    function pointerOpen(r) {
        // Still fading out of the last one (the pointer just closed it elsewhere): look again.
        if (l.mapped && !l.shown) {
            pointerDwell.restart();
            return;
        }
        const st = l.readState(r);
        if (!st)
            return;
        const onLanding = l.mapped && l.mode === "landing";
        const m = Landing.pointerEnter(st, pointerTarget, r.cursorpos, r.layers, {
            on: Config.landingConf.showOnEmpty && Config.landingConf.onPointer,
            busy: (l.mapped && !onLanding) || Date.now() < suppressUntil,
            landingOn: onLanding ? l.targetScreen?.name ?? "" : "",
            dismissed: dismissedOn
        });
        if (!m)
            return;
        if (onLanding)
            l.drop();
        l.landOn(m);
        l.landingKeys = true;
        l.setSides(st, m);
        console.info("launcher: landing on", m.name, "workspace", l.landingWs, "(pointer)");
        l.show(m.name, "landing");
        byPointer = true;
    }

    // Every close of Landing (Escape, a click on the wallpaper) ends what the pointer brought up;
    // one on the monitor under the pointer keeps it away from there until the pointer leaves it.
    Connections {
        target: watch.l
        // Why Landing went, in the journal (it went for a moment after a bar popout closed).
        function onLeaving(how) {
            if (watch.l.mode === "landing")
                console.info("launcher: landing closed on", watch.l.targetScreen?.name ?? "", "(" + (how || "no reason given") + ")");
        }
        function onShownChanged() {
            if (!watch.l.shown && watch.l.mode === "landing") {
                watch.dismissedOn = Landing.dismissedBy(watch.l.targetScreen?.name ?? "", watch.pointerOn);
                watch.byPointer = false;
            }
        }
    }

    // Passing over a screen does not flash Landing on it.
    // Asks Hyprland only while Landing can come up by the pointer.
    Timer {
        id: pointerDwell
        interval: 150
        onTriggered: if (Config.landingConf.showOnEmpty && Config.landingConf.onPointer)
            pointerProc.run()
    }
    HyprQuery {
        id: pointerProc
        what: l.stateQuery.concat(["cursorpos", "layers"])
        onDone: r => watch.pointerOpen(r)
    }

    // Only gathers one action's burst of Hyprland events (switch, focus, move) into one look:
    // they arrive within a few ms. Longer felt late (350, then 150 ms, were tried).
    // With Landing off nothing is asked; the last look is dropped, so turning it on
    // starts from a fresh one instead of comparing with an old state.
    Timer {
        id: landingDwell
        interval: 50
        onTriggered: {
            if (Config.landingConf.showOnEmpty)
                landingOpenProc.run();
            else
                watch.lastActive = null;
        }
    }
    HyprQuery {
        id: landingOpenProc
        what: l.stateQuery.concat(["workspaces"])
        running: Config.landingConf.showOnEmpty
        onDone: r => watch.landingOpen(l.readState(r))
    }
    HyprQuery {
        id: landingFollowProc
        what: l.stateQuery
        onDone: r => watch.landingFollow(l.readState(r))
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const n = event.name;
            // Every change of what the screens show is looked at again after the dwell, so the
            // last state is always current (a window arriving, then leaving again).
            if (n === "focusedmonv2") {
                watch.pointerMoved(event.data.split(",")[0]);
            } else if (n === "workspacev2") {
                if (l.mode === "landing" && l.shown)
                    landingFollowProc.run();
                landingDwell.restart();
            } else if (n === "closewindow") {
                watch.lastWindowClose = Date.now();
                watch.landingCause = "close";
                landingDwell.restart();
                // A window on another screen: its side card goes.
                if (l.mode === "landing" && l.shown)
                    landingFollowProc.run();
            } else if (n === "openwindow" || n === "movewindowv2") {
                if (n === "movewindowv2")
                    watch.landingCause = "move";
                landingDwell.restart();
                if (l.mode === "landing" && l.shown) {
                    const addr = Landing.arrival(n, event.data, l.landingWs, l.landingWsName);
                    if (addr)
                        watch.windowArrived(addr);
                    else
                        // Whatever the event says, a look at Hyprland's state closes Landing once
                        // its workspace has a window (landingFollow).
                        landingFollowProc.run();
                }
            }
        }
    }
}
