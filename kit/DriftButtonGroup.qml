import QtQuick
import "qs"
import "qs/valuekeys.js" as ValueKeys

// Segmented buttons, one choice: the chosen one is filled in the accent colour and carries a
// check, so the choice reads without colour. model: labels, or objects with `text`.
// Each segment has room for the check, so choosing never changes a width. Narrower than every
// segment at its width (`maximumWidth`, or the group's own width with `fillWidth`): less padding
// first, then more lines of segments, each line as wide as the group. A label never breaks; one
// wider than the whole group is cut, with the full text as tooltip.
Item {
    id: g

    property var model: []
    property int currentIndex: 0
    property string size: "m"
    property bool checkEnabled: true
    property bool fillWidth: false
    property real buttonHeight: size === "s" ? Sizes.buttonM : Sizes.buttonL
    // The narrowest segment: twice a small button's height, so a one-letter label still reads as a button.
    property real minButtonWidth: 2 * Sizes.buttonS
    property real buttonPadding: Ui.spaceL
    // The padding once the segments don't fit with `buttonPadding`.
    property real tightPadding: Ui.spaceS
    property real checkIconSize: Ui.iconS
    property real textSize: Ui.textS
    property real maximumWidth: -1
    property real spacing: Ui.spaceXXS
    // Bumped as segments are created, so the sizes below see them (rep.itemAt() alone does not
    // tell a binding; the segments' own properties do once they exist).
    property int built: 0
    readonly property int count: model ? model.length : 0
    readonly property real checkRoom: checkEnabled ? checkIconSize + Ui.spaceXS : 0
    readonly property var labelWidths: {
        built;
        const out = [];
        for (let i = 0; i < count; i++)
            out.push(rep.itemAt(i)?.labelWidth ?? 0);
        return out;
    }
    // Every segment on one line with its full padding.
    readonly property real naturalWidth: lineWidth(labelWidths.map(w => segmentWidth(w, buttonPadding)))
    readonly property real room: fillWidth ? width : maximumWidth > 0 ? maximumWidth : Infinity
    // Where each segment goes: { lines, padding, width, cells: [{ x, y, w, first, last }] }.
    readonly property var layout: {
        const n = count;
        if (n === 0)
            return { lines: 0, padding: buttonPadding, width: 0, cells: [] };
        let padding = buttonPadding;
        let widths = labelWidths.map(w => segmentWidth(w, padding));
        let lines = [labelWidths.map((w, i) => i)];
        if (lineWidth(widths) > room) {
            padding = tightPadding;
            widths = labelWidths.map(w => segmentWidth(w, padding));
            if (lineWidth(widths) > room) {
                // As few lines as fit, then as even as they go: 3 + 2, not 4 + 1.
                const count = split(widths, room).length;
                let cap = Math.max(lineWidth(widths) / count, ...widths);
                lines = split(widths, cap);
                while (lines.length > count && cap < room) {
                    cap = Math.min(room, cap + 4);
                    lines = split(widths, cap);
                }
            }
        }
        // Squeezed or filling: each line spans the room, the spare width shared by width.
        const stretch = isFinite(room) && (fillWidth || padding !== buttonPadding);
        const cells = [];
        let widest = 0;
        lines.forEach((line, li) => {
            const own = line.reduce((s, i) => s + widths[i], 0);
            const spare = room - own - (line.length - 1) * spacing;
            let x = 0;
            line.forEach((i, k) => {
                const w = stretch ? Math.max(1, widths[i] + spare * widths[i] / own) : widths[i];
                cells[i] = { x, y: li * (buttonHeight + spacing), w, first: k === 0, last: k === line.length - 1 };
                x += w + spacing;
            });
            widest = Math.max(widest, x - spacing);
        });
        return { lines: lines.length, padding, width: widest, cells };
    }
    signal selectionChanged(int index, bool selected)

    function segmentWidth(labelWidth, padding) {
        return Math.max(minButtonWidth, labelWidth + 2 * padding + checkRoom);
    }
    // Segments in order, a new line when the next one would pass `cap`: [[0, 1, 2], [3, 4]].
    function split(widths, cap) {
        const lines = [[]];
        let used = 0;
        widths.forEach((w, i) => {
            const line = lines[lines.length - 1];
            const add = (line.length > 0 ? spacing : 0) + w;
            if (line.length > 0 && used + add > cap) {
                lines.push([i]);
                used = w;
            } else {
                line.push(i);
                used += add;
            }
        });
        return lines;
    }
    function lineWidth(widths) {
        return widths.reduce((s, w) => s + w, 0) + Math.max(0, widths.length - 1) * spacing;
    }
    function label(i) {
        const m = model[i];
        return typeof m === "object" && m !== null ? (m.text ?? "") : String(m);
    }
    function pick(i) {
        if (i < 0 || i >= count || i === currentIndex)
            return;
        currentIndex = i;
        selectionChanged(i, true);
    }

    implicitWidth: layout.width
    implicitHeight: layout.lines > 0 ? layout.lines * buttonHeight + (layout.lines - 1) * spacing : 0
    opacity: enabled ? 1 : Ui.disabledLevel
    activeFocusOnTab: enabled
    Keys.onPressed: event => {
        const to = ValueKeys.segment(event.key, currentIndex, count);
        if (to >= 0) {
            pick(to);
            event.accepted = true;
        }
    }

    Repeater {
        id: rep
        model: g.count
        onItemAdded: g.built++

        delegate: Rectangle {
            id: seg
            required property int index
            readonly property var cell: g.layout.cells[index] ?? { x: 0, y: 0, w: g.minButtonWidth, first: true, last: true }
            readonly property bool on: index === g.currentIndex
            readonly property bool checked: on && g.checkEnabled
            readonly property real labelWidth: label.implicitWidth
            readonly property bool cut: label.truncated

            x: cell.x
            y: cell.y
            width: cell.w
            height: g.buttonHeight
            topLeftRadius: cell.first ? Ui.pill(height) : Ui.radiusXS
            bottomLeftRadius: cell.first ? Ui.pill(height) : Ui.radiusXS
            topRightRadius: cell.last ? Ui.pill(height) : Ui.radiusXS
            bottomRightRadius: cell.last ? Ui.pill(height) : Ui.radiusXS
            color: on ? Ui.primary : "transparent"
            border.width: on ? 0 : 1
            border.color: Ui.outlineVariant
            Accessible.role: Accessible.RadioButton
            Accessible.name: g.label(index)
            Accessible.checked: on
            StateLayer {
                hovered: hover.containsMouse
                pressed: hover.pressed
                tint: seg.on ? Ui.onPrimary : Ui.surfaceText
            }

            // The check and the label, centred together (bindings, no positioner).
            Item {
                anchors.centerIn: parent
                width: label.x + label.width
                height: Math.max(label.height, check.height)
                DriftIcon {
                    id: check
                    visible: seg.checked
                    anchors.verticalCenter: parent.verticalCenter
                    name: "check"
                    size: g.checkIconSize
                    color: Ui.onPrimary
                }
                Text {
                    id: label
                    x: seg.checked ? check.width + Ui.spaceXS : 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: g.label(seg.index)
                    width: Math.min(implicitWidth, seg.width - 2 * g.layout.padding - (seg.checked ? g.checkRoom : 0))
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    maximumLineCount: 1
                    color: seg.on ? Ui.onPrimary : Ui.surfaceText
                    font.family: Ui.fontFamily
                    font.pixelSize: g.textSize
                    font.weight: Ui.fontWeightMedium
                    renderType: Text.NativeRendering
                }
            }

            // Keyboard focus: the ring around the chosen segment.
            FocusRing {
                target: g
                show: seg.on
                topLeftRadius: seg.topLeftRadius
                bottomLeftRadius: seg.bottomLeftRadius
                topRightRadius: seg.topRightRadius
                bottomRightRadius: seg.bottomRightRadius
            }

            MouseArea {
                id: hover
                anchors.fill: parent
                hoverEnabled: true
                enabled: g.enabled
                cursorShape: Qt.PointingHandCursor
                onClicked: g.pick(seg.index)
            }

            DriftTip {
                shown: hover.containsMouse && seg.cut
                text: g.label(seg.index)
            }
        }
    }
}
