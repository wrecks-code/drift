import QtQuick
import Quickshell
import Quickshell.Hyprland
import "hypr.js" as Hypr

// The open/close state every surface shares: which monitor it is on, whether its window is
// mapped and its panel shown, the toggle, and an action that runs only once the panel has left and
// the keyboard is free again (Hyprland won't move focus or take a paste while a layer holds it).
// A surface's state object is a SurfaceState (`SurfaceState { id: root … }`), kit's `Overlay` is
// its window. What a surface adds hangs on three signals:
//   opening(name)  opened from closed or from leaving: clear what the last open left behind
//   leaving(how)   close() was called: stop what runs inside (a hold, a request); `how` is for logs
//   finished()     the window is gone (after `deferred`, if any, is taken)
//
// mapped: the window exists. shown: the panel is (or is coming) in; its leave animation ends with
// the window's finish(). mapped, shown, screenName, windowOn() and the unmap guard (unmapMs) are
// OverlayOwner's, which PromptQueue shares. Opening again while it leaves drops the deferred action: Enter, Super+V
// during the exit animation, Escape must paste nothing.
OverlayOwner {
    id: st

    // A function to run once the panel has left (closeThen()); null: nothing.
    property var deferred: null

    // A second toggle within this is the same key (a release bind sends press and release, a
    // shortcut and its IPC fallback can both arrive): ignored.
    property int debounceMs: 200
    // How long toggleHere() waits for the pointer's monitor before it takes the focused one.
    property int pointerMs: 1500
    // Something still plays after the panel left (the launcher's launch animation): finish()
    // waits until it turns false; the unmap guard does not wait.
    property bool holding: false
    // When its monitor goes away: false closes it at once ("monitor gone"); true moves it to
    // the focused monitor (a request that waits for an answer, the password dialog).
    property bool followScreen: false

    signal opening(string name)
    signal leaving(string how)
    signal finished

    // A click on another monitor closes it: binds.lua's left-click bind sends
    // `<clickAppid>:click-<monitor>` for every plain left click and lets the click through. On real
    // outputs Hyprland hands a press on another monitor neither to a layer that holds the keyboard
    // nor (with the focus) to the window there; on the surface's own monitor its window takes the
    // click itself. "" listens to nothing; `closesOnClickElsewhere` false lets it stay (Landing).
    property string clickAppid: ""
    property bool closesOnClickElsewhere: true
    Variants {
        model: st.clickAppid !== "" ? Quickshell.screens : []

        GlobalShortcut {
            required property var modelData
            appid: st.clickAppid
            name: "click-" + modelData.name
            onPressed: if (st.wanted && st.closesOnClickElsewhere && modelData.name !== st.screenName)
                st.close("a click on another monitor")
        }
    }

    // Wanted in: set by open(), cleared by close(). `shown` follows a frame later.
    property bool wanted: false
    property int generation: 0
    // The panel was in since the window mapped: its leave animation will call finish().
    property bool seen: false
    property double lastToggle: 0
    // finish() came while holding: it runs once holding ends.
    property bool held: false

    onHoldingChanged: if (!holding && held)
        finish()

    // Shortcuts and IPC: open on `name`, or close when it is already open there.
    function toggleOn(name) {
        if (repeated())
            return;
        if (wanted && name === screenName)
            close("toggle");
        else
            open(name);
    }

    // True for a toggle within debounceMs of the last one (a surface with its own toggle asks too).
    function repeated() {
        const now = Date.now();
        if (now - lastToggle < debounceMs)
            return true;
        lastToggle = now;
        return false;
    }

    // IPC and scripts: toggle on the monitor under the pointer (STANDARDS: where the user is).
    function toggleHere() {
        atPointer(name => st.toggleOn(name));
    }

    // `fn(name)` with the monitor under the pointer (the focused one when Hyprland can't say).
    function atPointer(fn) {
        pointer.ask(fn);
    }

    function open(name) {
        if (!wanted) {
            deferred = null;
            opening(name);
        }
        stopGuard();
        held = false;
        screenName = name;
        wanted = true;
        mapped = true;
        // A frame later, so the window maps first and the panel animates in; not if Escape came
        // in the same event round.
        const g = ++generation;
        Qt.callLater(() => {
            if (st.generation === g && st.wanted) {
                st.seen = true;
                st.shown = true;
            }
        });
    }

    // Escape, a click outside, a toggle. `how` says which, for the surface's log line. Also when
    // not open: what runs inside stops all the same.
    function close(how) {
        leaving(how ?? "");
        hide();
    }

    // Leave without the leaving signal (done on its own: a request answered elsewhere).
    function hide() {
        wanted = false;
        shown = false;
        generation++;
        if (!mapped)
            return;
        // Never shown: no animation will end, so nothing would call finish().
        if (!seen)
            Qt.callLater(() => {
                if (st.mapped && !st.wanted && !st.shown)
                    st.finish();
            });
        else
            leftPanel();
    }

    // Close and, once the panel has left, run `fn`. `how` as in close() (default "pick").
    function closeThen(fn, how) {
        deferred = fn;
        close(how ?? "pick");
    }

    // Called by the window once the panel has left (and by the guard). Opened again meanwhile:
    // nothing to do. While `holding` it waits, unless `now` (the guard, a surface dropping at once).
    function finish(now) {
        if (!mapped || wanted)
            return;
        if (holding && now !== true) {
            held = true;
            return;
        }
        held = false;
        stopGuard();
        mapped = false;
        seen = false;
        const fn = deferred;
        deferred = null;
        finished();
        if (fn)
            fn();
    }

    onUnmapDue: finish(true)
    onScreenGone: {
        if (followScreen && wanted) {
            screenName = fallbackScreen();
            return;
        }
        if (wanted)
            close("monitor gone");
        finish(true);
    }

    // The monitor under the pointer, Hyprland's focused one when hyprctl does not answer in time.
    QtObject {
        id: pointer
        property var waiting: []
        function ask(fn) {
            waiting.push(fn);
            late.restart();
            where.run();
        }
        function answer(name) {
            late.stop();
            const fns = waiting;
            waiting = [];
            for (const fn of fns)
                fn(name || (Hyprland.focusedMonitor?.name ?? ""));
        }
    }
    HyprQuery {
        id: where
        what: ["cursorpos", "monitors"]
        onDone: r => pointer.answer(Hypr.monitorAt(r))
    }
    Timer {
        id: late
        interval: st.pointerMs
        onTriggered: pointer.answer("")
    }
}
