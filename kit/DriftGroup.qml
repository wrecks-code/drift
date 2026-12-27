import QtQuick
import "qs"

// Rows joined in one card: each child in a slot of its own with a small gap,
// the outer corners round; rows fill the slot, anything else (tiles, a preview) gets the row's
// padding around it. A child that is a container of rows (a reorder list) paints its own slots.
Item {
    id: root

    default property alias content: host.data
    readonly property alias rows: host
    property real spacing: Ui.groupGap
    property real customPaddingH: Ui.rowPaddingH
    property real customPaddingV: Ui.rowPaddingV
    property color slotColor: Ui.rowColor
    property var slots: []
    property bool ready: false
    property bool busy: false

    width: parent?.width ?? 0
    height: implicitHeight
    onWidthChanged: layout()
    onVisibleChanged: layout()
    Component.onCompleted: {
        ready = true;
        layout();
    }

    function layout() {
        if (busy)
            Qt.callLater(layout);
        if (!ready || !visible || busy)
            return;
        busy = true;
        let y = 0;
        const next = [];
        for (let i = 0; i < host.children.length; i++) {
            const c = host.children[i];
            if (!c.visible || (c.isSettingsRow !== true && c.height <= 0 && c.implicitHeight <= 0))
                continue;
            const custom = c.isSettingsRow !== true && c.transparentSlot !== true;
            c.x = custom ? customPaddingH : 0;
            c.width = root.width - (custom ? 2 * customPaddingH : 0);
            c.y = y + (custom ? customPaddingV : 0);
            const h = c.height + (custom ? 2 * customPaddingV : 0);
            next.push({ item: c, y: y, height: h, transparent: c.transparentSlot === true });
            y += h + spacing;
        }
        slots = next;
        implicitHeight = Math.max(0, y - spacing);
        busy = false;
    }

    Repeater {
        model: root.slots.length
        Rectangle {
            required property int index
            readonly property var slot: root.slots[index]
            readonly property bool first: index === 0
            readonly property bool last: index === root.slots.length - 1
            z: -1
            y: slot.y
            width: root.width
            height: slot.height
            visible: !slot.transparent
            color: root.slotColor
            topLeftRadius: first ? Ui.groupOuterRadius : Ui.groupInnerRadius
            topRightRadius: topLeftRadius
            bottomLeftRadius: last ? Ui.groupOuterRadius : Ui.groupInnerRadius
            bottomRightRadius: bottomLeftRadius
        }
    }

    Item {
        id: host
        readonly property bool isSettingsGroupHost: true
        function isEdge(item, first) {
            const s = root.slots[first ? 0 : root.slots.length - 1];
            return s?.item === item;
        }
        width: parent.width
        height: root.implicitHeight
        onChildrenChanged: root.layout()
    }

    // Lay out again whenever a child shows, hides or changes height.
    Instantiator {
        model: host.children.length
        QtObject {
            required property int index
            readonly property Item child: host.children[index] ?? null
            readonly property bool shown: child?.visible ?? false
            readonly property real h: child?.height ?? 0
            readonly property real ih: child?.implicitHeight ?? 0
            onShownChanged: root.layout()
            onHChanged: root.layout()
            onIhChanged: root.layout()
        }
    }
}
