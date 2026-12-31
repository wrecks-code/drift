import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import "../../kit/qs"
import "../../kit/qs/settings.js" as DS
import "defaults.js" as D
import "wrap.js" as W

// drift · Keyboard & Mouse's "Wrap around at the outer edges", run by the Drift bar (once, not per
// monitor): a 1 px strip on the layout's left and right edge moves the pointer that touches it to
// the other one. Nothing runs in between. A held button keeps the pointer with its window, so
// dragging doesn't wrap, and a monitor with a fullscreen window has no strip (games).
Scope {
    id: root

    readonly property bool on: DS.read(DriftSettings.store("driftInput"), D.defaults).wrapPointer
    readonly property var screens: Quickshell.screens.map(s => ({ name: s.name, x: s.x, y: s.y, width: s.width, height: s.height }))

    function wrap(side, y) {
        const to = W.target(screens, side, y);
        Hyprland.dispatch(`hl.dsp.cursor.move({ x = ${to.x}, y = ${to.y} })`);
    }

    // window-exempt: a 1 px strip on the edge, mapped while the setting is on; it never opens or closes
    component Edge: PanelWindow {
        id: edge

        required property var modelData
        required property string side

        screen: modelData
        visible: root.on && W.hasEdge(root.screens, modelData.name, side) && !FullscreenMonitors.on(modelData.name)
        color: "transparent"
        implicitWidth: 1
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "drift-pointer-wrap"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        anchors {
            top: true
            bottom: true
            left: side === "left"
            right: side === "right"
        }

        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            onEntered: root.wrap(edge.side, edge.modelData.y + mouseY)
        }
    }

    Variants {
        model: Quickshell.screens
        Edge {
            side: "left"
        }
    }
    Variants {
        model: Quickshell.screens
        Edge {
            side: "right"
        }
    }
}
