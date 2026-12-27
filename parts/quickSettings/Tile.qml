import QtQuick
import "../../kit/qs"

// A Quick Settings tile: icon, name and what it is doing. On is a filled tile with a filled icon
// and a bold name, off an outlined one, and the second line says it in words. A click on the tile
// switches it; tiles with more (`more`) have a chevron at the right end that opens their page.
// Tab reaches the tile, then its chevron; Enter or Space do what a click does. A right
// click (or the Menu key) opens the tile's page in drift · Settings, `settingsPage`.
// `editing` (the popout's edit mode): a click switches nothing, the chevron's place holds a
// remove mark, Delete removes the tile and Ctrl+arrow moves it a place (as the settings page's
// reorder rows do).
Rectangle {
    id: tile

    property string iconName: ""
    property string title: ""
    property string status: ""
    property bool on: false
    property bool more: false
    // The drift · Settings page a right click opens (a store id: "driftWifi"); "" for none.
    property string settingsPage: ""
    property bool editing: false

    signal toggled
    signal opened
    signal settingsRequested
    signal removeRequested
    signal moveRequested(int by)

    // What a tap at `x` (tile coordinates) does: the chevron opens the page, the rest switches the
    // tile. One decision for the whole tile, so a tap on the chevron cannot also switch it.
    function tapAt(x) {
        if (tile.editing)
            return;
        if (tile.more && x >= chevron.x)
            tile.opened();
        else
            tile.toggled();
    }

    function pressedKey(event, act) {
        if (Press.activates(event)) {
            act();
            event.accepted = true;
        }
    }

    function editKey(event) {
        if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace) {
            tile.removeRequested();
            event.accepted = true;
        } else if (event.modifiers & Qt.ControlModifier) {
            const by = event.key === Qt.Key_Left || event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Right || event.key === Qt.Key_Down ? 1 : 0;
            if (by !== 0) {
                tile.moveRequested(by);
                event.accepted = true;
            }
        }
    }

    height: Sizes.rowL
    radius: Sizes.radiusL
    color: Colours.fill(on, false, hover.hovered, true)
    border.width: on ? 0 : 1
    border.color: Colours.line
    opacity: enabled ? 1 : Colours.disabledLevel

    activeFocusOnTab: enabled
    Accessible.role: Accessible.Button
    Accessible.name: title
    Accessible.description: status
    Accessible.checkable: !editing
    Accessible.checked: on
    Keys.onPressed: event => {
        if (tile.editing) {
            tile.editKey(event);
            return;
        }
        if (event.key === Qt.Key_Menu && tile.settingsPage !== "") {
            tile.settingsRequested();
            event.accepted = true;
            return;
        }
        tile.pressedKey(event, tile.toggled);
    }

    MaterialIcon {
        id: icon
        x: Sizes.spaceM
        anchors.verticalCenter: parent.verticalCenter
        name: tile.iconName
        size: Sizes.iconL
        filled: tile.on
    }

    Column {
        x: icon.x + icon.width + Sizes.spaceM
        width: (chevron.visible ? chevron.x : tile.width) - x - Sizes.spaceS
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1

        PopoutText {
            role: "title"
            width: parent.width
            elide: Text.ElideRight
            text: tile.title
            // On reads bold, not only filled: no role says "switched on".
            font.weight: tile.on ? Font.Bold : Font.Medium
        }
        PopoutText {
            role: "quiet"
            width: parent.width
            elide: Text.ElideRight
            text: tile.status
        }
    }

    HoverHandler {
        id: hover
        cursorShape: tile.editing ? Qt.OpenHandCursor : tile.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
    TapHandler {
        onTapped: eventPoint => tile.tapAt(eventPoint.position.x)
    }
    TapHandler {
        acceptedButtons: Qt.RightButton
        enabled: tile.settingsPage !== "" && !tile.editing
        onTapped: tile.settingsRequested()
    }

    Item {
        id: chevron
        visible: tile.more || tile.editing
        x: tile.width - width
        width: Sizes.buttonL
        height: tile.height

        PopoutDivider {
            width: 1
            height: parent.height - Sizes.spaceXL
            anchors.verticalCenter: parent.verticalCenter
        }
        IconButton {
            id: more
            visible: !tile.editing
            anchors.centerIn: parent
            iconName: "chevron_right"
            iconSize: Sizes.iconL
            text: tile.title + " page"
            tipAlign: Qt.AlignRight
            enabled: tile.enabled
            // The tile fades as a whole when it can't be used.
            opacity: 1
            onClicked: tile.opened()
        }
        // The remove mark: edit mode reads by it, not by a colour.
        IconButton {
            objectName: "tileRemove"
            visible: tile.editing
            anchors.centerIn: parent
            iconName: "remove_circle"
            iconSize: Sizes.iconL
            text: "Remove " + tile.title
            tipAlign: Qt.AlignRight
            opacity: 1
            onClicked: tile.removeRequested()
        }
    }

    // The keyboard's place: the ring, never the hover fill.
    FocusRing {
        radius: tile.radius
    }
}
