import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"
import "parts/wifi"
import "parts/bluetooth"

// The prompt cards laid out on real-shaped content: the Wi-Fi and VPN password card and the
// Bluetooth pairing card, each in every kind of ask, named like real windows
// (tests/fixtures/real/window-titles.json: 300 characters, right-to-left, CJK, emoji, markup). The
// real SecretAsk and PairAsk read an ask from a plain service object (the queue the services fill).
// The cards have no Size; `drift test surfacelayout` (surfacelayout2x) runs it at QT_SCALE_FACTOR 1 (2); the checks
// are layout.js's (LayoutCheck.qml).
ShellRoot {
    FloatingWindow {
        implicitWidth: 1600
        implicitHeight: 1000
        color: "black"

        SecretCard {
            id: secretCard
            x: 40
            y: 40
            asker: secret
            focusOnShow: false
            width: implicitWidth
            height: implicitHeight
        }
        PairCard {
            id: pairCard
            x: 800
            y: 40
            asker: pair
            focusOnShow: false
            width: implicitWidth
            height: implicitHeight
        }
    }

    SecretAsk {
        id: secret
        service: t.wifi
    }
    PairAsk {
        id: pair
        service: t.bluetooth
    }

    FileView {
        id: titles
        path: Quickshell.env("DRIFT_FIXTURES") + "/window-titles.json"
        blockLoading: true
    }

    TestRun {
        id: run
        patience: 30000
    }

    LayoutCheck {
        id: check
        runner: run
        where: "prompts, scale " + (Quickshell.env("QT_SCALE_FACTOR") || "1")
    }

    Item {
        id: t

        // What the Network and Bluetooth services hold: their queue and its oldest ask.
        property var wifi: ({ secretAsk: null, secretAsks: [] })
        property var bluetooth: ({ pairAsk: null, pairAsks: [] })

        readonly property var names: JSON.parse(titles.text()).filter(n => n !== "")
        readonly property var secrets: [].concat(...names.map((n, i) => [
                { id: "s" + i, kind: "psk", ssid: n },
                { id: "r" + i, kind: "psk", ssid: n, retry: true },
                { id: "e" + i, kind: "eap", ssid: n, identity: n },
                { id: "k" + i, kind: "key", ssid: n },
                { id: "v" + i, kind: "vpn", name: n, line: n, fields: [{ key: "user", label: n, secret: false, value: n }, { key: "otp", label: "One-time code" }] }
            ]))
        readonly property var pairs: [].concat(...names.map((n, i) => ["show-passkey", "show-pin", "confirm", "pin", "passkey", "authorize", "service"].map(kind => ({
                    id: kind + i,
                    kind: kind,
                    name: n,
                    icon: "headphones",
                    code: kind === "show-pin" ? "0000" : "123456",
                    entered: kind === "show-passkey" ? 2 : 0,
                    uuid: n
                }))))

        // One ask on screen: the one before gone (as its Overlay would call finish()), then this one shown.
        function secretShows(ask) {
            return [() => {
                    t.wifi = { secretAsk: null, secretAsks: [] };
                    secret.finish();
                    t.wifi = { secretAsk: ask, secretAsks: [ask] };
                }, [() => secret.shown && secret.ask?.id === ask.id && check.settled(secretCard), () => check.measure(secretCard, "Wi-Fi " + ask.kind + " " + ask.id)]];
        }
        function pairShows(ask) {
            return [() => {
                    t.bluetooth = { pairAsk: null, pairAsks: [] };
                    pair.finish();
                    t.bluetooth = { pairAsk: ask, pairAsks: [ask] };
                }, [() => pair.shown && pair.ask?.id === ask.id && check.settled(pairCard), () => check.measure(pairCard, "Bluetooth " + ask.kind + " " + ask.id)]];
        }
        Component.onCompleted: {
            let list = [];
            for (const ask of t.secrets)
                list = list.concat(t.secretShows(ask));
            for (const ask of t.pairs)
                list = list.concat(t.pairShows(ask));
            run.steps(list.concat([() => check.report(t.secrets.length + t.pairs.length)]));
        }
    }
}
