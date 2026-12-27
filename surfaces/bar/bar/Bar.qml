import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../kit/qs"
import qs

// drift · Bar: the top bar with its popouts, on the monitors Settings → Bar → Show on names
// (every monitor by default). Notifications run in their own process (drift-notifications); the
// bell and the list read them through NotifLink.
Scope {
    id: root

    // IPC `bar popout <id>` (shell.qml): the focused monitor's bar opens that widget's popout.
    signal popout(string id)
    // One popout at a time, whatever monitor: a strip that opens one says so, the others
    // close theirs. A click, `bar popout` and Super+N all open one through the strip.
    signal popoutOpened(var strip)
    // A plain left click on monitor `screenName` (binds.lua): a popout on another monitor
    // closes, as on a click outside it on its own; the click goes on to what is under it.
    signal clickedOn(string screenName)

    Variants {
        model: Quickshell.screens

        GlobalShortcut {
            required property var modelData
            appid: "driftbar"
            name: "click-" + modelData.name
            onPressed: root.clickedOn(modelData.name)
        }
    }

    // Settings → Bar → Show on, kept current as monitors come and go and the focus moves.
    HyprMonitors {
        id: tracker
        events: true
    }
    ShowOn {
        id: outputs
        value: Config.conf.monitors
        tracker: tracker
    }
    // Settings → Bar → Hide the bar → Smart: where a window reaches into the strip.
    CoveredMonitors {
        id: smartCover
        active: Config.hideMode === "smart"
        strip: BarLook.gap + BarLook.thickness
    }

    Variants {
        model: outputs.pick(Quickshell.screens)

        Scope {
            id: monitor
            required property var modelData

            BarWindow {
                id: bar
                screen: monitor.modelData
                monitors: outputs.monitors
                focused: outputs.focused
                covered: smartCover.on(monitor.modelData.name)
            }

            PopoutLayer {
                strip: bar.strip
            }

            // Super+N dispatches hl.dsp.global("driftbar:notifications-<monitor>") for the monitor
            // under the pointer: the list opens in that monitor's bar.
            GlobalShortcut {
                appid: "driftbar"
                name: "notifications-" + monitor.modelData.name
                description: "Notifications"
                onPressed: bar.strip.toggleNotifications()
            }
            Connections {
                target: root
                function onPopout(id) {
                    if (monitor.modelData.name === tracker.focused)
                        bar.strip.togglePopoutOf(id);
                }
                function onPopoutOpened(strip) {
                    if (strip !== bar.strip && bar.strip.popout)
                        bar.strip.closePopout();
                }
                function onClickedOn(name) {
                    if (name !== monitor.modelData.name && bar.strip.popout)
                        bar.strip.closePopout();
                }
            }
            Connections {
                target: bar.strip
                function onPopoutChanged() {
                    if (bar.strip.popout)
                        root.popoutOpened(bar.strip);
                }
            }
        }
    }
}
