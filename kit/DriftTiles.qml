import QtQuick
import "qs"
import "qs/declared.js" as Declared

// A row (or grid) of clickable tiles, each with a live preview of what the choice looks
// like. options: [{ value, label, ... }]; `preview` gets the option as `parent.option`
// and its width limit as `parent.maxWidth`.
// Selected = thick border + check icon, never colour alone. Tab focuses the grid, arrows
// and Space/Enter pick. In a DriftCard the card gives it its padding.
Column {
    id: tp

    required property var page
    required property string key
    // Text and options from the key's declaration (part.json `settings`) unless the page
    // sets them; a page whose previews need more than value and label gives its own options.
    readonly property var declared: Parts.declared(page.store, key)
    property string text: declared.label ?? ""
    property string description: ""
    property var options: Declared.options(declared)
    property Component preview: null
    property int columns: Math.min(4, options.length)
    // Fewer columns when the page is narrow, so captions never squeeze to one word a line.
    // size-exempt: a tile's least width before the row takes one tile fewer
    property real minTileWidth: 112
    readonly property int cols: Math.max(1, Math.min(columns, Math.floor((width + Ui.spaceS) / (minTileWidth + Ui.spaceS))))
    readonly property int selectedIndex: options.findIndex(o => String(o.value) === String(value))
    // size-exempt: the tile's preview height
    property real previewHeight: 62
    property color stageColor: Ui.surfaceContainerLowest
    readonly property var value: page.v(key)
    // Tallest caption, so every tile in the grid has the same height.
    property real captionHeight: 0

    width: parent ? parent.width : 0
    spacing: Ui.spaceM
    activeFocusOnTab: true
    Accessible.role: Accessible.List
    Accessible.name: text

    function pick(i) {
        if (i >= 0 && i < options.length)
            page.set(key, options[i].value);
    }
    Keys.onLeftPressed: pick(Math.max(0, selectedIndex - 1))
    Keys.onRightPressed: pick(Math.min(options.length - 1, selectedIndex + 1))
    Keys.onUpPressed: pick(Math.max(0, selectedIndex - cols))
    Keys.onDownPressed: pick(Math.min(options.length - 1, selectedIndex + cols))

    Row {
        visible: tp.text !== "" || tp.description !== "" || resetButton.visible
        width: parent.width
        spacing: Ui.spaceS

        Column {
            width: parent.width - (resetButton.visible ? resetButton.width + Ui.spaceS : 0)
            spacing: Ui.spaceXS

            DriftLabel {
                visible: tp.text !== ""
                text: tp.text
                font.pixelSize: Ui.textM
                font.weight: Ui.fontWeightMedium
                color: Ui.surfaceText
            }

            DriftLabel {
                visible: tp.description !== ""
                width: parent.width
                text: tp.description
                wrapMode: Text.WordWrap
                font.pixelSize: Ui.textS
                color: Ui.surfaceVariantText
            }
        }

        DriftIconButton {
            id: resetButton
            visible: !tp.page.resets.isDefault([tp.key])
            buttonSize: Ui.iconButtonSize
            iconName: "restart_alt"
            iconSize: Ui.iconM
            iconColor: Ui.surfaceVariantText
            text: "Reset to default"
            anchors.verticalCenter: parent.verticalCenter
            onClicked: tp.page.resets.resetToDefault([tp.key])
        }
    }

    Grid {
        id: grid
        width: parent.width
        columns: tp.cols
        spacing: Ui.spaceS

        Repeater {
            model: tp.options

            delegate: Rectangle {
                id: tile
                required property var modelData
                readonly property bool selected: String(tp.value) === String(modelData.value)

                required property int index
                width: (grid.width - grid.spacing * (tp.cols - 1)) / tp.cols
                height: tp.previewHeight + 16 + tp.captionHeight + 14
                radius: Ui.radiusM
                color: Ui.rowColor
                border.width: selected ? Sizes.ringWidth : 1
                border.color: selected ? Ui.primary : Ui.outlineVariant
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData.label
                Accessible.checked: selected

                StateLayer {
                    hovered: hover.containsMouse
                    pressed: hover.pressed
                }

                // Keyboard focus: the ring around the selected tile while the grid has focus.
                FocusRing {
                    target: tp
                    show: tile.selected
                    radius: tile.radius
                }

                Rectangle {
                    id: stage
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: Ui.spaceS
                    height: tp.previewHeight
                    radius: Ui.radiusS
                    color: tp.stageColor
                    clip: true

                    Loader {
                        anchors.centerIn: parent
                        property real maxWidth: stage.width - Ui.spaceM
                        // A preview wider than a narrow tile is drawn smaller rather than cut off.
                        scale: implicitWidth > maxWidth ? maxWidth / implicitWidth : 1
                        property var option: tile.modelData
                        property bool selected: tile.selected
                        sourceComponent: tp.preview
                    }
                }

                DriftLabel {
                    id: caption
                    anchors.top: stage.bottom
                    anchors.topMargin: Ui.spaceS
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Ui.spaceS
                    anchors.rightMargin: Ui.spaceS
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    // Only once laid out: at width 0 every word wraps and the tallest height would stick.
                    onImplicitHeightChanged: if (width > 40) tp.captionHeight = Math.max(tp.captionHeight, implicitHeight)
                    onWidthChanged: if (width > 40) tp.captionHeight = Math.max(tp.captionHeight, implicitHeight)
                    text: tile.modelData.label
                    font.pixelSize: Ui.textS
                    font.weight: tile.selected ? Ui.fontWeightMedium : Font.Normal
                    color: tile.selected ? Ui.surfaceText : Ui.surfaceVariantText
                }

                DriftIcon {
                    visible: tile.selected
                    name: "check_circle"
                    size: Ui.iconM
                    color: Ui.primary
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.margins: Ui.spaceXS
                }

                MouseArea {
                    id: hover
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: tp.page.set(tp.key, tile.modelData.value)
                }
            }
        }
    }
}
