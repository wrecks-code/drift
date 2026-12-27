import QtQuick
import "qs"

// A row with segmented buttons at its right edge, beside the text, or below it when the row is too
// narrow. `values` is index-aligned with `model`. Two to four short options; more are a dropdown
// (DriftSelectRow).
DriftRow {
    id: root

    property alias model: buttons.model
    property var values: []
    property var value: undefined
    property var fallbackValue: undefined
    readonly property bool compact: width - buttons.naturalWidth - 2 * Ui.rowPaddingH - Ui.rowContentSpacing < Ui.buttonGroupCompactThreshold
    // The user's change: the one signal every value row has.
    signal edited(var value)

    function indexOfValue(v) {
        const i = values.indexOf(v);
        return i >= 0 ? i : Math.max(0, values.indexOf(fallbackValue));
    }

    Item {
        id: beside
        width: root.compact ? 0 : buttons.width
        height: root.compact ? 0 : buttons.height
        visible: !root.compact
        anchors.verticalCenter: parent.verticalCenter
    }

    below: Item {
        id: below
        width: parent.width
        height: root.compact ? buttons.height : 0
        visible: root.compact
    }

    DriftButtonGroup {
        id: buttons
        parent: root.compact ? below : beside
        x: root.compact ? parent.width - width : 0
        currentIndex: root.values.length > 0 ? root.indexOfValue(root.value) : 0
        enabled: root.enabled
        maximumWidth: root.compact ? root.width - 2 * Ui.rowPaddingH : -1
        onSelectionChanged: (index, selected) => {
            if (selected && index < root.values.length)
                root.edited(root.values[index]);
        }
    }
}
