import QtQuick
import Quickshell
import "parts/wifi"

// Headless test: the Wi-Fi password prompt's state and card without its window, against a
// stand-in for the Network service's "secrets" module (no NetworkManager, no agent).
// `drift test` runs it next to links to kit/ and parts/, as a surface has them.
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

        width: 440
        height: 400

        // The Network service as the prompt sees it.
        QtObject {
            id: net
            property var secretAsks: []
            readonly property var secretAsk: secretAsks[0] ?? null
            property var answered: []
            property var canceled: []
            function answerSecret(id, secrets) {
                answered = answered.concat([{
                        id: id,
                        secrets: secrets
                    }]);
                drop(id);
            }
            function cancelSecret(id) {
                canceled = canceled.concat([id]);
                drop(id);
            }
            function drop(id) {
                secretAsks = secretAsks.filter(a => a.id !== id);
            }
            function push(a) {
                secretAsks = secretAsks.concat([a]);
            }
        }

        SecretAsk {
            id: prompt
            service: net
            monitorName: () => "DP-1"
        }
        Shot {
            id: shot
        }
        SecretCard {
            id: card
            asker: prompt
            width: implicitWidth
            height: implicitHeight
        }

        function type(i, text) {
            card.inputs.itemAt(i).input.text = text;
        }

        Component.onCompleted: run.steps([() => {
                        check("closed at start", !prompt.mapped && !prompt.shown);
                        check("closed: no window on any monitor", typeof prompt.windowOn === "function" && ["DP-1", "DP-2", "DP-3"].every(n => prompt.windowOn(n) === false));
                        net.push({ id: 1, ssid: "Home", kind: "psk", retry: false, identity: "", uuid: "u1" });
                    }, [() => prompt.shown && prompt.ask?.id === 1, () => {
                        check("opens for an ask", prompt.mapped && prompt.shown);
                        check("asking: its window on its monitor, none on the others", prompt.windowOn("DP-1") && !prompt.windowOn("DP-2"));
                        check("on the pointer's monitor", prompt.screenName === "DP-1", prompt.screenName);
                        check("title names the network", prompt.title === "Home needs a password", prompt.title);
                        check("one password field", card.inputs.count === 1, card.inputs.count);
                        check("field is hidden text", card.inputs.itemAt(0).input.echoMode === TextInput.Password);
                        type(0, "short");
                        shot.take(card, "wifi-secret");
                    }], [() => shot.idle(), () => {
                        check("too short can't join", !card.ready && !prompt.submit({ psk: "short" }));
                        check("nothing sent yet", net.answered.length === 0);
                        type(0, "correct horse");
                    }], [() => card.ready, () => {
                        check("long enough can join", card.ready);
                        card.join();
                        check("answer sent", net.answered.length === 1 && net.answered[0].id === 1 && net.answered[0].secrets.psk === "correct horse", JSON.stringify(net.answered));
                        check("leaves after joining", !prompt.shown);
                        check("ask kept while leaving", prompt.ask?.id === 1);
                        prompt.finish();
                    }], [() => !prompt.mapped && prompt.ask === null, () => {
                        check("unmapped once left", !prompt.mapped && prompt.ask === null);
                        check("left: no window on any monitor", !prompt.windowOn("DP-1") && !prompt.windowOn("DP-2"));
                        net.push({ id: 2, ssid: "Home", kind: "psk", retry: true, identity: "", uuid: "u1" });
                    }], [() => prompt.shown && prompt.ask?.id === 2, () => {
                        check("wrong password asks again", prompt.shown && prompt.ask.id === 2);
                        check("says it didn't work", prompt.line.indexOf("didn't work") >= 0, prompt.line);
                        check("field empty again", card.inputs.itemAt(0).input.text === "");
                        check("the wrong answer under the fields, as every prompt", card.wrong.visible && card.wrong.bad && card.wrong.text.indexOf("didn't work") >= 0, card.wrong.text);
                        check("the quiet line stays the plain ask", prompt.intro === "Enter the password to join it.", prompt.intro);
                        prompt.close();
                        check("cancel tells NetworkManager", net.canceled.length === 1 && net.canceled[0] === 2);
                        check("cancel closes", !prompt.shown);
                        prompt.finish();
                    }], [() => !prompt.mapped && prompt.ask === null, () => {
                        net.push({ id: 3, ssid: "Office", kind: "eap", retry: false, identity: "alice", uuid: "u3" });
                    }], [() => prompt.shown && prompt.ask?.id === 3 && card.inputs.count === 2, () => {
                        check("enterprise: user and password", card.inputs.count === 2, card.inputs.count);
                        check("user name filled in", card.inputs.itemAt(0).input.text === "alice");
                        check("user name in clear", card.inputs.itemAt(0).input.echoMode === TextInput.Normal);
                        check("enterprise title", prompt.title === "Sign in to Office", prompt.title);
                        check("no password, no sign-in", !card.ready);
                        type(1, "pw");
                    }], [() => card.ready, () => {
                        check("password given, sign-in", card.ready);
                        card.join();
                        const a = net.answered[1];
                        check("enterprise answer", a && a.id === 3 && a.secrets.identity === "alice" && a.secrets.password === "pw", JSON.stringify(a));
                        prompt.finish();
                    }], [() => !prompt.mapped && prompt.ask === null, () => {
                        net.push({ id: 4, ssid: "Cafe", kind: "psk", retry: false, identity: "", uuid: "u4" });
                        net.push({ id: 5, ssid: "Lab", kind: "psk", retry: false, identity: "", uuid: "u5" });
                    }], [() => prompt.shown && !!prompt.ask, () => {
                        check("oldest first", prompt.ask?.id === 4);
                        net.drop(4);
                    }], [() => !prompt.shown, () => {
                        check("NetworkManager's cancel closes it", !prompt.shown);
                        check("no cancel sent back", net.canceled.length === 1);
                        prompt.finish();
                    }], [() => prompt.shown && !!prompt.ask, () => {
                        check("next ask comes up", prompt.shown && prompt.ask?.id === 5, prompt.ask?.id);
                        check("its title", prompt.title === "Lab needs a password");
                        prompt.close();
                        prompt.finish();
                    }], [() => !prompt.mapped && prompt.ask === null, () => {
                        net.push({ id: 6, kind: "vpn", name: "Work", uuid: "v1", retry: false, line: "Enter the code from your app",
                            fields: [{ key: "password", label: "Password", secret: true, value: "" }, { key: "x-dynamic-challenge-echo:Code", label: "Code", secret: false, value: "" }] });
                    }], [() => prompt.shown && prompt.ask?.id === 6 && card.inputs.count === 2, () => {
                        check("VPN: opens", prompt.shown && prompt.ask?.id === 6);
                        check("VPN: its title", prompt.title === "Sign in to Work", prompt.title);
                        check("VPN: the server's words", prompt.line === "Enter the code from your app", prompt.line);
                        check("VPN: a field per secret", card.inputs.count === 2, card.inputs.count);
                        check("VPN: the plugin's labels", card.inputs.itemAt(0).modelData.label === "Password" && card.inputs.itemAt(1).modelData.label === "Code");
                        check("VPN: password hidden, code shown", card.inputs.itemAt(0).input.echoMode === TextInput.Password && card.inputs.itemAt(1).input.echoMode === TextInput.Normal);
                        check("VPN: sign-in icon", card.iconName === "vpn_key", card.iconName);
                        type(0, "pw");
                        shot.take(card, "wifi-vpn");
                    }], [() => shot.idle(), () => {
                        check("VPN: every field needed", !card.ready);
                        type(1, "123456");
                    }], [() => card.ready, () => {
                        check("VPN: ready", card.ready);
                        card.join();
                        const a = net.answered[net.answered.length - 1];
                        check("VPN: answer by key", a && a.id === 6 && a.secrets.password === "pw" && a.secrets["x-dynamic-challenge-echo:Code"] === "123456", JSON.stringify(a));
                    }], [400, () => {
                        prompt.screenNames = ["DP-1", "DP-2", "DP-3"];
                        net.push({ id: 7, ssid: "Cafe", kind: "psk", retry: false, identity: "", uuid: "u7" });
                    }], [() => prompt.mapped && prompt.ask?.id === 7, () => {
                        check("a new ask on DP-1", prompt.mapped && prompt.screenName === "DP-1", prompt.screenName);
                        prompt.screenNames = ["DP-2", "DP-3"];
                    }], [() => prompt.screenName !== "DP-1", () => {
                        check("its monitor gone: the prompt moves to one that is there", prompt.mapped && prompt.screenName === "DP-2" && prompt.windowOn("DP-2"), [prompt.mapped, prompt.screenName]);
                        net.cancelSecret(7);
                    }]])
    }
}
