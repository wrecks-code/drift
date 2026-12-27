import QtQuick
import "qs"

// One settings row: optional leading icon, its text and a description under it, trailing controls (the
// default children) that end on the row's right edge, and an optional `below` under it (a field, a
// control with no room beside the text). While the value differs from its default a dot follows the
// text; its place turns into the reset button while the pointer or the keyboard is on the row, so
// nothing moves. In a DriftGroup the group paints the background.
Item {
    id: root

    readonly property bool isSettingsRow: true
    // What the row is (one line) and, under it, what it does: the same two names on every row.
    property string text: ""
    property string description: ""
    // false: the row draws its text itself (DriftNote, in `below`), the header leaves it out.
    property bool textInHeader: true
    property color descriptionColor: Ui.surfaceVariantText
    property color textColor: Ui.surfaceText
    property string iconName: ""
    // false: the row draws its icon itself (DriftNote, DriftEmpty, in `below`), the header leaves it out.
    property bool iconInHeader: true
    property color iconColor: Ui.primary
    // A DriftSwitch this row holds: a click anywhere on the row flips it, and the row is one
    // checkbox for a screen reader, named by `text`. A row whose click does something else
    // (selects, opens a page) sets none and names its switch itself.
    property Item toggle: null
    property bool clickable: toggle !== null
    property bool showChevron: false
    property bool wheelEnabled: false
    property bool paintBackground: !(parent?.isSettingsGroupHost ?? false)
    property real paddingH: Ui.rowPaddingH
    property real paddingV: Ui.rowPaddingV
    property color rowColor: Ui.rowColor
    property real topRadius: Ui.groupOuterRadius
    property real bottomRadius: Ui.groupOuterRadius
    property var resets: null
    property var resetKeys: []
    readonly property bool modified: resetKeys.length > 0 && resets?.isDefault(resetKeys) === false
    // A later file of the user's Hyprland config that sets this row's option again.
    readonly property string overriddenBy: resetKeys.length > 0 ? resets?.overridden?.(resetKeys) ?? "" : ""
    // A line under the description with a warning mark: a stored value the row can't show (a choice
    // that is not one of its options, a number past its slider). "overridden by" goes first.
    property string note: ""
    property bool resetByKeys: true
    property bool resetInHeader: true
    default property alias trailing: trailingSlot.data
    property alias leading: leadingSlot.data
    property alias below: bodySlot.data
    // The pointer or the keyboard is on this row: its reset button shows.
    readonly property bool resetShown: modified && enabled && (rowHover.hovered || focusWithin)
    readonly property bool focusWithin: {
        for (let f = root.modified ? root.Window.activeFocusItem : null; f; f = f.parent)
            if (f === root)
                return true;
        return false;
    }
    readonly property bool hasBelow: bodySlot.children.length > 0 && bodySlot.height > 0
    readonly property bool hasText: textInHeader && (text !== "" || description !== "")
    readonly property real minHeight: hasText && description !== "" ? Ui.rowMinHeightTwoLine : Ui.rowMinHeight
    readonly property real headerBand: paddingV * 2 + header.height

    signal clicked(bool keyboard)
    signal resetRequested

    onResetRequested: {
        if (resetByKeys && resets)
            resets.resetToDefault(resetKeys);
    }

    width: parent?.width ?? 0
    implicitHeight: paddingV * 2 + header.height + (hasBelow ? bodySlot.height + (header.height > 0 ? Ui.spaceM : 0) : 0)
    height: implicitHeight
    activeFocusOnTab: clickable && enabled
    Accessible.role: toggle ? Accessible.CheckBox : clickable ? Accessible.Button : Accessible.NoRole
    Accessible.checkable: toggle !== null
    Accessible.checked: toggle?.checked ?? false
    Accessible.name: text
    Accessible.description: modified ? (description !== "" ? description + ", " : "") + "changed" : description
    Keys.onPressed: event => {
        if (clickable && enabled && (Press.activates(event))) {
            root.clicked(true);
            event.accepted = true;
        }
    }

    Connections {
        target: root
        function onClicked() {
            if (root.toggle && root.toggle.enabled && !root.toggle.toggling)
                root.toggle.toggled(!root.toggle.checked);
        }
    }

    HoverHandler {
        id: rowHover
        enabled: root.modified
    }

    Rectangle {
        anchors.fill: parent
        visible: root.paintBackground
        color: root.rowColor
        topLeftRadius: root.topRadius
        topRightRadius: root.topRadius
        bottomLeftRadius: root.bottomRadius
        bottomRightRadius: root.bottomRadius
    }

    // Hover and press tint over the header band of a clickable row.
    StateLayer {
        anchors.fill: undefined
        width: parent.width
        height: root.hasBelow ? root.headerBand : root.height
        hovered: root.clickable && root.enabled && press.containsMouse
        pressed: root.clickable && root.enabled && press.pressed
        tint: root.textColor
        topLeftRadius: root.topRadius
        topRightRadius: root.topRadius
        bottomLeftRadius: root.hasBelow ? 0 : root.bottomRadius
        bottomRightRadius: root.hasBelow ? 0 : root.bottomRadius
    }

    MouseArea {
        id: press
        width: parent.width
        height: root.hasBelow ? root.headerBand : root.height
        enabled: root.clickable && root.enabled
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked(false)

        // Inside the row's edge: rows sit edge to edge in a card.
        FocusRing {
            target: root
            inside: true
            topLeftRadius: root.topRadius
            topRightRadius: root.topRadius
            bottomLeftRadius: root.hasBelow ? 0 : root.bottomRadius
            bottomRightRadius: root.hasBelow ? 0 : root.bottomRadius
        }
    }

    Column {
        x: root.paddingH
        width: parent.width - 2 * root.paddingH
        y: root.paddingV
        spacing: Ui.spaceM

        Item {
            id: header
            width: parent.width
            // Not read from `height`: the height reads the areas' visibility, which follows this one.
            visible: root.hasText || leadingSlot.children.length > 0 || (root.iconInHeader && root.iconName !== "") || trailingSlot.children.length > 0 || root.showChevron
            readonly property real content: Math.max(texts.visible ? texts.implicitHeight : 0, trailingArea.visible ? trailingArea.implicitHeight : 0, leadingArea.visible ? leadingArea.implicitHeight : 0)
            height: content > 0 || root.hasText ? Math.max(content, root.minHeight - 2 * root.paddingV) : 0

            Row {
                id: leadingArea
                anchors.verticalCenter: parent.verticalCenter
                spacing: Ui.spaceL
                visible: leadingSlot.children.length > 0 || (root.iconInHeader && root.iconName !== "")
                opacity: root.enabled ? 1 : Ui.disabledLevel

                Row {
                    id: leadingSlot
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Ui.spaceS
                    visible: children.length > 0
                }
                DriftIcon {
                    visible: root.iconInHeader && root.iconName !== ""
                    anchors.verticalCenter: parent.verticalCenter
                    name: root.iconName
                    size: Ui.iconL
                    color: root.iconColor
                }
            }

            Column {
                id: texts
                anchors.left: leadingArea.visible ? leadingArea.right : parent.left
                // No gap for a leading slot whose items are all hidden (a drag handle of a list of one).
                anchors.leftMargin: leadingArea.visible && leadingArea.width > 0 ? Ui.spaceL : 0
                anchors.right: trailingArea.visible ? trailingArea.left : parent.right
                anchors.rightMargin: trailingArea.visible ? Ui.rowContentSpacing : 0
                anchors.verticalCenter: parent.verticalCenter
                spacing: Ui.spaceXXS
                visible: root.hasText
                opacity: root.enabled ? 1 : Ui.disabledLevel

                Item {
                    width: parent.width
                    height: title.height
                    visible: root.text !== ""

                    Text {
                        id: title
                        // The dot's room is kept for every row that can be reset: a change moves nothing.
                        width: parent.width - (root.resetInHeader && root.resetKeys.length > 0 ? reset.width : 0)
                        text: root.text
                        color: root.textColor
                        font.family: Ui.fontFamily
                        font.pixelSize: Ui.textM
                        font.weight: Ui.fontWeightMedium
                        renderType: Text.NativeRendering
                        wrapMode: Text.WordWrap
                    }
                    ChangedMark {
                        id: mark
                        anchors.centerIn: reset
                        visible: reset.visible
                        row: root
                    }
                    // Always there while the row is changed, so Tab reaches it; seen while the row is in use.
                    DriftIconButton {
                        id: reset
                        objectName: "rowReset"
                        x: Math.min(title.width, Math.ceil(title.contentWidth))
                        y: Math.round((title.height / Math.max(1, title.lineCount) - height) / 2)
                        visible: root.modified && root.resetInHeader
                        buttonSize: Sizes.buttonS
                        iconName: "restart_alt"
                        text: "Reset to default"
                        enabled: root.enabled
                        opacity: root.resetShown ? 1 : 0
                        onClicked: root.resetRequested()
                    }
                }
                Text {
                    width: Math.min(parent.width, Ui.textMaxWidth)
                    visible: root.description !== ""
                    text: root.description
                    color: root.descriptionColor
                    font.family: Ui.fontFamily
                    font.pixelSize: Ui.textS
                    renderType: Text.NativeRendering
                    wrapMode: Text.WordWrap
                }
                Row {
                    width: parent.width
                    visible: root.overriddenBy !== "" || root.note !== ""
                    spacing: Ui.spaceXS

                    DriftIcon {
                        name: "warning"
                        size: Ui.iconS
                        color: Ui.surfaceVariantText
                    }
                    Text {
                        objectName: root.overriddenBy !== "" ? "overriddenBy" : "note"
                        width: parent.width - Ui.iconS - Ui.spaceXS
                        text: root.overriddenBy !== "" ? root.overriddenBy : root.note
                        color: root.descriptionColor
                        font.family: Ui.fontFamily
                        font.pixelSize: Ui.textS
                        renderType: Text.NativeRendering
                        wrapMode: Text.WordWrap
                    }
                }
            }

            Row {
                id: trailingArea
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Ui.spaceS
                visible: trailingSlot.children.length > 0 || root.showChevron

                Row {
                    id: trailingSlot
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Ui.spaceS
                }
                DriftIcon {
                    visible: root.showChevron
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron_right"
                    size: Ui.iconL
                    color: Ui.surfaceVariantText
                }
            }
        }

        Column {
            id: bodySlot
            width: parent.width
            spacing: Ui.spaceM
        }
    }
}
