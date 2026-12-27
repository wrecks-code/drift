import QtQuick
import "../../kit"
import "../../kit/qs"
import "../../kit/qs/declared.js" as Declared

// A setting picked from a list beside one large sample (under it on a narrow page): pointing at a
// name shows it in the sample, a click picks it. options: [{ value, label, detail, family }], from
// the key's declaration unless the page sets them ("Name · what it does" is split in two lines); a
// `family` draws the name in that font. `sample` gets the option as `parent.option`. The picked one
// has a check mark and a bold name, never colour alone. Tab focuses the list, Up and Down pick.
DriftRow {
    id: root

    required property var page
    required property string key
    readonly property var declared: Parts.declared(page.store, key)
    property var options: Declared.options(declared).map(o => {
        const [label, detail] = o.label.split(" · ");
        return { value: o.value, label: label, detail: detail ? detail[0].toUpperCase() + detail.slice(1) : "" };
    })
    property Component sample: null
    readonly property int selectedIndex: options.findIndex(o => String(o.value) === String(page.v(key)))
    // The name under the pointer, until the pointer leaves the row (it may go over to the sample).
    property int peek: -1
    readonly property int shownIndex: peek >= 0 && peek < options.length ? peek : selectedIndex
    readonly property var shownOption: options[shownIndex] ?? null
    readonly property alias sampleItem: loader.item
    // Pointed at (once per name), and picked (every time).
    signal peeked(var option)
    signal picked(var option)

    function pick(i) {
        if (i < 0 || i >= options.length)
            return;
        page.set(key, options[i].value);
        picked(options[i]);
    }

    text: declared.label ?? ""
    note: Declared.unknownNote(options.map(o => o.value), page.v(key))
    width: parent ? parent.width : 0
    resets: page.resets
    resetKeys: [key]

    // On the row itself: a plain child goes to the row's trailing slot.
    HoverHandler {
        parent: root
        onHoveredChanged: {
            if (hovered)
                return;
            root.peek = -1;
            moves.reset();
        }
    }
    PointerMoves {
        id: moves
    }

    below: Item {
        id: body
        // size-exempt: the list's width beside the sample, and the least the sample keeps
        readonly property real listWidth: 224
        readonly property bool beside: width >= 2 * listWidth + Ui.spaceL
        width: parent.width
        height: beside ? Math.max(list.height, loader.implicitHeight) : loader.height + Ui.spaceM + list.height

        Loader {
            id: loader
            readonly property var option: root.shownOption
            width: body.beside ? body.width - body.listWidth - Ui.spaceL : body.width
            height: body.beside ? body.height : Math.max(implicitHeight, Sizes.rowL * 5)
            sourceComponent: root.sample
        }

        Column {
            id: list
            x: body.beside ? body.width - width : 0
            y: body.beside ? 0 : loader.height + Ui.spaceM
            width: body.beside ? body.listWidth : body.width
            spacing: Ui.spaceXXS
            activeFocusOnTab: true
            Accessible.role: Accessible.List
            Accessible.name: root.text
            Keys.onUpPressed: root.pick(Math.max(0, root.selectedIndex - 1))
            Keys.onDownPressed: root.pick(Math.min(root.options.length - 1, root.selectedIndex + 1))

            Repeater {
                model: root.options.length

                Item {
                    id: entry
                    objectName: "entry"
                    required property int index
                    readonly property var option: root.options[index] ?? ({})
                    readonly property bool selected: index === root.selectedIndex
                    width: list.width
                    height: names.implicitHeight + 2 * Ui.spaceS + Ui.spaceXS
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: option.label ?? ""
                    Accessible.checked: selected

                    StateLayer {
                        radius: Ui.radiusS
                        selected: entry.selected
                        hovered: entry.index === root.peek || area.containsMouse
                        pressed: area.pressed
                    }
                    Column {
                        id: names
                        anchors.verticalCenter: parent.verticalCenter
                        x: Ui.spaceM
                        width: parent.width - x - mark.width - 2 * Ui.spaceS

                        DriftLabel {
                            width: parent.width
                            text: entry.option.label ?? ""
                            wrapMode: Text.NoWrap
                            font.family: entry.option.family ?? Ui.fontFamily
                            font.weight: entry.selected ? Font.DemiBold : Font.Normal
                        }
                        DriftLabel {
                            visible: text !== ""
                            width: parent.width
                            text: entry.option.detail ?? ""
                            font.pixelSize: Ui.textS
                            color: Ui.surfaceVariantText
                        }
                    }
                    DriftIcon {
                        id: mark
                        visible: entry.selected
                        anchors.right: parent.right
                        anchors.rightMargin: Ui.spaceS
                        anchors.verticalCenter: parent.verticalCenter
                        name: "check"
                        size: Ui.iconL
                        color: Ui.primary
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPositionChanged: mouse => {
                            if (!moves.moved(mapToItem(null, mouse.x, mouse.y)) || root.peek === entry.index)
                                return;
                            root.peek = entry.index;
                            root.peeked(entry.option);
                        }
                        onClicked: {
                            root.peek = entry.index;
                            root.pick(entry.index);
                        }
                    }
                    FocusRing {
                        target: list
                        show: entry.selected
                        inside: true
                        radius: Ui.radiusS
                    }
                }
            }
        }
    }
}
