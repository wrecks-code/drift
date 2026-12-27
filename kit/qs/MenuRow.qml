import QtQuick
import Quickshell.Widgets

// One row in a menu (the dock's, tray menus, Quick Settings' lists). State is a shape: a tick for
// checked, a ring with a dot for the chosen radio item, an empty box or ring for unchecked; a
// chevron for a submenu, the back arrow on the row that leaves one. `separator: true` makes it the
// line between two groups of rows instead (no text, no hover, no click). Tab and the arrow keys
// reach it (Up and Down move to the row before or after, so any column of them is a menu for the
// keyboard), Enter or Space choose it, Right opens a submenu, Left leaves one.
Item {
    id: row

    property string text: ""
    property bool bold: false
    // -1: no check, 0: unchecked, 1: checked.
    property int check: -1
    property bool radio: false
    property bool more: false
    property bool back: false
    property string iconSource: ""
    // Something drawn in front of the text (a Glyph), in place of iconSource.
    property Component leading: null
    property bool separator: false

    signal clicked

    width: parent ? parent.width : 0
    // A row a button high and a hair; a separator is its line with a small gap each side.
    implicitHeight: separator ? 2 * Sizes.spaceXS + 1 : Sizes.buttonM + Sizes.spaceXXS
    opacity: enabled ? 1 : Colours.disabledLevel
    activeFocusOnTab: enabled && !separator
    Accessible.role: separator ? Accessible.Separator : Accessible.MenuItem
    Accessible.name: text
    Accessible.checkable: check >= 0
    Accessible.checked: check === 1
    Keys.onPressed: event => {
        const k = event.key;
        if (k === Qt.Key_Space || k === Qt.Key_Return || k === Qt.Key_Enter || (k === Qt.Key_Right && row.more) || (k === Qt.Key_Left && row.back)) {
            row.clicked();
            event.accepted = true;
        } else if (k === Qt.Key_Down || k === Qt.Key_Up) {
            row.nextItemInFocusChain(k === Qt.Key_Down)?.forceActiveFocus(k === Qt.Key_Down ? Qt.TabFocusReason : Qt.BacktabFocusReason);
            event.accepted = true;
        }
    }

    Rectangle {
        visible: row.separator
        anchors.verticalCenter: parent.verticalCenter
        x: Sizes.spaceS
        width: parent.width - 2 * Sizes.spaceS
        height: 1
        color: Colours.line
    }

    Rectangle {
        visible: !row.separator
        anchors.fill: parent
        radius: Sizes.radiusS
        color: Colours.fill(false, false, hover.hovered && row.enabled)
    }

    Row {
        id: line
        visible: !row.separator
        x: Sizes.spaceM
        anchors.verticalCenter: parent.verticalCenter
        spacing: Sizes.spaceS

        Canvas {
            id: mark
            readonly property int kind: row.check
            visible: !row.back && row.check >= 0
            width: Sizes.iconS
            height: Sizes.iconS
            anchors.verticalCenter: parent.verticalCenter
            onKindChanged: requestPaint()
            onPaint: {
                const c = getContext("2d");
                c.reset();
                c.strokeStyle = Colours.text;
                c.fillStyle = Colours.text;
                c.lineWidth = 1.6;
                c.lineCap = "round";
                c.lineJoin = "round";
                c.beginPath();
                if (row.radio) {
                    c.arc(8, 8, 6, 0, Math.PI * 2);
                    c.stroke();
                    if (kind === 1) {
                        c.beginPath();
                        c.arc(8, 8, 3, 0, Math.PI * 2);
                        c.fill();
                    }
                } else if (kind === 1) {
                    c.moveTo(2.5, 8.5);
                    c.lineTo(6.5, 12.5);
                    c.lineTo(13.5, 4);
                    c.stroke();
                } else {
                    c.rect(2.5, 2.5, 11, 11);
                    c.stroke();
                }
            }
        }

        // The way back out of a submenu: the same arrow as every back button (BackButton).
        MaterialIcon {
            id: backMark
            visible: row.back
            name: "arrow_back"
            size: Sizes.iconS
            anchors.verticalCenter: parent.verticalCenter
        }

        IconImage {
            id: icon
            visible: row.iconSource !== "" && !row.leading
            source: row.iconSource
            implicitSize: Sizes.iconS
            anchors.verticalCenter: parent.verticalCenter
        }

        Loader {
            id: lead
            active: !!row.leading
            visible: active
            sourceComponent: row.leading
            anchors.verticalCenter: parent.verticalCenter
        }

        Text {
            textFormat: Text.PlainText
            readonly property real before: (mark.visible || backMark.visible ? Sizes.iconS + line.spacing : 0) + (icon.visible ? Sizes.iconS + line.spacing : 0) + (lead.visible ? lead.width + line.spacing : 0)
            width: row.width - line.x - before - (row.more ? Sizes.iconS + 2 * Sizes.spaceS : line.x)
            text: row.text
            color: Colours.text
            elide: Text.ElideRight
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
            font.weight: row.bold ? Font.DemiBold : Font.Normal
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    MaterialIcon {
        visible: row.more && !row.separator
        x: row.width - Sizes.iconS - Sizes.spaceS
        name: "chevron_right"
        size: Sizes.iconS
        anchors.verticalCenter: parent.verticalCenter
    }

    HoverHandler {
        id: hover
        enabled: !row.separator
        cursorShape: row.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }

    TapHandler {
        enabled: row.enabled && !row.separator
        onTapped: row.clicked()
    }

    FocusRing {
        inside: true
        radius: Sizes.radiusS
    }
}
