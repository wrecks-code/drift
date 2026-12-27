import QtQuick
import Quickshell
import Quickshell.Widgets
import "../kit/motion"
import "../kit/qs"
import "../kit/bar/tray.js" as Tray

// A tray item's menu, drawn as a bar menu: a header with the item's picture, its name and an eye
// button (crossed out: hide it behind the chevron; open: bring it back), then the app's own menu.
// Submenus open in place, with a row back to the menu they came from: the level shown fades out and
// the next one in, in Drift's motion. `done` closes the popout.
Column {
    id: menu

    required property var handle
    property var item: null
    // Whether the item sits behind the chevron now, and whether that can be changed (DriftSession).
    property bool hidden: false
    property bool canHide: true

    signal done
    signal hideRequested(bool hide)

    // The submenus asked for, and the ones shown: the shown level follows once it has faded out.
    // Both start as the same array: equal means the level is shown (two `[]` are not equal, and the
    // top level stayed hidden with every row at opacity 0).
    readonly property var none: []
    property var stack: none
    property var shownStack: none
    onHandleChanged: {
        stack = none;
        shownStack = none;
    }
    readonly property var current: shownStack.length > 0 ? shownStack[shownStack.length - 1] : handle

    Appear {
        id: level
        shown: menu.shownStack === menu.stack
        cfg: BarLook.look.motion
        // After this change has settled, not inside it (a binding loop on `present` else).
        onPresentChanged: if (!present)
            Qt.callLater(() => menu.shownStack = menu.stack)
    }

    spacing: Sizes.spaceXXS

    QsMenuOpener {
        id: opener
        menu: menu.current
    }

    Item {
        id: head
        visible: menu.item !== null
        width: menu.width
        // A heading in a popout: the control step for it.
        height: visible ? Sizes.controlS : 0

        AppIcon {
            id: pic
            // In line with the rows' text (MenuRow).
            x: Sizes.spaceM
            anchors.verticalCenter: parent.verticalCenter
            size: Sizes.appIconS
            source: Tray.iconSource(menu.item?.icon)
            name: String(menu.item?.id || "?")
            asynchronous: true
        }
        PopoutText {
            role: "title"
            // size-exempt: the gap after a menu entry's icon, between two steps of the scale
            x: pic.x + pic.width + 10
            width: eye.x - x - Sizes.spaceS
            anchors.verticalCenter: parent.verticalCenter
            text: Tray.name(menu.item)
            elide: Text.ElideRight
        }

        // The eye: crossed out = "hide this one", open = "show it in the bar again".
        IconButton {
            id: eye
            anchors.right: parent.right
            anchors.rightMargin: Sizes.spaceXS
            anchors.verticalCenter: parent.verticalCenter
            size: "s"
            iconName: menu.hidden ? "visibility" : "visibility_off"
            text: menu.hidden ? "Show in the bar" : "Hide from the bar"
            // The line under the menu's head says what it does instead of a tooltip.
            showTip: false
            enabled: menu.canHide
            onClicked: menu.hideRequested(!menu.hidden)
        }
    }

    // What the eye does, while the pointer rests on it: it folds open under the head.
    Fold {
        open: eye.hovered || eye.activeFocus
        cfg: BarLook.look.motion
        width: menu.width

        PopoutText {
            role: "quiet"
            width: menu.width
            leftPadding: Sizes.spaceM
            rightPadding: Sizes.spaceM
            bottomPadding: Sizes.spaceXS
            wrapMode: Text.WordWrap
            text: menu.hidden ? "Show it in the bar again" : "Hide it behind the chevron"
        }
    }

    PopoutDivider {
        visible: head.visible && opener.children.values.length > 0
    }

    MenuRow {
        visible: menu.shownStack.length > 0
        height: visible ? implicitHeight : 0
        opacity: level.o
        back: true
        text: "Back"
        onClicked: menu.stack = menu.stack.slice(0, -1)
    }

    // model-exempt: the menu opener's own object model (Quickshell), not an array: its rows follow the app's menu
    Repeater {
        model: opener.children

        delegate: Item {
            id: entry
            required property var modelData
            width: menu.width
            height: row.implicitHeight
            opacity: level.o

            MenuRow {
                id: row
                separator: entry.modelData.isSeparator
                text: String(entry.modelData.text ?? "").replace(/_(?!_)/g, "")
                iconSource: entry.modelData.icon ?? ""
                enabled: entry.modelData.enabled
                radio: entry.modelData.buttonType === QsMenuButtonType.RadioButton
                check: entry.modelData.buttonType === QsMenuButtonType.None ? -1 : entry.modelData.checkState === Qt.Checked ? 1 : 0
                more: entry.modelData.hasChildren
                onClicked: {
                    if (entry.modelData.hasChildren) {
                        menu.stack = menu.stack.concat([entry.modelData]);
                    } else {
                        entry.modelData.triggered();
                        menu.done();
                    }
                }
            }
        }
    }
}
