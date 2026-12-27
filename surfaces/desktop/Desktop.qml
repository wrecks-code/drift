import QtQuick
import Quickshell
import Quickshell.Wayland
import "kit/motion"
import "kit/qs"
import "desktop.js" as D

// drift · Desktop: the right-click menu on the empty desktop. hypr/drift/binds.lua passes
// every plain right click on to what is under the pointer and fires driftdesktop:toggle-<monitor>;
// one ask of Hyprland (desktop.js) says whether only the wallpaper (or Landing) is there, and the
// menu opens at the pointer. It has no window until then: a click catcher on the Bottom layer would
// sit under Landing, which covers every empty workspace, and keep a full-screen window per monitor
// mapped (docs/MEMORY.md). Escape, a click outside, a workspace switch or a new window close it.
// The state is DesktopState.qml, the menu Card.qml.
Scope {
    id: scope

    // For its test (tests/shell.qml) and IPC.
    readonly property bool shown: root.shown
    readonly property bool mapped: root.mapped
    readonly property rect panelBox: root.panelBox

    function toggleHere() {
        root.askHyprland();
    }
    function openAt(name, x, y) {
        root.openAt(name, x, y);
    }
    function answer(hit) {
        root.answer(hit);
    }
    function close() {
        root.close("IPC");
    }

    DesktopState {
        id: root
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: win

            required property var modelData
            readonly property bool main: modelData.name === root.screenName
            readonly property var spot: D.place(root.at.x, root.at.y, panel.width, panel.height, width, height, Sizes.spaceS)

            screen: modelData
            visible: root.windowOn(modelData.name)
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "drift-desktop"
            WlrLayershell.keyboardFocus: root.shown && main ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            KeepAlive {
                running: win.main && panel.moving
                area: win.main ? panel : null
            }

            // A left or middle click outside closes it; a right click is binds.lua's (answer()).
            // No Scrim: the menu stands over the desktop as a context menu does.
            ClickOutside {
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                onClicked: mouse => {
                    if (mouse.button !== Qt.RightButton)
                        root.close("a click outside");
                }
            }

            FocusScope {
                id: keys
                anchors.fill: parent
                focus: win.main && root.shown
                Keys.onEscapePressed: root.close("Escape")

                // Every opening starts with no row picked, not on the row picked the last time: the
                // panel takes the focus (on the scope itself it would go back to that row).
                Connections {
                    target: root
                    function onShownChanged() {
                        if (root.shown && win.main)
                            panel.forceActiveFocus();
                    }
                }

                Binding {
                    when: win.main
                    target: root
                    property: "panelBox"
                    value: Qt.rect(win.spot.x, win.spot.y, panel.width, panel.height)
                }

                // Clicks on the panel stay on it.
                MouseArea {
                    x: win.spot.x
                    y: win.spot.y
                    width: panel.width
                    height: panel.height
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                }

                Card {
                    id: panel
                    state: root
                    main: win.main
                    x: win.spot.x
                    y: win.spot.y + lift
                    transformOrigin: ({ topLeft: Item.TopLeft, topRight: Item.TopRight, bottomLeft: Item.BottomLeft, bottomRight: Item.BottomRight })[win.spot.origin]
                }
            }
        }
    }
}
