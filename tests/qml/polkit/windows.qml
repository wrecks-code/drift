import QtQuick
import QtTest
import Quickshell

// Headless test of the password dialog on three monitors with real pointer and key events:
// QtTest sends them to the windows, never a call into the card. `drift test` runs it offscreen with
// three screens named like a laptop's (DP-4, DP-9, DP-6) and links surfaces/polkit next to
// it. The windows are kit's Overlay itself with a plain window for its layer (bin/drift_lib/testing.py:
// overlay_stand_in), as in surfaces/polkit/Polkit.qml: shown only on the request's
// monitor, the keyboard there, a click outside the card calls close(), the card centred, Appear
// calls finish() once it has left. A stand-in flow plays polkitd and PAM; "right" is the password.
ShellRoot {
    id: shell

    property var stuckText: ""
    readonly property alias request: request

    PolkitState {
        id: request
        answerMs: 700
        cancelMs: 500
        unmapMs: 300
        onStuck: text => shell.stuckText = text
    }

    Variants {
        id: windows
        model: Quickshell.screens

        StandInOverlay {
            id: win
            owner: request
            boxWidth: card.implicitWidth
            boxHeight: card.implicitHeight
            moving: card.moving
            readonly property alias card: card

            Card {
                id: card
                request: shell.request
                anchors.fill: parent
                focusOnShow: win.active
                onDetailsChanged: win.kick()
            }
        }
    }

    TestCase {
        id: input
        name: "polkit-windows"
        when: false
    }

    // What Quickshell's AuthFlow offers, answered as PAM would. `asks`: PAM's prompt has come;
    // `hears`: the flow answers a cancel (false: it never does).
    component Flow: QtObject {
        property string message: "Authentication is needed to run `/usr/bin/true' as the super user"
        property string iconName: ""
        property string actionId: "org.freedesktop.policykit.exec"
        property var identities: []
        property var selectedIdentity: null
        property bool asks: true
        property bool hears: true
        property bool isResponseRequired: asks
        property string inputPrompt: "Password: "
        property bool responseVisible: false
        property string supplementaryMessage: ""
        property bool supplementaryIsError: false
        property bool isCompleted: false
        property bool isSuccessful: false
        property bool isCancelled: false
        property var answers: []
        signal authenticationSucceeded
        signal authenticationFailed
        signal authenticationRequestCancelled

        function submit(value) {
            answers.push(value);
            isResponseRequired = false;
        }
        function verdict() {
            if (answers[answers.length - 1] === "right") {
                isSuccessful = true;
                isCompleted = true;
                authenticationSucceeded();
            } else {
                authenticationFailed();
                isResponseRequired = true;
            }
        }
        function cancelAuthenticationRequest() {
            if (!hears)
                return;
            isCancelled = true;
            isCompleted = true;
        }
    }

    Component {
        id: flowOf
        Flow {}
    }

    // Two who may answer (the keyboard picks one).
    component Who: QtObject {
        property string string: ""
        property string displayName: ""
        property bool isGroup: false
    }
    Who {
        id: me
        string: "tester"
        displayName: "Test User"
    }
    Who {
        id: admin
        string: "admin"
    }

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 8000
    }

    Item {
        id: t
        property var flow: null
        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        function win(name) {
            return windows.instances.find(w => w.modelData.name === name) ?? null;
        }
        function shownOn() {
            return windows.instances.filter(w => w.visible).map(w => w.modelData.name).join(",");
        }
        function find(item, pred) {
            for (const c of item.children ?? []) {
                if (pred(c))
                    return c;
                const d = find(c, pred);
                if (d)
                    return d;
            }
            return null;
        }
        function button(w, text) {
            return find(w.contentItem, c => c.clicked !== undefined && c.text === text);
        }
        function click(w, item, x, y) {
            const p = item.mapToItem(w.contentItem, x ?? item.width / 2, y ?? item.height / 2);
            input.mouseClick(w.contentItem, p.x, p.y);
        }
        function type(text) {
            for (const ch of text)
                input.keyClick(ch);
        }
        // A new request on monitor `name` (flow options: asks, hears).
        function ask(name, opts) {
            flow = flowOf.createObject(t, opts ?? {});
            request.begin(flow, name);
        }
        // The dialog is up on `name` only, with the keyboard in its field.
        function up(what, name) {
            const w = win(name);
            check(what + ": shown on " + name + " only", request.shown && shownOn() === name, shownOn());
            check(what + ": the field on " + name + " has the keyboard", w?.qw.active && w.qw.activeFocusItem === w.card.field, w?.qw.activeFocusItem);
        }
        // The dialog is up on `name` with the keyboard in its field: what `up` checks, to wait for.
        function isUp(name) {
            const w = win(name);
            return request.shown && shownOn() === name && !!w?.qw.active && w.qw.activeFocusItem === w.card.field;
        }
        function isUnmapped() {
            return shownOn() === "" && !request.mapped;
        }
        function gone(what) {
            check(what + ": the card left", !request.shown, request.shown);
        }
        function unmapped(what) {
            check(what + ": no window left on any monitor", shownOn() === "" && !request.mapped, shownOn());
        }

        Component.onCompleted: run.steps([
            // The agent restarted a moment ago: the first request comes before any window drew.
            [1, () => ask("DP-4")],
            [() => isUp("DP-4"), () => {
                    up("right after start", "DP-4");
                    type("wrong");
                    t.check("typed characters show (as dots)", win("DP-4").card.field.text === "wrong", win("DP-4").card.field.text);
                    click(win("DP-4"), button(win("DP-4"), "Authenticate"));
                    t.check("Authenticate sends the answer", t.flow.answers.join() === "wrong", t.flow.answers.join());
                    t.flow.verdict();
                }],
            [() => win("DP-4").card.status === "Wrong password. Try again.", () => {
                    t.check("wrong password: stays open, says so", request.shown && win("DP-4").card.status === "Wrong password. Try again.", win("DP-4").card.status);
                    type("right");
                    input.keyClick(Qt.Key_Return);
                    t.check("Return sends the answer", t.flow.answers.join() === "wrong,right", t.flow.answers.join());
                    t.flow.verdict();
                    gone("right password");
                    t.check("right password: not cancelled", t.flow.isSuccessful && !t.flow.isCancelled);
                }],
            [() => isUnmapped(), () => {
                    unmapped("right password");
                    ask("DP-9", { identities: [me, admin], selectedIdentity: me });
                }],
            // The keyboard alone: Tab from the field reaches its show-password button,
            // then each identity, Space picks one; Tab reaches Details, Enter folds it out.
            [() => isUp("DP-9"), () => {
                    up("on the middle monitor", "DP-9");
                    const w = win("DP-9");
                    input.keyClick(Qt.Key_Tab);
                    t.check("Tab: from the field to its show-password button", w.qw.activeFocusItem?.text === "Show password", w.qw.activeFocusItem);
                    input.keyClick(Qt.Key_Tab);
                    t.check("Tab: to the first identity", w.qw.activeFocusItem?.text === "Test User", w.qw.activeFocusItem);
                    input.keyClick(Qt.Key_Tab);
                    t.check("Tab: to the second identity", w.qw.activeFocusItem?.text === "admin", w.qw.activeFocusItem);
                    input.keyClick(Qt.Key_Space);
                    t.check("Space picks it", t.flow.selectedIdentity === admin && request.info.who === "admin", request.info.who);
                    t.check("and the field has the keyboard again", w.qw.activeFocusItem === w.card.field, w.qw.activeFocusItem);
                    for (let i = 0; i < 6 && w.qw.activeFocusItem?.objectName !== "detailsToggle"; i++)
                        input.keyClick(Qt.Key_Tab);
                    t.check("Tab reaches Details", w.qw.activeFocusItem?.objectName === "detailsToggle", w.qw.activeFocusItem);
                    input.keyClick(Qt.Key_Return);
                    t.check("Enter folds the details out", w.card.details === true);
                    w.card.field.forceActiveFocus();
                    type("secret");
                    input.keyClick(Qt.Key_Escape);
                    gone("Escape");
                    t.check("Escape cancels the request", t.flow.isCancelled);
                    t.check("Escape: what was typed is gone", win("DP-9").card.field.text === "", win("DP-9").card.field.text);
                }],
            [() => isUnmapped(), () => {
                    unmapped("Escape");
                    ask("DP-6");
                }],
            [() => isUp("DP-6"), () => {
                    up("on the right monitor", "DP-6");
                    click(win("DP-6"), win("DP-6").card, 30, 30);
                    t.check("a click on the card itself keeps it", request.shown && !t.flow.isCancelled);
                    type("secret");
                    click(win("DP-6"), button(win("DP-6"), "Cancel"));
                    gone("Cancel");
                    t.check("Cancel cancels the request", t.flow.isCancelled);
                    t.check("Cancel: what was typed is gone", win("DP-6").card.field.text === "", win("DP-6").card.field.text);
                }],
            [() => isUnmapped(), () => {
                    unmapped("Cancel");
                    ask("DP-9");
                }],
            [() => isUp("DP-9"), () => {
                    input.mouseClick(win("DP-9").contentItem, 20, 20);
                    gone("a click outside");
                    t.check("a click outside cancels the request", t.flow.isCancelled);
                    ask("DP-4");
                }],
            // An answer in flight that PAM never judges: Escape and Cancel still end it.
            [() => isUp("DP-4"), () => {
                    up("a second request right after", "DP-4");
                    type("slow");
                    input.keyClick(Qt.Key_Return);
                    t.check("in flight: says it checks", request.checking && win("DP-4").card.status === "Checking…", win("DP-4").card.status);
                    input.keyClick(Qt.Key_Escape);
                    gone("Escape while the answer is in flight");
                    t.check("Escape while in flight cancels", t.flow.isCancelled);
                    ask("DP-6");
                }],
            [() => isUp("DP-6"), () => {
                    type("slow");
                    click(win("DP-6"), button(win("DP-6"), "Authenticate"));
                    click(win("DP-6"), button(win("DP-6"), "Cancel"));
                    gone("Cancel while the answer is in flight");
                    t.check("Cancel while in flight cancels", t.flow.isCancelled);
                    ask("DP-9", { asks: false });
                }],
            // The system has not asked yet: the answer waits for it, and is sent when it asks.
            [() => isUp("DP-9"), () => {
                    up("before the system asks", "DP-9");
                    type("right");
                    click(win("DP-9"), button(win("DP-9"), "Authenticate"));
                    t.check("before it asks: nothing sent yet", t.flow.answers.length === 0, t.flow.answers.join());
                    t.check("before it asks: says it waits", win("DP-9").card.status === "Waiting for the system to ask…", win("DP-9").card.status);
                    t.flow.isResponseRequired = true;
                    t.check("when it asks: the answer goes out", t.flow.answers.join() === "right", t.flow.answers.join());
                    t.flow.verdict();
                    gone("an answer sent once asked");
                    ask("DP-4", { asks: false });
                }],
            // The system never asks: the field is free again after a while, and says so.
            [() => isUp("DP-4"), () => {
                    type("right");
                    input.keyClick(Qt.Key_Return);
                }],
            [() => !request.checking && win("DP-4").card.status.startsWith("No answer"), () => {
                    const c = win("DP-4").card;
                    t.check("never asked: says so", !request.checking && c.status === "No answer from the system. Try again, or Cancel.", c.status);
                    t.check("never asked: the field takes keys again", !c.field.readOnly && win("DP-4").qw.activeFocusItem === c.field);
                    input.keyClick(Qt.Key_Escape);
                    gone("Escape after the system never asked");
                    t.check("Escape cancels a request that never asked", t.flow.isCancelled);
                    ask("DP-6", { hears: false });
                }],
            // A flow that never answers a cancel cannot keep the dialog open.
            [() => isUp("DP-6"), () => {
                    click(win("DP-6"), button(win("DP-6"), "Cancel"));
                    gone("Cancel on a flow that does not answer");
                    t.check("nothing said before the wait is over", shell.stuckText === "");
                }],
            [() => shownOn() === "" && !request.mapped, () => unmapped("Cancel on a flow that does not answer")],
            [() => shell.stuckText !== "", () => {
                    t.check("a flow that does not answer: says so", shell.stuckText.indexOf("Ctrl+Alt+Delete") > 0, shell.stuckText);
                    t.check("a flow that does not answer: let go", request.flow === null && request.cancelling === null);
                    // A second request while the first is still leaving, on another monitor.
                    ask("DP-9");
                }],
            [() => isUp("DP-9"), () => {
                    const first = t.flow;
                    input.keyClick(Qt.Key_Escape);
                    ask("DP-4");
                    t.check("the first one is cancelled", first.isCancelled);
                }],
            [() => isUp("DP-4"), () => {
                    up("the next request while the first one leaves", "DP-4");
                    type("right");
                    click(win("DP-4"), button(win("DP-4"), "Authenticate"));
                    t.check("the next request takes its answer", t.flow.answers.join() === "right", t.flow.answers.join());
                    t.flow.verdict();
                }],
            [() => isUnmapped(), () => unmapped("the last one")]
        ])
    }
}
