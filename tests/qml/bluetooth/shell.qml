import QtQuick
import Quickshell
import Quickshell.Io
import "kit/services" as K
import "parts/bluetooth"
import "parts/quickSettings"

// Headless test: Bluetooth pairing end to end without a window. The kit's Bluetooth service runs
// drift-bt-agent ("pairing" module), Quickshell's Bluetooth module and the agent both talk to
// fake_bluez.py on a private bus that stands in for the system bus (never the machine's BlueZ).
// Quick Settings' Bluetooth page searches and pairs; the prompt's state and card answer each
// kind of request: a code to type on a keyboard, a code to compare, a PIN, a code to type here,
// an old keyboard's PIN, a device pairing from its side, a service, BlueZ's Cancel, the timeout.
// `drift test bluetooth` runs it.
ShellRoot {

    TestRun {
        id: run
        patience: 8000
    }
    Item {
        id: t
        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        // Each step: { name, act, until (waited for, 8 s at most), then }, run by TestRun's steps.
        function go(list) {
            run.steps([].concat(...list.map(s => [() => s.act?.(), [() => !s.until || s.until(), () => {
                            if (s.until && !s.until())
                                run.check(s.name + ": timed out", false);
                            s.then?.();
                        }]])));
        }

        function byName(root, name) {
            const walk = it => {
                if (it.objectName === name)
                    return it;
                for (const c of it.children) {
                    const r = walk(c);
                    if (r)
                        return r;
                }
                return null;
            };
            return walk(root);
        }
        function row(address) {
            return byName(page, "btRow:" + address);
        }
        function device(name) {
            return K.Bluetooth.devices.find(d => d.name === name) ?? null;
        }

        // The fake's pokes (fake_bluez.py <cmd> …) and its log.
        property string fakeOut: ""
        property var fakeLog: []
        function fake(args) {
            fakeOut = "";
            pokeProc.command = ["/usr/bin/python3", Quickshell.env("DRIFT_FAKE_BLUEZ")].concat(args);
            pokeProc.running = true;
        }
        Process {
            id: pokeProc
            stdout: StdioCollector {
                onStreamFinished: t.fakeOut = text.trim()
            }
        }
        // A step that reads the fake's log, then checks it.
        function logStep(name, ok) {
            return {
                name: name,
                act: () => fake(["log"]),
                until: () => !pokeProc.running && fakeOut !== "",
                then: () => {
                    fakeLog = JSON.parse(fakeOut);
                    ok(fakeLog);
                }
            };
        }
        function replies(log, method, device) {
            return log.filter(e => e.event === "reply" && e.method === method && e.device === device);
        }
        // A step that clicks a found device's row on the page.
        function pairFromPage(name, address, kind) {
            return [{
                    name: name + ": search",
                    act: () => page.adding = true,
                    until: () => !!row(address)
                }, {
                    name: name + ": prompt",
                    act: () => row(address).clicked(),
                    until: () => prompt.shown && prompt.ask?.kind === kind
                }];
        }

        width: 440
        height: 800

        readonly property K.ServiceRef pairing: K.ServiceRef {
            service: K.Bluetooth
            modules: ["pairing"]
        }

        PairAsk {
            id: prompt
            service: K.Bluetooth
            monitorName: () => "DP-1"
            // As the Overlay does once the card has left.
            onShownChanged: if (!shown && mapped)
                Qt.callLater(finish)
        }
        Shot {
            id: shot
        }
        PairCard {
            id: card
            asker: prompt
            width: implicitWidth
            height: implicitHeight
        }
        BluetoothPage {
            id: page
            y: 400
            width: 400
        }

        Component.onCompleted: go([
            {
                name: "agent registers",
                until: () => K.Bluetooth.agentReady && K.Bluetooth.available && K.Bluetooth.pairedDevices.length === 1,
                then: () => {
                    check("closed at start", !prompt.mapped && !prompt.shown);
                    check("closed: no window on any monitor", typeof prompt.windowOn === "function" && ["DP-1", "DP-2", "DP-3"].every(n => prompt.windowOn(n) === false));
                    check("the paired headphones are listed", t.byName(page, "btRow:00:11:22:33:44:01")?.text === "Headphones");
                    check("Pair new device offered", t.byName(page, "btPairNew")?.visible === true);
                }
            },
            logStep("registration", log => {
                check("registers with KeyboardDisplay", log.some(e => e.event === "register" && e.capability === "KeyboardDisplay"), JSON.stringify(log));
                check("is the default agent", log.some(e => e.event === "default" && e.ok));
            }),
            ...pairFromPage("keyboard", "00:11:22:33:44:02", "show-passkey"),
            {
                name: "keyboard: the code to type",
                then: () => {
                    check("page searches while it lists found devices", K.Bluetooth.searching && page.adding);
                    check("found devices listed, no paired ones", !!row("00:11:22:33:44:06") && !row("00:11:22:33:44:01"));
                    check("on the pointer's monitor", prompt.screenName === "DP-1", prompt.screenName);
                    check("keyboard title", prompt.title === "Pair Keyboard", prompt.title);
                    check("keyboard line", prompt.line === "Type this code on Keyboard, then press Enter.", prompt.line);
                    check("zero-padded code in two groups", prompt.code === "004 821", prompt.code);
                    check("nothing typed yet", prompt.entered === 0);
                    check("no Pair button, no field: it only waits", prompt.yesLabel === "" && !prompt.field && !card.ready);
                    check("the row says it is pairing", row("00:11:22:33:44:02")?.description === "Pairing…", row("00:11:22:33:44:02")?.description);
                    check("trusted before pairing", device("Keyboard")?.trusted === true);
                    fake(["type", "00:11:22:33:44:02", "3"]);
                }
            },
            {
                name: "keyboard: keys typed on it",
                until: () => prompt.entered === 3 && !pokeProc.running,
                then: () => fake(["finish", "00:11:22:33:44:02"])
            },
            {
                name: "keyboard: paired",
                until: () => !prompt.mapped && device("Keyboard")?.paired === true && device("Keyboard")?.connected === true,
                then: () => {
                    check("the page is back on the paired list", !page.adding && !!row("00:11:22:33:44:02") && !!row("00:11:22:33:44:01"));
                }
            },
            {
                name: "search stops with the list",
                until: () => !K.Bluetooth.searching
            },
            ...pairFromPage("phone", "00:11:22:33:44:03", "confirm"),
            {
                name: "phone: compare and pair",
                act: () => {
                    check("phone code", prompt.code === "000 007" && prompt.line === "Pair only if Phone shows the same code.", prompt.code + " " + prompt.line);
                    check("phone: Pair and Cancel", prompt.yesLabel === "Pair" && prompt.noLabel === "Cancel" && card.ready);
                    card.yes();
                },
                until: () => device("Phone")?.paired === true && !prompt.mapped
            },
            ...pairFromPage("car kit", "00:11:22:33:44:05", "pin"),
            {
                name: "car kit: PIN",
                act: () => {
                    check("PIN field", prompt.field?.label === "PIN" && !card.ready);
                    check("another device after a yes: no wrong answer", !card.wrong.visible && prompt.wrong === "", prompt.wrong);
                    card.input.text = "00 0";
                    check("a space is no PIN", !card.ready && !prompt.submit("00 0"));
                    card.input.text = "0000";
                    shot.take(card, "bluetooth-pin");
                },
                until: () => !shot.item
            },
            {
                name: "car kit: PIN sent",
                act: () => {
                    check("0000 can go", card.ready);
                    card.input.accepted();
                },
                until: () => device("Car kit")?.paired === true && !prompt.mapped
            },
            ...pairFromPage("watch", "00:11:22:33:44:06", "passkey"),
            {
                name: "watch: code typed here",
                act: () => {
                    check("code field", prompt.field?.label === "Code" && prompt.line === "Enter the code that Watch shows.", prompt.line);
                    card.input.text = "12ab";
                    check("letters are no code", !card.ready);
                    card.input.text = "1234567";
                    check("six digits at most", card.input.text === "123456" && card.ready, card.input.text);
                    card.yes();
                },
                until: () => device("Watch")?.paired === true && !prompt.mapped
            },
            ...pairFromPage("old keyboard", "00:11:22:33:44:04", "show-pin"),
            {
                name: "old keyboard: cancel",
                act: () => {
                    check("old keyboard PIN", prompt.code === "093 412" && prompt.line === "Type this PIN on Old keyboard, then press Enter.", prompt.code);
                    prompt.refuse();
                },
                until: () => !prompt.mapped && device("Old keyboard")?.pairing === false
            },
            {
                name: "tablet: back to the search",
                act: () => page.adding = true,
                until: () => !!row("00:11:22:33:44:07")
            },
            {
                name: "tablet: prompt",
                act: () => row("00:11:22:33:44:07").clicked(),
                until: () => prompt.shown && prompt.ask?.kind === "confirm",
                then: () => prompt.refuse()
            },
            {
                name: "tablet: refused",
                until: () => !prompt.mapped && device("Tablet")?.pairing === false,
                then: () => {
                    check("refused device not paired", device("Tablet")?.paired === false);
                    page.adding = false;
                }
            },
            logStep("answers reached BlueZ", log => {
                check("phone confirmed", replies(log, "RequestConfirmation", "Phone")[0]?.error === null, JSON.stringify(replies(log, "RequestConfirmation", "Phone")));
                check("car kit got the PIN", replies(log, "RequestPinCode", "Car kit")[0]?.value === "0000", JSON.stringify(replies(log, "RequestPinCode", "Car kit")));
                check("watch got the code", replies(log, "RequestPasskey", "Watch")[0]?.value === 123456, JSON.stringify(replies(log, "RequestPasskey", "Watch")));
                check("old keyboard: canceling stops the pairing", log.some(e => e.event === "cancelPairing" && e.device === "Old keyboard"));
                check("tablet: no is Rejected", replies(log, "RequestConfirmation", "Tablet")[0]?.error === "org.bluez.Error.Rejected", JSON.stringify(replies(log, "RequestConfirmation", "Tablet")));
                check("devices answered for are trusted by the agent", ["Phone", "Car kit", "Watch"].every(n => log.some(e => e.event === "trusted" && e.device === n && e.by === "agent")));
                check("a refused device is not trusted by the agent", !log.some(e => e.event === "trusted" && e.device === "Tablet" && e.by === "agent"));
                check("paired devices connect", ["Keyboard", "Phone", "Car kit", "Watch"].every(n => log.some(e => e.event === "connect" && e.device === n)));
                check("search stopped when the list closed", log.filter(e => e.event === "search").pop()?.on === false);
            }),
            {
                name: "a device pairs from its side",
                act: () => fake(["authorize", "00:11:22:33:44:07"]),
                until: () => prompt.shown && prompt.ask?.kind === "authorize",
                then: () => {
                    check("authorize title", prompt.title === "Tablet wants to pair", prompt.title);
                    check("authorize line", prompt.line === "Pair only if you started pairing on Tablet.", prompt.line);
                    card.yes();
                }
            },
            {
                name: "a service asks",
                act: () => fake(["service", "00:11:22:33:44:01", "0000110b-0000-1000-8000-00805f9b34fb"]),
                until: () => prompt.shown && prompt.ask?.kind === "service",
                then: () => {
                    check("service title", prompt.title === "Allow Headphones?", prompt.title);
                    check("service in words", prompt.line === "Headphones wants to use audio.", prompt.line);
                    check("service buttons", prompt.yesLabel === "Allow" && prompt.noLabel === "Don't allow");
                    prompt.refuse();
                }
            },
            {
                name: "BlueZ cancels",
                act: () => fake(["stall", "00:11:22:33:44:07"]),
                until: () => prompt.shown && prompt.ask?.kind === "confirm" && !pokeProc.running,
                then: () => fake(["cancel"])
            },
            {
                name: "Cancel closes the prompt",
                until: () => !prompt.mapped && !pokeProc.running
            },
            {
                name: "a request nobody answers",
                act: () => fake(["stall", "00:11:22:33:44:07"]),
                until: () => prompt.shown
            },
            {
                name: "the timeout closes the prompt",
                until: () => !prompt.mapped
            },
            {
                name: "Escape",
                act: () => fake(["authorize", "00:11:22:33:44:07"]),
                until: () => prompt.shown,
                then: () => prompt.close()
            },
            {
                name: "Escape closes",
                until: () => !prompt.mapped
            },
            logStep("incoming answers", log => {
                const auth = replies(log, "RequestAuthorization", "Tablet");
                check("authorize: yes", auth[0]?.error === null, JSON.stringify(auth));
                check("authorize: Escape is Canceled", auth[1]?.error === "org.bluez.Error.Canceled", JSON.stringify(auth));
                check("service: no is Rejected", replies(log, "AuthorizeService", "Headphones")[0]?.error === "org.bluez.Error.Rejected");
                const stalled = replies(log, "RequestConfirmation", "Tablet").slice(1);
                check("Cancel and the timeout answer Canceled", stalled.length === 2 && stalled.every(e => e.error === "org.bluez.Error.Canceled"), JSON.stringify(stalled));
            }),
            {
                name: "another agent starts",
                act: () => fake(["other"]),
                until: () => K.Bluetooth.otherAgents.length === 1 && !K.Bluetooth.agentReady,
                then: () => check("names it", K.Bluetooth.otherAgents[0] === "blueman-applet")
            },
            logStep("steps aside", log => check("unregisters", log.filter(e => e.event === "unregister").length === 1))
        ])
    }
}
