import QtQuick
import "qs"

// A row with a dropdown: the current choice shows in a button at the right edge, a click opens the list under the
// row (in the page, no window of its own), a click on an entry picks it and closes it again.
// options: [{ label, value }]. For one setting of a page use DriftSelect. Up and Down pick the
// neighbour, Escape closes (the row takes focus with Tab; Space and Enter open it).
DriftRow {
    id: root

    property var options: []
    property var value: undefined
    property var fallbackValue: undefined
    property bool open: false
    // Entries in view at once; a longer list scrolls.
    // size-exempt: a count of entries, no size
    property int visibleEntries: 6
    readonly property real entryHeight: Ui.rowMinHeight - Ui.spaceS
    readonly property int currentIndex: {
        const i = options.findIndex(o => String(o.value) === String(value));
        return i >= 0 ? i : options.findIndex(o => String(o.value) === String(fallbackValue));
    }
    readonly property string currentLabel: currentIndex >= 0 ? options[currentIndex].label : ""
    // Too narrow for the label (at least ~200 px) beside the choice: the choice goes under the
    // label, as a segment row's buttons do.
    readonly property real choiceWidth: choice.implicitWidth + Ui.spaceXS + Ui.iconM + 2 * Ui.spaceM
    readonly property bool compact: width - 2 * paddingH - choiceWidth - Ui.rowContentSpacing < Ui.buttonGroupCompactThreshold
    // The user's change: the one signal every value row has.
    signal edited(var value)

    function pick(i) {
        if (i >= 0 && i < options.length)
            edited(options[i].value);
    }

    clickable: true
    Accessible.role: Accessible.ComboBox
    Accessible.name: text
    Accessible.description: currentLabel
    onClicked: open = !open
    onEnabledChanged: if (!enabled) open = false
    Keys.onUpPressed: pick(Math.max(0, currentIndex - 1))
    Keys.onDownPressed: pick(Math.min(options.length - 1, currentIndex + 1))
    Keys.onEscapePressed: event => {
        if (open) {
            open = false;
            event.accepted = true;
        } else {
            event.accepted = false;
        }
    }

    Item {
        id: beside
        visible: !root.compact
        width: visible ? button.width : 0
        height: visible ? button.height : 0
        anchors.verticalCenter: parent.verticalCenter
    }

    Rectangle {
        id: button
        objectName: "selectButton"
        parent: root.compact ? under : beside
        x: root.compact ? parent.width - width : 0
        width: root.compact ? Math.min(root.choiceWidth, parent.width) : root.choiceWidth
        height: Sizes.buttonL
        radius: Ui.pill(height)
        color: Ui.surfaceContainerHighest
        opacity: root.enabled ? 1 : Ui.disabledLevel

        Text {
            id: choice
            x: Ui.spaceM
            width: button.width - 2 * Ui.spaceM - Ui.spaceXS - Ui.iconM
            anchors.verticalCenter: parent.verticalCenter
            text: root.currentLabel
            elide: Text.ElideRight
            color: Ui.surfaceText
            font.family: Ui.fontFamily
            font.pixelSize: Ui.textS
            renderType: Text.NativeRendering
        }
        DriftIcon {
            anchors.right: parent.right
            anchors.rightMargin: Ui.spaceM
            anchors.verticalCenter: parent.verticalCenter
            name: root.open ? "expand_less" : "expand_more"
            size: Ui.iconM
            color: Ui.surfaceVariantText
        }
        // Beside the label the row's own click opens it; below, the button is outside that band.
        MouseArea {
            anchors.fill: parent
            enabled: root.compact && root.enabled
            cursorShape: Qt.PointingHandCursor
            onClicked: root.clicked(false)
        }
    }

    below: [
        Item {
            id: under
            visible: root.compact
            width: parent.width
            height: button.height
        },
        Item {
            id: below
            width: parent.width
            height: root.open ? Math.min(list.contentHeight, root.visibleEntries * root.entryHeight) : 0
            visible: root.open
            clip: true

            Flickable {
                id: list
                width: parent.width - (bar.visible ? bar.width + Ui.spaceXS : 0)
                height: parent.height
                contentHeight: entries.height
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: entries
                    width: parent.width
                    Repeater {
                        model: root.options
                        delegate: Item {
                            required property var modelData
                            required property int index
                            readonly property bool selected: index === root.currentIndex
                            width: entries.width
                            height: root.entryHeight

                            StateLayer {
                                radius: Ui.radiusS
                                selected: parent.selected
                                hovered: hover.containsMouse
                                pressed: hover.pressed
                            }
                            Text {
                                anchors.left: parent.left
                                anchors.leftMargin: Ui.spaceM
                                anchors.right: mark.left
                                anchors.rightMargin: Ui.spaceS
                                anchors.verticalCenter: parent.verticalCenter
                                text: modelData.label
                                elide: Text.ElideRight
                                color: Ui.surfaceText
                                font.family: Ui.fontFamily
                                font.pixelSize: Ui.textM
                                font.weight: selected ? Font.DemiBold : Font.Normal
                                renderType: Text.NativeRendering
                            }
                            // The mark says which one is picked, not only the tint.
                            DriftIcon {
                                id: mark
                                anchors.right: parent.right
                                anchors.rightMargin: Ui.spaceM
                                anchors.verticalCenter: parent.verticalCenter
                                visible: selected
                                name: "check"
                                size: Ui.iconL
                                color: Ui.primary
                            }
                            MouseArea {
                                id: hover
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    root.pick(index);
                                    root.open = false;
                                }
                            }
                        }
                    }
                }
            }
            DriftScrollBar {
                id: bar
                flickable: list
                anchors.right: parent.right
                height: parent.height
            }
        }
    ]
}
