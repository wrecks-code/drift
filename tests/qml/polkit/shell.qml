import QtQuick
import Quickshell

// Headless test: the password dialog's state and card without its windows and without polkit. A
// stand-in flow plays polkitd and PAM (password "right"), so nothing registers as an agent and no
// real password is asked. `drift test` links every file of surfaces/polkit in next to this one.
ShellRoot {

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
        function done() {
            console.log("DRIFT-TEST RESULT pass=" + pass + " fail=" + fail);
            Qt.exit(fail > 0 ? 1 : 0);
        }

        width: 460
        height: 600

        component Who: QtObject {
            property string string
            property string displayName
            property bool isGroup: false
        }

        // What Quickshell's AuthFlow offers, answered as PAM would: "right" is the password.
        component Flow: QtObject {
            id: f
            property string message
            property string iconName: ""
            property string actionId
            property var identities: []
            property var selectedIdentity: identities[0] ?? null
            property bool isResponseRequired: true
            property string inputPrompt: "Password: "
            property bool responseVisible: false
            property string supplementaryMessage: ""
            property bool supplementaryIsError: false
            property bool isCompleted: false
            property bool isSuccessful: false
            property bool isCancelled: false
            property bool failed: false
            property var answers: []
            signal authenticationSucceeded
            signal authenticationFailed
            signal authenticationRequestCancelled

            function submit(value) {
                answers.push(value);
                isResponseRequired = false;
            }
            // PAM's verdict on the last answer, a moment later.
            function verdict() {
                if (answers[answers.length - 1] === "right") {
                    isSuccessful = true;
                    isCompleted = true;
                    authenticationSucceeded();
                } else {
                    failed = true;
                    authenticationFailed();
                    isResponseRequired = true;
                }
            }
            function cancelAuthenticationRequest() {
                isCancelled = true;
                isCompleted = true;
            }
        }

        Who {
            id: me
            string: "tester"
            displayName: "Test User"
        }
        Who {
            id: admin
            string: "admin"
            displayName: ""
        }

        Flow {
            id: pkexec
            message: "Authentication is needed to run `/usr/bin/true' as the super user"
            actionId: "org.freedesktop.policykit.exec"
            identities: [me]
        }
        Flow {
            id: mount
            message: "Authentication is required to mount Stick"
            iconName: "drive-removable-media"
            actionId: "org.freedesktop.udisks2.filesystem-mount-other-seat"
            identities: [me, admin]
        }
        Flow {
            id: daemon
            message: "Authentication is required to change the system time"
            actionId: "org.freedesktop.timedate1.set-time"
            identities: [me]
        }

        PolkitState {
            id: request
        }

        Shot {
            id: shot
        }

        Card {
            id: card
            request: request
            width: implicitWidth
            height: implicitHeight
            focusOnShow: false
        }

        // The window's cards are made before any request exists (and one per monitor): a card
        // with none must hold, and say nothing at runtime (the harness fails on those lines).
        Card {
            id: idle
            request: undefined
            focusOnShow: false
            visible: false
        }

        // The window would call finish() once the card has left.
        function leave() {
            if (!request.shown)
                request.finish();
        }
        function type(text) {
            card.field.text = text;
            card.keyDown(Qt.Key_Return, Qt.NoModifier);
        }

        Component.onCompleted: run.steps([[() => card.link.target === request, () => {
                        // The Connections warning is a WARN line the harness does not match: pin the cause.
                        t.check("idle card: listens to no undefined target", idle.link.target === null && !idle.link.enabled, String(idle.link.target));
                        t.check("idle card: says nothing", idle.status === "" && idle.detailRows.count === 0 && !idle.several);
                        t.check("card with a request listens to it", card.link.target === request && card.link.enabled);
                        // The dialog is a PanelCard; its title is the request's message in the "panel" role.
                        const texts = [];
                        const walk = it => {
                            for (const c of Array.from(it.children ?? [])) {
                                if (c.role !== undefined && c.zoom !== undefined)
                                    texts.push(c);
                                walk(c);
                            }
                        };
                        walk(card);
                        const head = texts.find(x => x.role === "panel");
                        t.check("the dialog's title is the message in the panel role", !!head && head.text === card.info.message && card.innerWidth !== undefined, head?.text);
                        // The window types exist only on a Wayland connection: drift test's own headless sway.
                        // The agent is compiled, never created, so nothing registers with polkitd.
                        const win = Qt.createComponent("Polkit.qml");
                        t.check("the surface with its window and agent compiles", win.status === Component.Ready, win.errorString());
                        request.begin(pkexec, "TEST-1");
                    }], [() => request.mapped && request.shown, () => shot.take(card, "polkit")], [() => shot.idle(), () => {
                        t.check("open: on the monitor asked for", request.mapped && request.shown && request.screenName === "TEST-1");
                        t.check("says what asks", request.info.message.startsWith("Authentication is needed to run"), request.info.message);
                        t.check("whose password, by full name", request.info.who === "Test User", request.info.who);
                        t.check("program from pkexec's message", request.info.program === "/usr/bin/true", request.info.program);
                        t.check("password hidden", card.field.echoMode === TextInput.Password);
                        t.check("no status before an answer", card.status === "", card.status);

                        t.type("wrong");
                        t.check("an answer is sent once", pkexec.answers.length === 1 && request.checking && card.field.text === "");
                        t.type("again");
                        t.check("nothing more is sent while it checks", pkexec.answers.length === 1, pkexec.answers.length);
                        t.check("says it checks", card.status === "Checking…", card.status);
                        pkexec.verdict();
                    }], [() => request.wrong === 1 && !request.checking, () => {
                        t.check("wrong password: stays open", request.shown && !request.checking && request.wrong === 1);
                        t.check("wrong password: said in words", card.status === "Wrong password. Try again.", card.status);
                        t.check("wrong password: not cancelled", !pkexec.isCancelled);
                        shot.take(card, "polkit-wrong");
                    }], [() => shot.idle(), () => {

                        card.details = true;
                        t.check("details: action, program, who", card.detailRows.count === 3, card.detailRows.count);

                        t.type("right");
                        pkexec.verdict();
                        t.check("right password: leaves, not cancelled", !request.shown && pkexec.isSuccessful && !pkexec.isCancelled);
                        t.leave();
                        t.check("gone: window unmapped", !request.mapped);

                        request.begin(mount, "TEST-2");
                    }], [() => request.shown && request.screenName === "TEST-2", () => {
                        t.check("next request: on its monitor, fresh", request.shown && request.screenName === "TEST-2" && request.wrong === 0 && card.status === "");
                        t.check("next request: details folded", !card.details);
                        t.check("no program for a mount", request.info.program === "" && request.info.actionId === mount.actionId);
                        t.check("several identities: each one to pick", card.several);
                        request.pick(admin);
                        t.check("pick: polkit asks for that one", mount.selectedIdentity === admin && request.info.who === "admin", request.info.who);

                        card.keyDown(Qt.Key_Escape, Qt.NoModifier);
                        t.check("Escape cancels the request", !request.shown && mount.isCancelled);
                        t.leave();

                        request.begin(daemon, "TEST-1");
                    }], [() => request.shown && request.screenName === "TEST-1", () => {
                        t.type("");
                        t.check("empty answer is sent too (accounts without one)", daemon.answers.length === 1);
                        daemon.isResponseRequired = true;
                        request.checking = false;
                        daemon.authenticationRequestCancelled();
                        t.check("cancelled by polkit: leaves without cancelling again", !request.shown && !daemon.isCancelled);
                        t.leave();

                        request.begin(daemon, "TEST-1");
                    }], [() => request.shown && request.screenName === "TEST-1", () => {
                        request.close();
                        t.check("click outside: cancels", daemon.isCancelled && !request.shown);
                        const before = daemon.answers.length;
                        request.submit("late");
                        t.check("nothing is sent after it left", daemon.answers.length === before);
                        t.leave();
                        t.check("flow let go once gone", request.flow === null && !request.mapped);
                        daemon.isCancelled = false;
                        request.screenNames = ["TEST-1", "TEST-2", "TEST-3"];
                        request.begin(daemon, "TEST-1");
                    }], [() => request.shown && request.screenName === "TEST-1", () => {
                        request.screenNames = ["TEST-2", "TEST-3"];
                    }], [() => request.screenName === "TEST-2", () => {
                        t.check("its monitor gone: the dialog moves to one that is there, pkexec still waits", request.shown && request.mapped && request.screenName === "TEST-2" && !daemon.isCancelled, [request.shown, request.screenName, daemon.isCancelled]);
                        request.close();
                        t.leave();
                    }]])
    }
}
