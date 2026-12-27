import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"
import "kit/qs/hypr.js" as Hypr
import "parts/dock"

// The OSD's state without a window: what it shows (`data`), on which monitors (`targets`),
// and how long. Open and close are SurfaceState's: shown only while the hold runs, unmapped
// when the card has left, or by its guard when the leave animation never ends. What triggers it is
// in Events.qml.
SurfaceState {
    id: root

    property var data: ({})
    property var targets: []
    // A new value: the cards' water moves to it, `arriving` when the popup is on its way in.
    signal refreshed(bool arriving)
    property alias events: events
    readonly property alias dockRoom: dockRoom

    Events {
        id: events
        onPopup: d => root.show(d)
    }

    // The monitors are asked when the popup comes: the focused one is whichever is focused now.
    function show(d) {
        const arriving = !root.shown;
        data = d;
        hold.restart();
        refreshed(arriving);
        hypr.run();
    }

    // The settings page's sample card, on the page's own monitor whatever Show on says.
    function preview(screen) {
        data = {
            kind: "speaker",
            level: 2,
            value: 0.5,
            label: "Volume",
            text: "50%"
        };
        hold.restart();
        refreshed(!root.shown);
        targets = [screen];
        root.open(screen);
    }

    // The monitors' answer came after the hold ran out: nothing to show any more (it mapped a
    // window that never showed and never went).
    function reveal(monitors, focused) {
        if (!hold.running)
            return;
        showOn.monitors = monitors;
        showOn.focused = focused;
        targets = showOn.names;
        root.open(focused);
    }

    // At "Bottom" the card sits above the dock where it shows.
    DockRoom {
        id: dockRoom
        appid: "driftosd"
    }

    ShowOn {
        id: showOn
        value: Config.conf.monitors
    }

    HyprQuery {
        id: hypr
        what: ["monitors"]
        onDone: r => {
            const ms = r?.monitors ?? [];
            root.reveal(ms, Hypr.focused(Hyprland.focusedMonitor?.name, ms));
        }
    }

    Timer {
        id: hold
        interval: Config.conf.staySeconds * 1000
        onTriggered: root.close("hold over")
    }
}
