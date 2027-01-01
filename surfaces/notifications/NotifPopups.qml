import QtQuick
import Quickshell
import Quickshell.Wayland
import "kit/motion"
import "kit/qs"
import "popups.js" as P

// The popups' windows: one per monitor, each mapped only while a popup shows there (drift ·
// Notifications → Show on; each popup knows its monitors). Placed by Position: top right where the
// bar's popouts start, top centre under the bar, or bottom right; moved away from that edge by
// "Distance from the edge". They don't take the keyboard, so a game or a text field keeps it. On
// the Top layer, which Hyprland draws under a fullscreen window; popups that may show over one
// (critical ones, by default) switch them to the overlay layer for as long as they stay
// (Notifs.overlay). Popups held back by fullscreen wait in the list. A reply field takes the
// keyboard while it is open.
// "Bottom centre" has windows of its own (NotifDecks).
Variants {
    model: P.place(Config.conf.position, 0).deck ? [] : Quickshell.screens

    // window-exempt: one per monitor, mapped by the popups it holds (stack.busy), not opened and closed; the Variants drops it with its monitor
    PanelWindow {
        id: win

        required property var modelData
        // Room for the shadow around the cards.
        readonly property int pad: Sizes.spaceXL
        readonly property var place: stack.place
        // Above the edge at the bottom: "Distance from the edge" plus the dock where it shows.
        readonly property int bottomOffset: place.offset + Config.dock.room(modelData.name)
        // Where the bar's popouts start on this monitor, or the outer gap without a bar (Config).
        readonly property int top: Config.top(modelData.name)
        // The window starts `pad` above the cards for their shadow, never above the screen (an
        // outer gap of 0 without a bar): then the cards move down in it instead.
        readonly property int marginTop: Math.max(0, top - pad + place.offset)

        screen: modelData
        visible: stack.busy
        color: "transparent"
        anchors {
            top: place.top
            bottom: place.bottom
            right: place.right
        }
        margins.top: place.top ? marginTop : 0
        margins.bottom: place.bottom ? bottomOffset : 0
        implicitWidth: stack.width + (place.right ? Config.gap : pad) + pad
        // size-exempt: the popups' least room and a screen height for a window not placed yet
        implicitHeight: Math.max(200, (screen?.height ?? 1440) - top - (place.bottom ? bottomOffset : place.offset))
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "drift-notifications"
        WlrLayershell.layer: Notifs.overlay ? WlrLayer.Overlay : WlrLayer.Top
        // Except while a popup's reply field is open: then this monitor's window takes it
        // when clicked, until the field closes.
        WlrLayershell.keyboardFocus: Notifs.replyingKey !== "" && stack.replying ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        mask: Region {
            item: stack
        }

        // Repaints while a popup comes, goes or runs down, and a moment after a hover or a press
        // on one; a popup that stays until closed leaves the monitor still.
        KeepAlive {
            running: stack.moving
            area: stack
        }

        NotifStack {
            id: stack
            screen: win.modelData.name
            x: win.pad
            y: win.place.bottom ? win.height - Config.gap - height : win.top + win.place.offset - win.marginTop
        }
    }
}
