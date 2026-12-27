import QtQuick

// An icon you can press: a round button with one icon, the shared hover and press fill and
// focus ring, a tooltip and accessible name from `text`. Tab reaches it, Enter or Space press it;
// disabled it fades to Colours.disabledLevel and takes no input. `size` "s", "m" or "l" is the
// height from the scales (28, 32, 40, as PillButton); `on` fills it like a selected row (a muted
// microphone); `onCard` gives it a card's fill at rest. The tooltip sits under it, its centre on
// the button's or, with `tipAlign`, its left or right edge on the button's, so it stays inside a
// card at the edge. BackButton and DriftIconButton (settings pages) build on it.
Rectangle {
    id: b

    property string iconName: ""
    property string text: ""
    // The tooltip: `text` unless the button shows its words itself (BackButton with a name).
    property string tip: text
    property string size: "m"
    property real iconSize: size === "l" ? Sizes.iconL : Sizes.iconM
    property color iconColor: Colours.text
    property bool on: false
    property bool onCard: false
    property bool showTip: true
    property int tipAlign: Qt.AlignHCenter
    readonly property bool hovered: area.containsMouse
    readonly property bool pressed: area.pressed
    signal clicked

    width: height
    height: size === "s" ? Sizes.buttonS : size === "l" ? Sizes.buttonL : Sizes.buttonM
    radius: Sizes.circle(height)
    color: Colours.fill(on, area.pressed, area.containsMouse, onCard)
    opacity: enabled ? 1 : Colours.disabledLevel
    activeFocusOnTab: enabled
    Accessible.role: Accessible.Button
    Accessible.name: text !== "" ? text : iconName
    Keys.onPressed: event => {
        if (Press.activates(event)) {
            b.clicked();
            event.accepted = true;
        }
    }

    MaterialIcon {
        anchors.centerIn: parent
        name: b.iconName
        size: b.iconSize
        color: b.iconColor
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        enabled: b.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: b.clicked()
    }

    Tip {
        objectName: "iconButtonTip"
        x: b.tipAlign === Qt.AlignRight ? b.width - width : b.tipAlign === Qt.AlignLeft ? 0 : (b.width - width) / 2
        y: b.height + Sizes.spaceSM
        above: false
        shown: b.showTip && (area.containsMouse || b.activeFocus)
        text: b.tip
    }

    FocusRing {
        radius: b.radius
    }
}
