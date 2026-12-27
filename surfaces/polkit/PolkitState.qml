import QtQuick
import "kit/qs"

// The password dialog's state without any window (tests load it as it is, with a stand-in flow):
// the request being asked, the monitor it shows on, open or leaving, and what the last answer did.
// `flow` is Quickshell's AuthFlow from PolkitAgent. Leaving never cancels by itself: only the user
// (Cancel, Escape, a click outside) does, through close().
//
// Nothing here waits on the flow to let the user out: close() takes the card down at once,
// in every state, and cancels the flow; a flow that never confirms is let go after cancelMs and
// `stuck` says so. An answer typed before the system asks for one is kept and sent when it asks; one
// that gets no verdict within answerMs frees the field again and says so. Open, close, the monitor
// and the guard that unmaps a window whose card has left (unmapMs): SurfaceState.
SurfaceState {
    id: root

    // pkexec waits for it: moved to the focused monitor when its own goes away.
    followScreen: true

    property var flow: null
    // Sent (or waiting to be sent), waiting for PAM's answer: the field and the button hold still.
    property bool checking: false
    // Wrong answers to this request.
    property int wrong: 0
    // What the card shows, frozen at open: the text does not change while it leaves.
    property var info: ({ message: "", icon: "", actionId: "", program: "", who: "" })
    // A line of our own for the card when the system does not answer (empty: none).
    property string notice: ""
    // An answer typed before the system asked for one: sent as soon as it asks.
    property var pending: null
    readonly property bool waiting: pending !== null
    // A flow told to cancel that has not confirmed yet.
    property var cancelling: null

    // How long an answer may wait for a verdict, and a cancel for the flow to confirm.
    property int answerMs: 15000
    property int cancelMs: 3000

    // A new request was put up: clear the field, take the keyboard.
    signal opened
    // A wrong answer: the card shakes and says so.
    signal failed
    // The flow did not confirm a cancel: the dialog let it go anyway. `text` says so in words.
    signal stuck(string text)

    // pkexec's message names the program: "… to run `/usr/bin/true' as the super user".
    function programOf(message) {
        const m = /`([^`']+)'/.exec(message ?? "");
        return m ? m[1] : "";
    }

    function nameOf(identity) {
        if (!identity)
            return "";
        const name = identity.displayName || identity.string || String(identity.id);
        return identity.isGroup ? "a member of " + name : name;
    }

    // `flow` asks; show it on the monitor `name`.
    function begin(flow, name) {
        if (!flow)
            return;
        root.flow = flow;
        info = {
            message: flow.message || "An app wants to do something that needs more rights.",
            icon: flow.iconName ?? "",
            actionId: flow.actionId ?? "",
            program: programOf(flow.message),
            who: nameOf(flow.selectedIdentity)
        };
        checking = false;
        pending = null;
        notice = "";
        wrong = 0;
        answer.stop();
        open(name);
        opened();
    }

    // Another identity of the list (several admins): polkit starts over for that one.
    function pick(identity) {
        if (!flow || !shown || identity === flow.selectedIdentity)
            return;
        flow.selectedIdentity = identity;
        checking = false;
        pending = null;
        answer.stop();
        info = Object.assign({}, info, { who: nameOf(identity) });
        opened();
    }

    function submit(text) {
        if (!flow || !shown || checking || flow.isCompleted)
            return false;
        notice = "";
        checking = true;
        answer.restart();
        if (flow.isResponseRequired)
            flow.submit(text);
        else
            pending = text;
        return true;
    }

    // The user said no: Cancel, Escape, a click outside (close(how)). Works in every state: the card
    // goes first, whatever the flow does. `how` names the way for the journal (a dialog that
    // seemed stuck left no line saying whether any of them arrived).
    onLeaving: how => {
        const f = flow;
        if (f && shown)
            console.info("drift-polkit: closed by " + (how || "a click outside"));
        stopAsking();
        if (!f || f.isCompleted || cancelling === f)
            return;
        cancelling = f;
        try {
            f.cancelAuthenticationRequest();
        } catch (e) {
            console.warn("drift-polkit: cancelling failed: " + e);
        }
        if (cancelling === f && !f.isCompleted)
            cancelWait.restart();
        else
            cancelling = null;
    }

    function stopAsking() {
        checking = false;
        pending = null;
        answer.stop();
    }

    // Done, or cancelled elsewhere: go without cancelling.
    function leave() {
        stopAsking();
        hide();
    }

    // The window is gone: the request with it, unless the next one came meanwhile.
    onFinished: if (!shown)
        flow = null

    // An answer without a verdict: free the field, say so; Cancel and Escape work all along.
    Timer {
        id: answer
        interval: root.answerMs
        onTriggered: {
            if (!root.checking)
                return;
            console.warn("drift-polkit: no verdict on the answer within " + root.answerMs + " ms" + (root.waiting ? " (the system never asked for one)" : ""));
            root.checking = false;
            root.pending = null;
            root.notice = "No answer from the system. Try again, or Cancel.";
        }
    }

    Timer {
        id: cancelWait
        interval: root.cancelMs
        onTriggered: {
            const f = root.cancelling;
            root.cancelling = null;
            if (!f || f.isCompleted)
                return;
            console.warn("drift-polkit: the request did not confirm the cancel within " + root.cancelMs + " ms; closed anyway");
            if (root.flow === f && !root.shown)
                root.finish();
            root.stuck("The password request did not answer Cancel; the dialog closed anyway. If the next one does not show, press Ctrl+Alt+Delete.");
        }
    }

    Connections {
        target: root.flow
        ignoreUnknownSignals: true

        function onAuthenticationFailed() {
            root.checking = false;
            root.pending = null;
            answer.stop();
            root.wrong++;
            root.failed();
        }
        function onAuthenticationSucceeded() {
            root.leave();
        }
        function onAuthenticationRequestCancelled() {
            root.leave();
        }
        function onIsCompletedChanged() {
            if (root.flow?.isCompleted)
                root.leave();
        }
        // A new prompt (the next try, a second factor): send what was typed before it came, or
        // be ready for it.
        function onIsResponseRequiredChanged() {
            if (!root.flow?.isResponseRequired)
                return;
            if (root.pending !== null && root.shown) {
                const p = root.pending;
                root.pending = null;
                root.flow.submit(p);
            } else {
                root.pending = null;
                root.checking = false;
            }
        }
    }

    Connections {
        target: root.cancelling
        ignoreUnknownSignals: true
        function onIsCompletedChanged() {
            if (root.cancelling?.isCompleted) {
                cancelWait.stop();
                root.cancelling = null;
            }
        }
    }
}
