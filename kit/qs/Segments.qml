import QtQuick
import "../motion/motion.js" as M
import "valuekeys.js" as ValueKeys

// A choice of two to four options in a popout: one look and one key table for the power
// profiles and the Performance tabs. `model` is a list of keys, or of { key, label, icon };
// `current` the chosen key; `picked(key)` asks for another. The chosen one is filled, its icon
// filled and its name bold, so it reads without colour; the fill slides with the size motion.
// Tab reaches the chosen segment; Left, Right, Home and End pick the one beside it or at an end
// (as radio buttons do), Enter or Space pick the focused one. `tabs` names them as tabs for a
// screen reader (a page per option) instead of radio buttons; `itemName` gives each segment the
// objectName `itemName + key`, for tests; `labelFor(key)` names plain keys (CPU for "cpu").
// The segments share the width by their content: each gets its icon and its name (measured
// bold, so picking one moves nothing) plus the same padding, and what is left over or missing is
// shared out equally, so every label has the same space before its icon and after its name. Short of
// room, no segment gets less than its icon and padding (`floor`), and the names elide.
Item {
    id: segs

    property var model: []
    property string current: ""
    property bool tabs: false
    property string itemName: ""
    property var labelFor: null

    signal picked(string key)

    // Reads each segment's content width into `natural` (the delegates report a change).
    function measure() {
        const out = [];
        for (let i = 0; i < model.length; i++) {
            const it = cells.itemAt(i);
            out.push(it ? it.natural : 0);
        }
        if (JSON.stringify(out) !== JSON.stringify(natural))
            natural = out;
    }
    onModelChanged: Qt.callLater(measure)

    function keyOf(m) {
        return typeof m === "string" ? m : m.key;
    }
    function labelOf(m) {
        return typeof m === "string" ? (labelFor ? labelFor(m) : m) : (m.label ?? m.key);
    }
    function iconOf(m) {
        return typeof m === "string" ? "" : (m.icon ?? "");
    }

    readonly property var keys: model.map(keyOf)
    readonly property int index: Math.max(0, keys.indexOf(current))
    // The room around a segment's content: the fill's inset and the padding inside the fill.
    readonly property real pad: Sizes.spaceXS + Sizes.spaceSM
    // Each segment's content (icon, gap, bold name), as the delegates measure it.
    property var natural: []
    readonly property var widths: {
        const n = model.length;
        if (n === 0)
            return [];
        const need = [];
        for (let i = 0; i < n; i++)
            need.push((natural[i] ?? 0) + 2 * pad);
        const extra = (width - need.reduce((a, b) => a + b, 0)) / n;
        const floor = 2 * pad + (iconOf(model[0]) !== "" ? Sizes.iconM : 0);
        return need.map(w => Math.max(floor, w + extra));
    }
    readonly property var starts: {
        const out = [];
        let x = 0;
        for (const w of widths) {
            out.push(Math.round(x));
            x += w;
        }
        return out;
    }
    function cellX(i) {
        return starts[i] ?? 0;
    }
    function cellW(i) {
        return i < 0 || i >= starts.length ? 0 : (i + 1 < starts.length ? starts[i + 1] : Math.round(starts[i] + widths[i])) - starts[i];
    }

    // The segment the keys go to from `from`, or -1 (the one key table, valuekeys.js).
    function target(key, from) {
        return ValueKeys.segment(key, from, model.length);
    }

    implicitHeight: Sizes.controlS
    Accessible.role: tabs ? Accessible.PageTabList : Accessible.Grouping

    Rectangle {
        anchors.fill: parent
        radius: Sizes.pill(height)
        color: Colours.card
    }

    Rectangle {
        objectName: "segmentsFill"
        visible: segs.keys.includes(segs.current)
        x: segs.cellX(segs.index) + Sizes.spaceXS
        y: Sizes.spaceXS
        width: segs.cellW(segs.index) - 2 * Sizes.spaceXS
        height: segs.height - 2 * Sizes.spaceXS
        radius: Sizes.pill(height)
        color: Colours.selected
        Behavior on x {
            enabled: !M.reduced(DriftSettings.motion)
            NumberAnimation {
                duration: M.moveMs(DriftSettings.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.sizeCurve(DriftSettings.motion)
            }
        }
        Behavior on width {
            enabled: !M.reduced(DriftSettings.motion)
            NumberAnimation {
                duration: M.moveMs(DriftSettings.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.sizeCurve(DriftSettings.motion)
            }
        }
    }

    Item {
        anchors.fill: parent

        Repeater {
            id: cells
            model: segs.model

            delegate: Item {
                id: seg
                required property var modelData
                required property int index
                readonly property string key: segs.keyOf(modelData)
                readonly property bool on: key === segs.current

                // Icon, gap and the bold name: what this segment needs besides the padding.
                readonly property real natural: (icon.visible ? icon.width + content.spacing : 0) + bold.implicitWidth

                objectName: segs.itemName !== "" ? segs.itemName + key : ""
                x: segs.cellX(index)
                width: segs.cellW(index)
                height: segs.height
                onNaturalChanged: segs.measure()
                Component.onCompleted: segs.measure()
                activeFocusOnTab: seg.on || (!segs.keys.includes(segs.current) && seg.index === 0)
                Accessible.role: segs.tabs ? Accessible.PageTab : Accessible.RadioButton
                Accessible.name: segs.labelOf(modelData)
                Accessible.checkable: true
                Accessible.checked: seg.on
                Keys.onPressed: event => {
                    if (Press.activates(event)) {
                        segs.picked(seg.key);
                        event.accepted = true;
                        return;
                    }
                    const to = segs.target(event.key, seg.index);
                    if (to < 0)
                        return;
                    const next = cells.itemAt(to);
                    if (next) {
                        next.forceActiveFocus(Qt.TabFocusReason);
                        if (!next.on)
                            segs.picked(next.key);
                    }
                    event.accepted = true;
                }

                Rectangle {
                    x: Sizes.spaceXS
                    y: Sizes.spaceXS
                    width: parent.width - 2 * Sizes.spaceXS
                    height: parent.height - 2 * Sizes.spaceXS
                    radius: Sizes.pill(height)
                    color: Colours.fill(false, tap.pressed, hover.hovered)

                    // The keyboard's place: the kit's ring, not a selected row's border.
                    FocusRing {
                        target: seg
                        radius: parent.radius
                    }
                }

                // Measures the name bold, the width it takes when chosen.
                PopoutText {
                    id: bold
                    visible: false
                    role: "title"
                    text: segs.labelOf(seg.modelData)
                }

                Row {
                    id: content
                    objectName: "segmentContent"
                    x: Math.round((parent.width - width) / 2)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(seg.natural, parent.width - 2 * segs.pad)
                    spacing: Sizes.spaceSM

                    MaterialIcon {
                        id: icon
                        visible: name !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        name: segs.iconOf(seg.modelData)
                        size: Sizes.iconM
                        filled: seg.on
                    }
                    // The chosen one bold (the title role), so it reads without colour. As wide as
                    // the bold name, the name centred in it: picking one moves no label.
                    PopoutText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, content.width - (icon.visible ? icon.width + content.spacing : 0))
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        role: seg.on ? "title" : "quiet"
                        text: segs.labelOf(seg.modelData)
                    }
                }

                TapHandler {
                    id: tap
                    onTapped: segs.picked(seg.key)
                }
                HoverHandler {
                    id: hover
                    cursorShape: Qt.PointingHandCursor
                }
            }
        }
    }
}
