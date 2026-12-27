import QtQuick
import "../../kit"
import "../../kit/qs"
import "../../kit/motion"
import "../../kit/motion/motion.js" as M
import "../../kit/bar/layout.js" as Layout
import "chips.js" as Chips

// Settings → Bar → Layout: a picture of the bar, one band per zone, its chips at the left,
// in the middle (Time on the middle line, as its colon is on the screen) and at the right, and under
// it what is not on the bar. Every edit is written at once, so the bar follows.
// - Pointer: a chip is dragged to a place in any zone, the others make room; dragged under the
//   picture, or by its cross, it leaves the bar. A click opens a widget's settings, a click on one
//   that is not on the bar puts it where it belongs.
// - Keyboard: the picture and the rest are one Tab stop each. The arrows go from chip to chip,
//   Shift + Left/Right moves the chip (past a zone's end into the next), Shift + Up/Down puts it in
//   the zone before or after, Delete takes it off, Enter does what a click does.
// "Reset to default" shows while the layout differs from the bar's default.
//
// A chip keeps its item while it moves (its key, chips.js): the pointer's grab and the keyboard's
// focus stay, and it slides. While dragged it stays as a dim place holder where it would land and a
// copy follows the pointer; it is never hidden, or Qt takes the grab from it. Everything is
// placed from `geo`, worked out from the layout and the names alone, never from the items' sizes.
Item {
    id: editor

    required property var page

    // A row container in a DriftCard: full width, no slot painted behind it.
    readonly property bool isSettingsRow: true
    readonly property bool transparentSlot: true

    readonly property var layout: {
        const conf = {};
        for (const z of Layout.zones)
            conf[Layout.key(z)] = page.v(Layout.key(z));
        return Layout.read(conf);
    }
    readonly property var titles: ({ left: "Left", center: "Centre", right: "Right" })
    readonly property var keys: Layout.zones.map(z => Layout.key(z))
    readonly property bool modified: page.resets?.isDefault(keys) === false
    // Every widget, the bar's own and the drop-ins too, then the marks: { id, name, icon, page, what }.
    readonly property var widgets: Layout.widgets(Parts.list).map(w => Object.assign({ what: Parts.list.find(p => p.id === w.id)?.what ?? w.what ?? "" }, w)).concat(UserWidgets.list.map(w => ({
                id: w.id,
                name: w.name,
                icon: w.icon,
                page: w.storeId,
                what: w.description ?? "",
                zone: w.zone
            })))
    readonly property var known: widgets.concat(Layout.marks)
    // What is not on the bar, by name, then a separator and a spacer.
    readonly property var addable: offKeys(slots).map(k => info(Chips.idOf(k)))

    // The layout as chip keys (chips.js), carried over from edit to edit.
    property var slots: Chips.rekey(null, { left: [], center: [], right: [] })
    onLayoutChanged: {
        if (JSON.stringify(Chips.ids(slots)) !== JSON.stringify(layout)) {
            sliding = glide;
            slots = Chips.rekey(slots, layout);
        }
    }

    // The drag under way: the chip that moves, the chip that was pressed (another one while a mark
    // comes from below: that stays there for the next), where in it, the pointer in the editor and
    // where the chip would land ({ zone, index }; null: off the bar).
    property string dragKey: ""
    property string heldKey: ""
    property point grab
    property point at
    property var target: null
    readonly property bool dragging: dragKey !== ""
    // The page's Flickable, scrolled while the pointer is near its top or bottom edge, and the
    // pointer in it.
    property Item flick: null
    property point pointer

    // The chip Tab lands on in the picture and in what is off the bar.
    property string barKey: ""
    property string offKey: ""
    // The chip that takes the focus once it is there.
    property string focusNext: ""

    readonly property bool glide: !M.reduced(Ui.motion)
    // Chips slide after an edit or while one is dragged, not when the window gets another width.
    property bool sliding: false
    onWidthChanged: sliding = false

    readonly property var measures: ({ chip: Sizes.controlS, gap: Ui.spaceXS, lineGap: Ui.spaceXS, middle: width / 2 - pad - nameWidth })
    readonly property real chipPad: Ui.spaceS + Ui.spaceXXS
    readonly property real pad: Ui.spaceM
    // size-exempt: room for a zone's name beside its chips, and the width from which it stands there
    readonly property real nameWidth: width >= 560 ? 68 : 0
    readonly property real room: Math.max(0, width - 2 * pad - nameWidth)

    function info(id) {
        return known.find(w => w.id === id) ?? { id: id, name: id, icon: "extension", page: "", what: "" };
    }
    // What a click on a chip opens: the widget's page; "" for the dots and the marks.
    function pageOf(id) {
        return id === "workspaces" || Layout.isMark(id) ? "" : info(id).page ?? "";
    }

    FontMetrics {
        id: names
        font.family: Ui.fontFamily
        font.pixelSize: Ui.textS
    }
    // A separator on the bar is only its mark, a spacer a wider gap.
    function widthOf(key) {
        const id = Chips.idOf(key);
        if (key.includes("#"))
            return id === "separator" ? Ui.spaceL : 2 * Ui.spaceXL;
        return Math.min(room, Math.ceil(names.advanceWidth(info(id).name)) + 1 + Ui.iconS + Ui.spaceSM + 2 * chipPad);
    }
    function offKeys(slots) {
        const on = Chips.ids(slots);
        return Layout.unused(on, widgets.map(w => w.id)).sort((a, b) => info(a).name.localeCompare(info(b).name)).concat(Layout.marks.map(m => m.id + "+"));
    }

    // Where everything sits for `slots`: { spots: { key: { x, y, w } }, bands: { zone: { top, height,
    // cells } }, barHeight, offTop, height }.
    function place(slots) {
        const out = { spots: {}, bands: {} };
        const names = nameWidth > 0 ? 0 : Ui.spaceL + Ui.spaceXS;
        let y = pad;
        for (const z of Layout.zones) {
            const f = Chips.flow(slots[z].map(widthOf), room, z, slots[z].indexOf("time") >= 0 && z === "center" ? slots[z].indexOf("time") : -1, measures);
            out.bands[z] = { top: y, height: names + f.height, cells: f.cells, chips: y + names };
            slots[z].forEach((k, i) => out.spots[k] = { x: pad + nameWidth + f.cells[i].x, y: y + names + f.cells[i].y, w: f.cells[i].w });
            y += names + f.height + Ui.spaceS;
        }
        out.barHeight = y - Ui.spaceS + pad;
        out.offTop = out.barHeight + Ui.groupGap;
        y = out.offTop + pad + Sizes.buttonM + Ui.spaceS;
        const off = offKeys(slots);
        const f = Chips.flow(off.map(widthOf), width - 2 * pad, "left", -1, measures);
        off.forEach((k, i) => out.spots[k] = { x: pad + f.cells[i].x, y: y + f.cells[i].y, w: f.cells[i].w });
        out.height = y + f.height + pad;
        return out;
    }
    readonly property var shownSlots: dragging ? Chips.put(slots, dragKey, target) : slots
    readonly property var geo: place(shownSlots)
    // Without the dragged chip: what the pointer is held against, so making room moves no target.
    property var restGeo: null

    width: parent?.width ?? 0
    implicitHeight: geo.height
    height: implicitHeight

    // ---- edits

    function write(next) {
        sliding = glide;
        const before = layout;
        slots = next;
        page.setMany(Layout.changes(before, Chips.ids(next)));
    }
    function keyAt(from) {
        return slots[from.zone]?.[from.index] ?? "";
    }
    // The chip `id` at `from` to `to` ({ zone, index }, the index counted without it).
    function move(id, from, to) {
        if (Chips.idOf(keyAt(from)) === id)
            write(Chips.put(slots, keyAt(from), to));
    }
    // One place on (1) or back (-1); past a zone's end into the next.
    function step(id, from, by) {
        const to = Chips.stepped(slots, from, by);
        if (to)
            move(id, from, to);
    }
    // To another zone, on the side that faces where it came from (Centre → Left: Left's end).
    function toZone(id, from, zone) {
        if (zone === undefined || zone === from.zone)
            return;
        const before = Layout.zones.indexOf(zone) < Layout.zones.indexOf(from.zone);
        move(id, from, { zone: zone, index: before ? slots[zone].length : 0 });
    }
    // Off the bar; the keyboard goes on with the chip that takes its place.
    function remove(id, from) {
        const key = keyAt(from);
        if (Chips.idOf(key) !== id)
            return;
        const order = barOrder();
        const i = order.indexOf(key);
        const next = order[i + 1] ?? order[i - 1] ?? "";
        const focused = chipOf(key)?.activeFocus === true;
        write(Chips.put(slots, key, null));
        barKey = next;
        if (focused)
            focusChip(next !== "" ? next : offKeys(slots)[0]);
    }
    function add(id, zone) {
        const key = Layout.isMark(id) ? Chips.freshKey(slots, id) : id;
        write(Chips.put(slots, key, { zone: zone, index: slots[zone].length }));
        return key;
    }
    // A chip from below where it belongs: a widget beside its neighbours of the default layout, a
    // mark after the chip the keyboard was on last (at the right end without one).
    function addHome(id) {
        const mark = Layout.isMark(id);
        const after = mark ? Chips.find(slots, barKey) : null;
        let key = id;
        if (mark) {
            key = Chips.freshKey(slots, id);
            write(Chips.put(slots, key, after ? { zone: after.zone, index: after.index + 1 } : { zone: "right", index: slots.right.length }));
        } else {
            const next = Layout.turnOn(layout, id, Layout.read(page.defaults), info(id).zone ?? "right");
            const zone = Layout.zoneOf(next, id);
            write(Chips.put(slots, id, { zone: zone, index: next[zone].indexOf(id) }));
        }
        barKey = key;
        return key;
    }
    function reset() {
        sliding = glide;
        page.resets?.resetToDefault(keys);
    }
    // What a click or Enter does.
    function activate(key) {
        const id = Chips.idOf(key);
        if (!Chips.find(slots, key)) {
            const fresh = addHome(id);
            focusChip(fresh);
        } else if (id === "tray") {
            DriftNav.find("driftBar", "Tray");
        } else if (pageOf(id) !== "") {
            DriftNav.open(pageOf(id));
        }
    }

    // ---- the keyboard

    function barOrder() {
        return slots.left.concat(slots.center, slots.right);
    }
    function chipOf(key) {
        for (let i = 0; i < chips.count; i++)
            if (chips.itemAt(i)?.key === key)
                return chips.itemAt(i);
        return null;
    }
    function focusChip(key) {
        const c = chipOf(key);
        focusNext = c ? "" : key;
        c?.forceActiveFocus(Qt.TabFocusReason);
    }
    function pressed(key, event) {
        const from = Chips.find(slots, key);
        const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
        const side = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0;
        const line = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0;
        const id = Chips.idOf(key);
        if (event.key === Qt.Key_Escape && dragging) {
            cancel();
        } else if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) {
            return;
        } else if (Press.activates(event)) {
            activate(key);
        } else if (from && (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace)) {
            remove(id, from);
        } else if (shift && from && side !== 0) {
            step(id, from, side);
        } else if (shift && from && line !== 0) {
            toZone(id, from, Layout.zones[Layout.zones.indexOf(from.zone) + line]);
        } else if (side !== 0 || event.key === Qt.Key_Home || event.key === Qt.Key_End) {
            const order = from ? barOrder() : offKeys(slots);
            const i = order.indexOf(key) + side;
            focusChip(order[event.key === Qt.Key_Home ? 0 : event.key === Qt.Key_End ? order.length - 1 : Math.max(0, Math.min(order.length - 1, i))]);
        } else if (line !== 0) {
            const to = Chips.lineStep(geo.spots, key, line);
            if (to !== "")
                focusChip(to);
        } else {
            return;
        }
        event.accepted = true;
    }

    // ---- dragging

    function scroller() {
        let p = parent;
        while (p && !(p.contentY !== undefined && p.flickableDirection !== undefined))
            p = p.parent;
        return p;
    }
    // `key` pressed at `held` (in the chip), the pointer now at `p` (in the editor).
    function begin(key, held, p) {
        flick = scroller();
        sliding = glide;
        heldKey = key;
        grab = held;
        const moving = key.endsWith("+") ? Chips.freshKey(slots, Chips.idOf(key)) : key;
        restGeo = place(Chips.put(slots, moving, null));
        target = Chips.find(slots, key);
        dragKey = moving;
        drag(p);
    }
    function drag(p) {
        at = p;
        target = aim(p.x - grab.x + widthOf(dragKey) / 2, p.y);
    }
    // Where a chip with its middle at `x` and the pointer at `y` lands: the band that holds it (above
    // the first: the first) and the place among its chips; under the picture: off the bar.
    function aim(x, y) {
        const g = restGeo ?? geo;
        if (y > g.barHeight + Ui.groupGap)
            return null;
        let zone = Layout.zones[0];
        for (const z of Layout.zones)
            if (y >= g.bands[z].top - Ui.spaceS / 2)
                zone = z;
        const b = g.bands[zone];
        return { zone: zone, index: Chips.indexAt(b.cells, x - pad - nameWidth, y - b.chips, measures) };
    }
    function drop() {
        if (!dragging)
            return;
        const next = shownSlots;
        const key = dragKey;
        cancel();
        write(next);
        if (Chips.find(next, key))
            barKey = key;
    }
    function cancel() {
        dragKey = "";
        heldKey = "";
        target = null;
        restGeo = null;
        flick = null;
    }

    // Near the page's top or bottom edge the page scrolls, faster the closer the pointer is.
    readonly property real edgeSpeed: {
        if (!dragging || !flick)
            return 0;
        const band = 56;
        if (pointer.y < band)
            return -Math.ceil(16 * (band - pointer.y) / band);
        if (pointer.y > flick.height - band)
            return Math.ceil(16 * (pointer.y - flick.height + band) / band);
        return 0;
    }
    Timer {
        interval: 16 // one scroll step per frame while the pointer is at the edge, not a transition
        repeat: true
        running: editor.edgeSpeed !== 0
        onTriggered: {
            const f = editor.flick;
            const end = f.originY + Math.max(0, f.contentHeight - f.height);
            const y = Math.max(f.originY, Math.min(end, f.contentY + editor.edgeSpeed));
            if (y === f.contentY)
                return;
            f.contentY = y;
            editor.drag(editor.mapFromItem(f, editor.pointer.x, editor.pointer.y));
        }
    }

    // ---- look

    // A chip's face: a widget's icon and name (a plus before the name of one that is not on the
    // bar), a separator as the bar draws it, a spacer as a gap between two arrows.
    component Face: Rectangle {
        id: face
        property string key
        property bool off: false
        property bool hovered: false
        property bool held: false
        readonly property var item: editor.info(Chips.idOf(key))
        readonly property bool bare: key.includes("#")
        readonly property string mark: bare && item.id === "separator" ? String(editor.page.v("separator")) : ""

        radius: Ui.radiusS
        color: mark !== "" && !held ? "transparent" : off || bare ? Ui.rowColor : Ui.surfaceContainerHighest
        border.width: (off || bare) && mark === "" ? 1 : 0
        border.color: Ui.outlineVariant

        StateLayer {
            hovered: face.hovered
        }
        DriftIcon {
            id: icon
            visible: !face.bare
            x: editor.chipPad
            anchors.verticalCenter: parent.verticalCenter
            name: face.off ? "add" : face.item.icon
            size: Ui.iconS
            color: Ui.surfaceVariantText
        }
        DriftLabel {
            visible: !face.bare
            x: icon.x + icon.width + Ui.spaceSM
            width: parent.width - x - editor.chipPad + 1
            height: parent.height
            text: face.item.name
            wrapMode: Text.NoWrap
            font.pixelSize: Ui.textS
        }
        Rectangle {
            visible: face.mark === "dot" || face.mark === "line"
            anchors.centerIn: parent
            width: face.mark === "line" ? 1 : Ui.spaceXS
            height: face.mark === "line" ? Ui.iconS : width
            radius: Ui.circle(width)
            color: Ui.outline
        }
        DriftIcon {
            visible: face.bare && face.mark !== "dot" && face.mark !== "line"
            anchors.centerIn: parent
            name: face.mark !== "" ? "more_vert" : "arrow_range"
            size: Ui.iconS
            color: Ui.outline
        }
    }

    // The bar.
    Rectangle {
        objectName: "barPicture"
        width: editor.width
        height: editor.geo.barHeight
        color: Ui.surface
        topLeftRadius: Ui.groupOuterRadius
        topRightRadius: Ui.groupOuterRadius
        bottomLeftRadius: Ui.groupInnerRadius
        bottomRightRadius: Ui.groupInnerRadius
        border.width: 1
        border.color: Ui.rowColor
    }
    Repeater {
        model: ["left", "center", "right"]

        delegate: DriftLabel {
            required property string modelData
            readonly property var band: editor.geo.bands[modelData]
            x: editor.pad
            y: band.top
            height: editor.nameWidth > 0 ? editor.measures.chip : band.chips - band.top
            text: editor.titles[modelData]
            wrapMode: Text.NoWrap
            font.pixelSize: Ui.textS
            color: Ui.surfaceVariantText
        }
    }

    // What is not on it.
    Rectangle {
        y: editor.geo.offTop
        width: editor.width
        height: editor.geo.height - y
        color: Ui.rowColor
        topLeftRadius: Ui.groupInnerRadius
        topRightRadius: Ui.groupInnerRadius
        bottomLeftRadius: Ui.groupOuterRadius
        bottomRightRadius: Ui.groupOuterRadius

        StateLayer {
            objectName: "offZone"
            hovered: editor.dragging && editor.target === null
        }
        DriftLabel {
            x: editor.pad
            y: editor.pad
            height: Sizes.buttonM
            text: editor.dragging && editor.target === null ? "Drop it here to take it off the bar" : "Not on the bar"
            wrapMode: Text.NoWrap
            font.pixelSize: Ui.textS
            color: Ui.surfaceVariantText
        }
        PillButton {
            objectName: "reset"
            visible: editor.modified
            anchors.right: parent.right
            anchors.rightMargin: editor.pad
            y: editor.pad
            iconName: "restart_alt"
            text: "Reset to default"
            onClicked: editor.reset()
        }
    }

    KeyedModel {
        id: rows
        source: editor.shownSlots.left.concat(editor.shownSlots.center, editor.shownSlots.right, editor.offKeys(editor.shownSlots))
    }
    Repeater {
        id: chips
        model: rows

        delegate: Item {
            id: chip
            required property string key
            required property bool leaving
            readonly property string itemId: Chips.idOf(key)
            readonly property var from: Chips.find(editor.slots, key)
            readonly property string zone: from?.zone ?? ""
            readonly property string name: editor.info(itemId).name
            readonly property bool lifted: editor.dragKey === key
            // Where it is, kept while it leaves.
            property var spot: ({ x: 0, y: 0, w: 0 })
            readonly property var place: editor.geo.spots[key]
            onPlaceChanged: if (place)
                spot = place
            readonly property bool hovered: area.containsMouse || cross.containsMouse

            x: spot.x
            y: spot.y
            width: spot.w
            height: editor.measures.chip
            z: hovered || activeFocus ? 2 : 1
            opacity: motion.o * (lifted ? Ui.quietLevel : 1)
            scale: motion.s

            activeFocusOnTab: !leaving && key === (from ? (editor.barOrder().includes(editor.barKey) ? editor.barKey : editor.barOrder()[0]) : (editor.offKeys(editor.slots).includes(editor.offKey) ? editor.offKey : editor.offKeys(editor.slots)[0]))
            onActiveFocusChanged: {
                if (!activeFocus)
                    return;
                if (from)
                    editor.barKey = key;
                else
                    editor.offKey = key;
            }
            Accessible.role: Accessible.ListItem
            Accessible.name: name + (from ? ", " + editor.titles[from.zone] + ", " + (from.index + 1) + " of " + editor.slots[from.zone].length : ", not on the bar")
            Accessible.description: from ? "Shift with the arrows moves it, Delete takes it off the bar" : "Enter puts it on the bar"
            Accessible.onPressAction: editor.activate(key)
            Keys.onPressed: event => editor.pressed(key, event)

            Component.onCompleted: {
                if (place)
                    spot = place;
                arrived = true;
                if (editor.focusNext === key) {
                    editor.focusNext = "";
                    Qt.callLater(() => chip.forceActiveFocus(Qt.TabFocusReason));
                }
            }
            property bool arrived: false
            Appear {
                id: motion
                shown: chip.arrived && !chip.leaving
                cfg: Ui.motion
                onPresentChanged: if (!present && chip.leaving)
                    rows.done(chip.key)
            }

            Behavior on x {
                enabled: editor.sliding && chip.arrived
                NumberAnimation {
                    duration: M.moveMs(Ui.motion)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: M.microCurve(Ui.motion)
                }
            }
            Behavior on y {
                enabled: editor.sliding && chip.arrived
                NumberAnimation {
                    duration: M.moveMs(Ui.motion)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: M.microCurve(Ui.motion)
                }
            }

            Face {
                anchors.fill: parent
                key: chip.key
                off: !Chips.find(editor.shownSlots, chip.key)
                hovered: chip.hovered && !editor.dragging
            }
            FocusRing {
                id: ring
                radius: Ui.radiusS
            }

            MouseArea {
                id: area
                property point pressedAt
                anchors.fill: parent
                enabled: !chip.leaving
                hoverEnabled: true
                preventStealing: true
                cursorShape: editor.dragging ? Qt.ClosedHandCursor : chip.from && editor.pageOf(chip.itemId) === "" ? Qt.OpenHandCursor : Qt.PointingHandCursor
                onPressed: mouse => {
                    pressedAt = Qt.point(mouse.x, mouse.y);
                    chip.forceActiveFocus(Qt.MouseFocusReason);
                }
                onPositionChanged: mouse => {
                    if (!pressed)
                        return;
                    const p = mapToItem(editor, mouse.x, mouse.y);
                    if (editor.dragging)
                        editor.drag(p);
                    else if (Math.abs(mouse.x - pressedAt.x) + Math.abs(mouse.y - pressedAt.y) >= 6)
                        editor.begin(chip.key, pressedAt, p);
                    if (editor.flick)
                        editor.pointer = mapToItem(editor.flick, mouse.x, mouse.y);
                }
                property bool dragged: false
                onReleased: {
                    dragged = editor.dragging;
                    editor.drop();
                }
                onClicked: if (!dragged)
                    editor.activate(chip.key)
                onCanceled: editor.cancel()
            }

            // Off the bar with one click, on the chip's corner while the pointer is on it.
            Rectangle {
                visible: !!chip.from && chip.hovered && !editor.dragging && !area.pressed
                // Above a separator, too narrow to be held beside it.
                readonly property bool above: parent.width < 2 * width
                x: above ? Math.round((parent.width - width) / 2) : parent.width - Math.round(width * 2 / 3)
                y: -Math.round(height * (above ? 3 / 4 : 1 / 3))
                width: Ui.iconM
                height: Ui.iconM
                radius: Ui.circle(width)
                color: Ui.primary

                DriftIcon {
                    anchors.centerIn: parent
                    name: "close"
                    size: Ui.iconS
                    color: Ui.onPrimary
                }
                MouseArea {
                    id: cross
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: editor.remove(chip.itemId, chip.from)
                }
            }

            DriftTip {
                shown: (area.containsMouse || cross.containsMouse || ring.shown) && !editor.dragging && !chip.leaving
                text: {
                    const what = cross.containsMouse ? "Take it off the bar" : editor.info(chip.itemId).what || chip.name;
                    return ring.shown ? what + "\n" + (chip.from ? "Shift + arrows: move  ·  Delete: take it off" : "Enter: put it on the bar") : what;
                }
            }
        }
    }

    // The dragged chip under the pointer.
    Face {
        objectName: "dragCopy"
        visible: editor.dragging
        key: editor.dragKey
        held: true
        x: editor.at.x - editor.grab.x
        y: editor.at.y - editor.grab.y
        width: visible ? editor.widthOf(editor.dragKey) : 0
        height: editor.measures.chip
        color: Ui.secondaryContainer
        border.width: 2
        border.color: Ui.primary
        z: 10
    }
}
