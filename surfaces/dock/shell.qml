import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"

SurfaceShell {
    // lastIpcObject (geometry, fullscreen, focus history) only updates on refresh.
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (!refresh.running)
                refresh.start();
        }
    }
    Timer {
        id: refresh
        interval: 60
        onTriggered: Hyprland.refreshToplevels()
    }
    // Dragging or resizing a floating window raises no event: poll, but only while a dock in
    // hide mode "smart" has one on its workspace (kit/qs/hypr.js floatingOn).
    Timer {
        interval: 750
        running: docks.instances.some(d => d.followsGeometry)
        repeat: true
        onTriggered: Hyprland.refreshToplevels()
    }
    // The windows' own JSON (lastIpcObject: monitor, workspace) right at the start: without it
    // a dock started while windows already exist puts every window on the wrong monitor (seen
    // after a restart). Never Hyprland.refreshMonitors() or refreshWorkspaces() here:
    // asked before Quickshell's own first read, they cancel it and Quickshell then never makes
    // its monitor and workspace objects (kit/qs/hypr.js).
    Component.onCompleted: {
        Hyprland.refreshToplevels();
    }

    // "Show on": the docks follow the setting live, also while monitors come and go or the
    // focus moves (kit/qs HyprMonitors).
    HyprMonitors {
        id: tracker
        events: true
    }
    ShowOn {
        id: showOn
        value: Config.conf.monitors
        tracker: tracker
    }
    readonly property var dockScreens: Quickshell.screens.filter(s => showOn.names.includes(s.name))

    Variants {
        id: docks
        model: dockScreens
        Dock {}
    }

    // The launcher signals over Hyprland globals (Hyprland.dispatch, a socket write) instead of
    // spawning `qs ipc` (~17 ms), so the dock moves in the same frame as the launcher.
    // A dispatched global arrives as "pressed" only; every handler is idempotent anyway.
    Variants {
        model: Quickshell.screens
        GlobalShortcut {
            required property var modelData
            appid: "driftdock"
            name: "launcher-open-" + modelData.name
            onPressed: DockState.hold("launcher", modelData.name, 60)
        }
    }
    GlobalShortcut {
        appid: "driftdock"
        name: "launcher-closing"
        onPressed: DockState.launcherClosing = DockState.launcherOpen
    }
    GlobalShortcut {
        appid: "driftdock"
        name: "launcher-release"
        onPressed: DockState.release("launcher")
    }
    // A click the open search took: the docks over it at that moment look where the
    // pointer is and start the app there.
    property var clickedOver: []
    GlobalShortcut {
        appid: "driftdock"
        name: "launcher-click"
        onPressed: {
            clickedOver = docks.instances.filter(d => d.overLauncher);
            if (clickedOver.length > 0)
                pointer.run();
        }
    }
    HyprQuery {
        id: pointer
        what: ["cursorpos"]
        onDone: r => {
            const docksThen = clickedOver;
            clickedOver = [];
            if (r)
                for (const d of docksThen)
                    d.clickAt(r.cursorpos.x, r.cursorpos.y);
        }
    }

    // A bottom popup's DockRoom started: tell it where the dock is up.
    GlobalShortcut {
        appid: "driftdock"
        name: "report"
        onPressed: {
            for (const d of docks.instances)
                d.announce(d.shown);
        }
    }

    // qs -c dock ipc call dock hold <who> <monitor or ""> <seconds>
    SurfaceIpc {
        target: "dock"
        function hold(who: string, screen: string, seconds: int): void {
            DockState.hold(who, screen, seconds);
        }
        function release(who: string): void {
            DockState.release(who);
        }
    }
}
