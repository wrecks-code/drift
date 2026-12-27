import QtQuick
import "../../kit"
import "../../kit/qs"

// The keys of one function as keycaps: each key a group of small rounded caps (Super, Shift,
// S), more keys for the same function after "or". `combos`: [["Super", "Shift", "S"], …] (keys.js
// caps). A cap is kit/qs Keycap, as in the power menu.
// One key per line, right-aligned, "or" in front of the second and later ones; a key stays on its
// line. Only a key wider than `maxWidth` breaks, after a "+".
Column {
    id: root

    property var combos: []
    // size-exempt: the widest a key line wraps at
    property real maxWidth: 360
    // The width with every key side by side on one line.
    readonly property real naturalWidth: {
        let w = 0;
        for (let i = 0; i < lines.count; i++) {
            const l = lines.itemAt(i);
            if (l)
                w += l.naturalWidth + (i > 0 ? Ui.spaceXXS : 0);
        }
        return w;
    }
    // The widest key, "or" included: the room a row gives so that no key breaks.
    readonly property real widestLine: {
        let w = 0;
        for (let i = 0; i < lines.count; i++) {
            const l = lines.itemAt(i);
            if (l)
                w = Math.max(w, l.naturalWidth);
        }
        return w;
    }
    readonly property real widest: {
        let w = 0;
        for (let i = 0; i < lines.count; i++) {
            const l = lines.itemAt(i);
            if (l)
                w = Math.max(w, l.width);
        }
        return w;
    }

    width: widest
    spacing: Ui.spaceXXS
    Accessible.role: Accessible.StaticText
    Accessible.name: combos.map(c => c.join(" + ")).join(" or ")

    // Lays the lines out again (a test's window draws no frame).
    function forceLayouts() {
        for (let i = 0; i < lines.count; i++)
            lines.itemAt(i)?.forceLayout();
        forceLayout();
    }

    // model-exempt: the combos of one binding, fixed while it is shown
    Repeater {
        id: lines
        model: root.combos

        // One key: "or" (not the first), then its caps; a cap and the "+" after it stay together.
        delegate: Flow {
            id: line
            objectName: "keyLine"
            required property var modelData
            required property int index
            readonly property var tokens: (index > 0 ? [{ or: true }] : []).concat(modelData.map((cap, n) => ({ cap, plus: n < modelData.length - 1 })))
            readonly property real naturalWidth: {
                let w = 0;
                for (let i = 0; i < parts.count; i++) {
                    const c = parts.itemAt(i);
                    if (c)
                        w += c.implicitWidth + (i > 0 ? spacing : 0);
                }
                return w;
            }

            x: root.width - width
            width: Math.min(naturalWidth, root.maxWidth)
            spacing: Ui.spaceXXS
            layoutDirection: Qt.LeftToRight

            // model-exempt: the keys of one combo, fixed while it is shown
            Repeater {
                id: parts
                model: line.tokens

                delegate: Row {
                    id: part
                    required property var modelData
                    spacing: Ui.spaceXXS

                    DriftLabel {
                        visible: !!part.modelData.or
                        anchors.verticalCenter: parent.verticalCenter
                        rightPadding: Ui.spaceXS
                        text: "or"
                        color: Ui.surfaceVariantText
                        font.pixelSize: Ui.textS
                        wrapMode: Text.NoWrap
                    }
                    Keycap {
                        visible: !part.modelData.or
                        width: visible ? implicitCapWidth : 0
                        text: part.modelData.cap ?? ""
                    }
                    DriftLabel {
                        visible: !!part.modelData.plus
                        anchors.verticalCenter: parent.verticalCenter
                        text: "+"
                        color: Ui.surfaceVariantText
                        font.pixelSize: Ui.textS
                        wrapMode: Text.NoWrap
                    }
                }
            }
        }
    }
}
