import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"

// The OSD's card laid out on real-shaped content: the one look, at Size
// Small, Normal and Large, a player named like real windows (tests/fixtures/real/window-titles.json),
// volume, muted, brightness, a lock key and track changes.
// The card as surfaces/osd/Osd.qml shows it, in a plain window. `drift test surfacelayout` runs it
// at QT_SCALE_FACTOR 1 and 2; the checks are layout.js's (LayoutCheck.qml).
ShellRoot {
    FloatingWindow {
        implicitWidth: 1600
        implicitHeight: 300
        color: "black"

        Card {
            id: card
            anchors.centerIn: parent
        }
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
        where: "OSD, scale " + (Quickshell.env("QT_SCALE_FACTOR") || "1")
    }

    Item {
        id: t

        readonly property var infos: [
            { kind: "speaker", level: 2, value: 0.82, label: "Volume", text: "82%" },
            { kind: "speaker", level: 0, value: 0.82, label: "Volume", text: "Muted", flag: true },
            { kind: "sun", level: 2, value: 1, label: "Brightness", text: "100%" },
            { kind: "keyboard", value: -1, text: "Caps Lock on" }
        ].concat(JSON.parse(titles.text()).filter(n => n !== "").map(n => ({ kind: "speaker", level: 2, value: 0.5, label: "Player volume", title: n, text: "50%" })))
            // A track change, titled like real windows: the player, the title, the artist.
            .concat(JSON.parse(titles.text()).filter(n => n !== "").slice(0, 3).map(n => ({ kind: "track", value: -1, label: "Music Player", title: n, artist: n.split(" ").slice(0, 3).join(" ") })))
        // Every info at every size, one after the other: shown, laid out, measured.
        function shows(size, i, info) {
            return [() => {
                    card.size = size;
                    card.info = info;
                }, [() => card.info === info && check.settled(card), () => check.measure(card, size + " #" + i)]];
        }
        Component.onCompleted: {
            let list = [];
            for (const size of ["small", "normal", "large"])
                for (const [i, info] of t.infos.entries())
                    list = list.concat(t.shows(size, i, info));
            run.steps(list.concat([() => check.report(3 * t.infos.length)]));
        }
    }
}
