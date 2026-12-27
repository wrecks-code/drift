import QtQuick
import "qs"

// Rows that can be put in another order: drag a row by its handle, or Ctrl+Up/Down on it.
// `delegate` is a DriftReorderRow; `reordered(indices)` gives the new order as model indices.
// The rows paint their own backgrounds, so in a group this takes a transparent slot.
// With `resets` (a DriftPage's `resets`) and `resetKeys`, a last row "Reset to default" shows
// while the order differs from the default and puts the default back.
Item {
    id: list

    readonly property bool isSettingsRow: true
    readonly property bool transparentSlot: true
    readonly property bool firstInGroup: parent?.isSettingsGroupHost ? parent.isEdge(list, true) : true
    // The reset row is the last one while it shows.
    readonly property bool lastInGroup: !modified && (parent?.isSettingsGroupHost ? parent.isEdge(list, false) : true)
    property var resets: null
    property var resetKeys: []
    readonly property bool modified: resetKeys.length > 0 && resets?.isDefault(resetKeys) === false
    property color rowColor: Ui.rowColor
    property var model: []
    property Component delegate: null
    property real spacing: Ui.groupGap
    // order[position] = model index, while a drag is under way; the identity otherwise.
    property var order: []
    property int draggingIndex: -1
    property real grab: 0
    readonly property int count: rep.count
    readonly property bool animateLayout: draggingIndex >= 0
    signal reordered(var indices)

    // Bumped as rows are created, so the positions below see them.
    property int built: 0
    property real dragY: 0

    function identity() {
        return Array.from({ length: rep.count }, (_, i) => i);
    }

    // Where the row at `position` sits: bound by each row, so a row that grows (a wrapped
    // subtitle) moves the ones after it.
    function yAt(position) {
        built;
        let y = 0;
        for (let k = 0; k < position && k < order.length; k++)
            y += (rep.itemAt(order[k])?.height ?? 0) + spacing;
        return y;
    }

    function begin(index, y) {
        dragY = rep.itemAt(index).y;
        grab = y - dragY;
        draggingIndex = index;
    }

    function dragTo(y) {
        const item = rep.itemAt(draggingIndex);
        if (!item)
            return;
        dragY = Math.max(0, Math.min(implicitHeight - item.height, y - grab));
        const centre = dragY + item.height / 2;
        const others = order.filter(i => i !== draggingIndex);
        let at = 0;
        for (const i of others)
            if (yAt(order.indexOf(i)) + rep.itemAt(i).height / 2 < centre)
                at++;
        others.splice(Math.min(at, others.length), 0, draggingIndex);
        if (others.join() !== order.join())
            order = others;
    }

    function finish() {
        const changed = order.join() !== identity().join();
        const result = order.slice();
        draggingIndex = -1;
        if (changed)
            reordered(result);
    }

    function cancel() {
        draggingIndex = -1;
        order = identity();
    }

    function move(index, delta) {
        const next = identity();
        const to = index + delta;
        if (to < 0 || to >= next.length)
            return;
        next.splice(index, 1);
        next.splice(to, 0, index);
        reordered(next);
    }

    width: parent?.width ?? 0
    readonly property real rowsHeight: order.length > 0 ? yAt(order.length) - spacing : 0
    implicitHeight: rowsHeight + (modified ? spacing + resetRow.height : 0)
    height: implicitHeight

    Repeater {
        id: rep
        model: list.model
        delegate: list.delegate
        onCountChanged: list.order = list.identity()
        onItemAdded: list.built++
    }

    DriftRow {
        id: resetRow
        visible: list.modified
        y: list.rowsHeight + list.spacing
        rowColor: list.rowColor
        topRadius: list.count > 0 ? Ui.groupInnerRadius : Ui.groupOuterRadius
        bottomRadius: (list.parent?.isSettingsGroupHost ? list.parent.isEdge(list, false) : true) ? Ui.groupOuterRadius : Ui.groupInnerRadius
        iconName: "restart_alt"
        text: "Reset to default"
        textColor: Ui.primary
        clickable: true
        onClicked: list.resets.resetToDefault(list.resetKeys)
    }
}
