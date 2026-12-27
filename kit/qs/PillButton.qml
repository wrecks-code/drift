import QtQuick

// A rounded button with a label (filters, popout buttons): `on` fills it and makes the label bold,
// so it reads without colour. `size` "s", "m" or "l" sets the height from the scales: s in a
// dense form, m in popouts and lists, l in a prompt (inside DialogButtons, which sets it); `zoom`
// is a surface's own scale (notification size). It fits its label; a layout that shares out a row
// (a grid of months, equal buttons) sets `width`.
// `iconName`: a Material icon before the label (alone, without one), after it with `iconAfter`
// (a menu that opens: expand_more). Tab reaches it, Enter or Space press it.
Rectangle {
    id: chip

    property string text: ""
    property bool on: false
    property real textSize: Sizes.textS
    property string size: "m"
    property real zoom: 1
    property string iconName: ""
    property bool iconAfter: false
    // The width its label and icon need (what it has unless a layout sets `width`).
    readonly property real fits: content.implicitWidth + 2 * (Sizes.spaceM + Sizes.spaceXXS)
    readonly property real tall: (size === "s" ? Sizes.buttonS : size === "l" ? Sizes.buttonL : Sizes.buttonM) * zoom

    signal clicked

    width: fits
    height: tall
    radius: Sizes.pill(tall)
    opacity: enabled ? 1 : Colours.disabledLevel
    color: Colours.fill(on, false, hover.hovered)
    activeFocusOnTab: enabled
    Accessible.role: Accessible.Button
    Accessible.name: text !== "" ? text : iconName
    Accessible.checked: on
    Keys.onPressed: event => {
        if (Press.activates(event)) {
            chip.clicked();
            event.accepted = true;
        }
    }
    border.width: on ? 0 : 1
    border.color: Colours.line

    Row {
        id: content
        anchors.centerIn: parent
        spacing: Sizes.spaceXS
        layoutDirection: chip.iconAfter ? Qt.RightToLeft : Qt.LeftToRight

        MaterialIcon {
            visible: chip.iconName !== ""
            name: chip.iconName
            size: chip.textSize > Sizes.textS ? Sizes.iconL : Sizes.iconM
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            id: label
            textFormat: Text.PlainText
            visible: chip.text !== ""
            text: chip.text
            color: Colours.text
            font.family: DriftSettings.font
            font.pixelSize: chip.textSize
            font.weight: chip.on ? Font.Bold : Font.Normal
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    HoverHandler {
        id: hover
        cursorShape: chip.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
    // A MouseArea, not a TapHandler: it takes the click, so a row it sits in (PopoutRow) does not
    // run as well.
    MouseArea {
        anchors.fill: parent
        enabled: chip.enabled
        onClicked: chip.clicked()
    }

    FocusRing {
        radius: chip.radius
    }
}
