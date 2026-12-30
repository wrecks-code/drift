import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Widgets
import "../kit/qs"
import "../kit/bar/tray.js" as Tray
import "../kit/qs/hypr.js" as Hypr
import qs

// One tray item's icon. Left click activates it (or opens its menu when it only has one), or closes its
// window when the app lives in the tray and the window is in view,
// middle click is its secondary action, right click opens its menu, the wheel scrolls it. Resting on it shows its name.
Item {
    id: icon

    required property var item
    // Opens this item's menu in a popout under `anchor`.
    signal menuRequested(var item, Item anchor)

    readonly property int size: BarLook.look.barIcon

    implicitWidth: size + Sizes.spaceSM
    implicitHeight: size

    readonly property string name: Tray.name(item)

    HoverHandler {
        id: hover
    }
    // Its name in the shared tooltip, in a window of its own under the bar.
    TipWindow {
        owner: icon
        shown: hover.hovered
        text: icon.name
    }

    // No picture: the item's first letter, so it is still there to click.
    AppIcon {
        id: image
        anchors.centerIn: parent
        size: icon.size
        source: Tray.iconSource(icon.item?.icon)
        name: String(icon.item?.id || "?")
        asynchronous: true
        color: BarLook.look.textColor
        fontFamily: BarLook.look.fontFamily
    }

    // An item without a menu of its own (a Wine app through xembedsniproxy) is asked for it:
    // ContextMenu(x, y) at the icon, which Quickshell does not expose (drift-tray-contextmenu).
    Process {
        id: ownMenu
    }
    function openOwnMenu() {
        const p = icon.mapToGlobal(icon.width / 2, icon.height / 2);
        ownMenu.command = [Paths.tool("drift-tray-contextmenu"), String(item.id), String(Math.round(p.x)), String(Math.round(p.y))];
        ownMenu.running = true;
    }

    // Left click: Hyprland says whether the app's window is open and in view (tray.js).
    function press() {
        windows.run();
    }
    HyprQuery {
        id: windows
        what: ["clients", "monitors"]
        onDone: r => {
            const app = Tray.appId(icon.item);
            const known = DriftSession.value("trayApps", []);
            const does = Tray.click(app, r?.clients, [].concat(...(r?.monitors ?? []).map(m => Hypr.shownWorkspaces(m))), known);
            if (r && does.lives && !known.includes(app))
                DriftSession.set("trayApps", known.concat([app]));
            if (does.close.length === 0)
                icon.item?.activate();
            for (const address of does.close)
                Hyprland.dispatch(`hl.dsp.window.close({ window = "address:${address}" })`);
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => {
            const it = icon.item;
            if (!it)
                return;
            // Right click opens the item's menu, headed by the hide or show button. An item with
            // no menu of its own gets its own app menu instead; Shift+right click (or a long
            // press) still opens Drift's header menu for it, so it can be hidden.
            if (mouse.button === Qt.MiddleButton)
                it.secondaryActivate();
            else if (mouse.button === Qt.RightButton && !it.hasMenu && !(mouse.modifiers & Qt.ShiftModifier))
                icon.openOwnMenu();
            else if (mouse.button === Qt.RightButton || (it.onlyMenu && it.hasMenu))
                icon.menuRequested(it, icon);
            else
                icon.press();
        }
        // A long press (a touchscreen has no right button) opens the menu like the right click.
        onPressAndHold: {
            if (icon.item)
                icon.menuRequested(icon.item, icon);
        }
        onWheel: wheel => {
            const horizontal = Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y);
            icon.item?.scroll(horizontal ? wheel.angleDelta.x : wheel.angleDelta.y, horizontal);
        }
    }
}
