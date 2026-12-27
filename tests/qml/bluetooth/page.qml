import QtQuick
import Quickshell
import Quickshell.Io
import "kit/services" as K
import "parts/bluetooth" as Bt

// Headless test: drift · Bluetooth's settings page against fake_bluez.py on a private bus that
// stands in for the system bus (never the machine's BlueZ): a paired device's options (its name
// on this computer, trusted to connect by itself, battery), "Visible to other devices", and
// "Search" as a button with "Searching…" while it runs. Closing the page stops the search and
// hides the computer again. `drift test bluetooth` runs it.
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

        function find(root, pred) {
            if (!root)
                return null;
            if (pred(root))
                return root;
            for (const c of (root.children || [])) {
                const r = find(c, pred);
                if (r)
                    return r;
            }
            return null;
        }
        function named(name, root) {
            return find(root ?? loader.item, o => o.objectName === name);
        }
        function button(row, text) {
            return find(row, o => o.clicked !== undefined && o.text === text);
        }
        readonly property string phones: "00:11:22:33:44:01"
        function headphones() {
            return K.Bluetooth.devices.find(d => d.address === phones) ?? null;
        }

        // The fake's log (fake_bluez.py log).
        property string fakeOut: ""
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

        // A stand-in blueman-manager in the temp home (the "More" row's check).
        Process {
            id: fakeBin
            property bool done: false
            command: ["sh", "-c", "mkdir -p \"$HOME/fakebin\" && printf '#!/bin/sh\\n' >\"$HOME/fakebin/blueman-manager\" && chmod +x \"$HOME/fakebin/blueman-manager\""]
            onExited: code => done = code === 0
        }

        width: 600
        height: 1200

        Loader {
            id: loader
            width: 600
            sourceComponent: Bt.Settings {
                width: 600
            }
        }

        Component.onCompleted: go([
            {
                name: "the page lists the paired headphones",
                until: () => K.Bluetooth.enabled && !!t.named("btDevice:" + t.phones),
                then: () => {
                    const row = t.named("btDevice:" + t.phones);
                    check("its battery in its line", row.description === "Not connected · battery 80% · auto-connect", row.description);
                    check("options closed at start", !t.named("btName").visible);
                    check("not visible to other devices at start", !K.Bluetooth.discoverable && t.named("btVisible").visible && !t.named("btVisible").checked);
                    const search = t.named("btSearch");
                    check("Search is a button, not a switch", !!t.button(search, "Search") && !t.find(search, o => o.toggled !== undefined && o.checked !== undefined));
                    check("no explanation sentences on the page", !t.find(loader.item, o => o.visible && o.description !== undefined && o.collapsible !== undefined && o.description !== ""));
                    t.find(row, o => o.objectName === "btOptions").clicked();
                }
            },
            {
                name: "options open",
                until: () => t.named("btName").visible,
                then: () => {
                    check("name field holds its name", t.named("btName").text === "Headphones");
                    check("battery row", t.named("btBattery").visible && !!t.find(t.named("btBattery"), o => o.text === "80%"));
                    check("trusted, as paired", t.named("btTrusted").checked === true && t.headphones().trusted === true);
                    const f = t.named("btName");
                    f.text = "Living room";
                    f.editingFinished();
                }
            },
            {
                name: "rename",
                until: () => t.headphones()?.name === "Living room",
                then: () => {
                    check("the row shows the new name", t.named("btDevice:" + t.phones).text === "Living room");
                    t.named("btTrusted").edited(false);
                }
            },
            {
                name: "untrust",
                until: () => t.headphones()?.trusted === false,
                then: () => {
                    check("the switch follows", t.named("btTrusted").checked === false);
                    t.named("btTrusted").edited(true);
                }
            },
            {
                name: "trust again",
                until: () => t.headphones()?.trusted === true,
                then: () => {
                    const f = t.named("btName");
                    f.text = "";
                    f.editingFinished();
                }
            },
            {
                name: "an empty name is its own name again",
                until: () => t.headphones()?.name === "Headphones",
                then: () => t.named("btVisible").edited(true)
            },
            {
                name: "visible to other devices",
                until: () => K.Bluetooth.discoverable,
                then: () => {
                    check("its line names this computer", t.named("btVisible").checked && t.named("btVisible").description === "As Fake adapter", t.named("btVisible").description);
                    t.button(t.named("btSearch"), "Search").clicked();
                }
            },
            {
                name: "search",
                until: () => K.Bluetooth.searching && !!t.named("btFound:00:11:22:33:44:03"),
                then: () => {
                    const search = t.named("btSearch");
                    check("Searching… while it runs", search.text === "Searching…", search.text);
                    check("it counts what it found", /^\d+ found$/.test(search.description), search.description);
                    check("the button stops it", !!t.button(search, "Stop") && !t.button(search, "Search"));
                    t.button(search, "Stop").clicked();
                }
            },
            {
                name: "stop",
                until: () => !K.Bluetooth.searching,
                then: () => {
                    check("Search again, found list gone", !!t.button(t.named("btSearch"), "Search") && !t.named("btFound:00:11:22:33:44:03"));
                    t.button(t.named("btSearch"), "Search").clicked();
                }
            },
            {
                // Blueman is optional. A blueman-manager on PATH shows the "More" row, none hides it.
                name: "the More row shows where Blueman is installed",
                act: () => {
                    fakeBin.running = true;
                },
                until: () => !fakeBin.running && fakeBin.done,
                then: () => {
                    const c = loader.item.bluemanCheck;
                    c.environment = ({ PATH: Quickshell.env("HOME") + "/fakebin" });
                    c.running = true;
                }
            },
            {
                name: "with blueman-manager",
                until: () => !loader.item.bluemanCheck.running && loader.item.hasBlueman,
                then: () => {
                    check("More row shown", t.named("btMore").visible === true);
                    const c = loader.item.bluemanCheck;
                    c.environment = ({ PATH: "/nonexistent" });
                    c.running = true;
                }
            },
            {
                name: "without blueman-manager",
                until: () => !loader.item.bluemanCheck.running && !loader.item.hasBlueman,
                then: () => check("More row hidden", t.named("btMore").visible === false)
            },
            {
                name: "search again, then close the page",
                until: () => K.Bluetooth.searching,
                then: () => loader.active = false
            },
            {
                name: "closing stops the search and hides the computer",
                until: () => !K.Bluetooth.searching && !K.Bluetooth.discoverable
            },
            {
                name: "the fake saw it",
                act: () => t.fake(["log"]),
                until: () => !pokeProc.running && t.fakeOut !== "",
                then: () => {
                    const log = JSON.parse(t.fakeOut);
                    const sets = log.filter(e => e.event === "set");
                    check("alias set, then cleared", sets.filter(e => e.key === "Alias").map(e => e.value).join(",") === "Living room,Headphones", JSON.stringify(sets));
                    check("the search BlueZ ran stopped when the page closed", log.filter(e => e.event === "search").pop()?.on === false, JSON.stringify(log.filter(e => e.event === "search")));
                    check("discoverable on, then off", sets.filter(e => e.key === "Discoverable").map(e => e.value).join(",") === "true,false", JSON.stringify(sets));
                }
            }
        ])
    }
}
