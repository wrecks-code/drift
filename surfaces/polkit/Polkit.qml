import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Polkit
import Quickshell.Wayland
import "kit/qs"
import "kit/qs/notify.js" as Notify

// drift · Password Dialog: the session's polkit agent. Every request (pkexec, a mount that needs
// root, a setting that needs root) shows the card on the monitor under the pointer, which takes
// the keyboard there. Escape, Cancel or a click outside cancel the request in every state; a
// wrong password keeps it open. Requests polkit queues come one after another. Should the dialog
// itself ever stop answering, Ctrl+Alt+Delete (Hyprland, hypr/drift/binds.lua) restarts it.
Scope {
    id: scope

    readonly property alias request: request
    readonly property alias agent: agent

    PolkitState {
        id: request
        onStuck: text => Quickshell.execDetached(Notify.args({ icon: "dialog-password", summary: "Password request closed", body: text }))
    }

    // A monitor that has a window: the one asked for, else the focused one, else the first.
    function screenFor(name) {
        const has = n => Quickshell.screens.some(s => s.name === n);
        return name && has(name) ? name : request.fallbackScreen();
    }

    function show(name) {
        if (agent.isActive && agent.flow && request.flow !== agent.flow)
            request.begin(agent.flow, scope.screenFor(name));
    }

    PolkitAgent {
        id: agent
        // On the monitor under the pointer; the focused one if Hyprland does not answer in time.
        onAuthenticationRequestStarted: request.atPointer(name => scope.show(name))
        onIsActiveChanged: if (!isActive)
            request.leave()
        onIsRegisteredChanged: console.info("drift-polkit: " + (isRegistered ? "registered as the polkit agent" : "not registered (another agent holds the session?)"))
    }

    Variants {
        model: Quickshell.screens

        Overlay {
            id: win
            owner: request
            WlrLayershell.namespace: "drift-polkit"
            motion: Config.motion
            dim: Config.dim
            boxWidth: card.implicitWidth
            boxHeight: card.implicitHeight
            moving: card.moving

            Card {
                id: card
                // Not `request: request`: inside the Variants that names the card's own
                // property, so every card had no request (Cancel, Authenticate, Escape and
                // typing did nothing; only a click outside, Overlay's own, reached it).
                request: scope.request
                anchors.fill: parent
                focusOnShow: win.active
                onDetailsChanged: win.kick()
            }
        }
    }
}
