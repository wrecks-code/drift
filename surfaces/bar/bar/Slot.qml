import QtQuick
import "../kit/qs"
import "../kit/bar"
import qs
import "../kit/qs/settings.js" as DS
import "../kit/bar/widget.js" as W

// One widget in the Drift bar, built in (parts/<id>/Widget.qml), the bar's own (workspaces, tray)
// or a drop-in (~/.config/drift/widgets): one contract for all (docs/WIDGETS.md). The widget's
// root item is the pill; the slot hands in what it declares (`look`, `conf`, `bar`,
// `popoutOpen`, `expanded`) and reads what it offers (`popout`, `popoutTitle`, `popoutBare`, `popoutWidth`,
// `popoutActions`, `quickAction()`, `moving`). The clicks are the slot's: left
// opens the popout, right the widget's settings page (always), middle its quick action. Framed as bare pills: the
// host's padding on each side, 30 px tall, no background unless Settings → Bar gives each run of widgets one. A pill that comes and goes
// (DriftReveal) takes its padding with it as it reveals, so the neighbours slide once.
Item {
    id: slot

    // The bar (BarStrip) this slot sits in, the widget's id in its layout and what BarStrip knows
    // of it: { url, store, defaults, name, popoutWidth, builtin, exceptions }.
    property var strip: null
    property string slotId: ""
    property var def: null
    readonly property var screen: strip?.screen ?? null

    readonly property Item pill: loader.item
    // Its settings: the defaults with the stored values over them, live.
    // The base settings (kit/bar/widget.js: `display`) under the widget's own.
    readonly property var stored: def ? DS.read(DriftSettings.store(def.store ?? ""), W.withBase(def.defaults)) : ({})
    // What the widget gets: Compact while a narrow bar folds it (`folded`, BarStrip.refit).
    readonly property var conf: W.folded(stored, folded)

    // Narrow bars (docs/WIDGETS.md): BarStrip folds the pill to its short form or drops it out
    // while its half of the bar has no room. A pill can fold when it declares `expanded`.
    property bool folded: false
    property bool dropped: false
    readonly property bool foldable: !!pill && "expanded" in pill
    // What the strip measures with, learned from the pill once its width rested (`settle`): its
    // width in the full form and in the short form (-1: not seen yet), and the width it had when
    // it folded: it unfolds only once that fits again, so it never folds and unfolds in turn.
    property real fullWidth: -1
    property real shortWidth: -1
    property real foldWidth: -1
    // The content of the pill's BarDetails (what folds away) is laid out while folded too: its
    // width now, and its width once the pill rested folded (-1: not yet since it folded). What
    // the folded content grew or shrank by since, the full form did too: a Window Title
    // folded for a long title unfolds once its new, short title fits.
    readonly property real detailWidth: details(pill)
    property real foldDetail: -1
    // Its natural width, also while dropped (0 px in the bar then): the pill's content laid out in
    // the form it has now, with the host's padding. The strip plans a dropped pill back with it.
    readonly property real natWidth: present ? Math.round((pill.natW ?? pill.implicitWidth) + 2 * pad) + lead : 0
    // The full width the strip plans a folded pill back with: the one it had when it folded, moved
    // by what its folded content changed since. Content that did not change: exactly that width.
    readonly property real fullForm: foldDetail < 0 ? foldWidth : Math.max(0, foldWidth + detailWidth - foldDetail)
    function details(item) {
        if (!item)
            return 0;
        if ("detail" in item && "natW" in item)
            return item.natW;
        return Array.from(item.children).reduce((n, c) => n + details(c), 0);
    }
    // Something in the pill comes or goes (a DriftReveal, a BarDetail, the pill itself).
    readonly property bool playing: plays(pill)
    function plays(item) {
        return !!item && (item.playing === true || Array.from(item.children).some(plays));
    }
    onFoldedChanged: {
        // A pill still growing in (DriftReveal) counts with the width it grows to.
        if (folded)
            foldWidth = Math.max(fullWidth, implicitWidth, pill?.natW !== undefined ? Math.round(pill.natW + 2 * pad) + lead : 0);
        foldDetail = -1;
        settle.restart();
    }
    onImplicitWidthChanged: settle.restart()
    Timer {
        id: settle
        interval: 400
        onTriggered: {
            if (!slot.foldable)
                return;
            // A width that rests while something in the pill still has to move is not one to learn:
            // a fold waiting for its first frame was taken for the short form, and the strip dropped
            // the pill for it.
            if (slot.playing) {
                restart();
                return;
            }
            // The content's own width, not the pill's: no motion to wait for, and a short form
            // with nothing in it (an app icon not found) still counts.
            if (slot.folded && slot.foldDetail < 0)
                slot.foldDetail = slot.detailWidth;
            if (!slot.present || slot.dropped || slot.reveal < 1)
                return;
            if (slot.conf.display === "compact")
                slot.shortWidth = slot.implicitWidth;
            else if (slot.expanded)
                slot.fullWidth = slot.implicitWidth;
        }
    }

    readonly property Component popout: pill?.popout ?? null
    readonly property string popoutTitle: pill?.popoutTitle ?? def?.name ?? ""
    readonly property real popoutWidth: pill?.popoutWidth ?? def?.popoutWidth ?? Sizes.popoutNarrow
    // The popout is its own shape, without a card and a heading (PopoutCard `bare`).
    readonly property bool popoutBare: pill?.popoutBare ?? false
    readonly property bool popoutOpen: !!strip && strip.popout !== null && strip.popout.key === slotId
    // Icon buttons in the popout's heading row (refresh): [{ icon, text, run }].
    readonly property var popoutActions: pill?.popoutActions ?? []

    // A left click runs `activate()` instead of the popout only where the contract allows it: a
    // built-in part that names the exception in its part.json (`exceptions.activate`), the bar's
    // own widgets and drop-ins (the user's folder). `secondary()` is never called.
    readonly property bool runsActivate: typeof pill?.activate === "function" && (!def?.builtin || !!def?.exceptions?.activate)

    // The pill's full form (BarDetail) is out: its display mode, the pointer, the popout.
    // `hovered` follows the pointer after a rest (W.hoverOpenMs) and stays for a moment after it
    // left (W.hoverHoldMs), so a sweep across the bar opens nothing.
    property bool hovered: false
    readonly property bool pointerIn: hover.hovered
    onPointerInChanged: {
        hoverTimer.interval = pointerIn ? W.hoverOpenMs : W.hoverHoldMs;
        hoverTimer.restart();
    }
    Timer {
        id: hoverTimer
        onTriggered: slot.hovered = slot.pointerIn
    }
    readonly property bool expanded: W.expanded(conf.display, hovered, popoutOpen)

    // The space before the pill (Section sets it: the pill gap after another widget, else none)
    // and whether the items shown before and after it are widgets too (one soft background). The lead is part of the slot's width; `body` is the
    // slot without it, the pill's frame: popouts anchor on it, the clicks land on it.
    property real lead: 0
    property bool joinsBefore: false
    property bool joinsAfter: false
    readonly property Item body: frame

    readonly property real pad: BarLook.look.pillPadding
    // What the pill gets: the strip's look (calm while the bar is hidden or just back).
    readonly property var look: strip?.look ?? BarLook.look
    // 0..1 while a DriftReveal pill grows or shrinks, 1 for pills that are always there. Against
    // the rounded width: DriftReveal rounds its own, and a text 33.4 px wide would stay at 0.99.
    readonly property real reveal: pill && pill.natW !== undefined ? (Math.round(pill.natW) > 0 ? Math.min(1, pill.implicitWidth / Math.round(pill.natW)) : 0) : 1
    // Pills that come and go (DriftReveal) say so themselves; the rest are there while they have width.
    readonly property bool present: !!pill && (pill.present === undefined ? pill.implicitWidth > 0 : pill.present)
    // In the bar now: present and not dropped out for want of room.
    readonly property bool shows: present && !dropped
    // Something in the slot is moving: the bar keeps frames coming (KeepAlive) meanwhile.
    readonly property bool moving: (reveal > 0 && reveal < 1) || playing || (pill?.moving ?? false)

    function rightClick() {
        if (strip)
            strip.openSettings(slotId);
    }

    // A touchscreen has no right button and no hover: a long press is the right click, and a tap
    // on a folded pill ("Show: on hover") unfolds it for a while before the next tap opens it.
    function longPress() {
        rightClick();
    }
    function unfold() {
        hovered = true;
        hoverTimer.interval = W.tapHoldMs;
        hoverTimer.restart();
    }

    // One click on the pill, by button: left the popout (or an allowed `activate()`), right the
    // settings page, middle the widget's quick action if it has one. `touch`: the click was a tap.
    function click(button, touch) {
        if (touch && button === Qt.LeftButton && conf.display === "hover" && !expanded && !popoutOpen)
            unfold();
        else if (button === Qt.RightButton)
            rightClick();
        else if (button === Qt.MiddleButton) {
            if (typeof pill?.quickAction === "function")
                pill.quickAction();
        } else if (runsActivate)
            pill.activate();
        else if (popout)
            openPopout();
    }

    function openPopout() {
        strip.togglePopout({
            key: slot.slotId,
            anchor: slot.body,
            title: slot.popoutBare ? "" : slot.popoutTitle,
            bare: slot.popoutBare,
            width: slot.popoutWidth,
            content: slot.popout,
            actions: slot.popoutActions
        });
    }
    // A second popout under the same pill (Quick Settings' output chooser, a tray item's menu).
    function togglePopout(spec) {
        strip.togglePopout(Object.assign({ anchor: slot.body, title: "" }, spec));
    }
    // Changes the open popout in place (another width), its content stays.
    function replacePopout(changes) {
        if (strip.popout)
            strip.popout = Object.assign({}, strip.popout, changes);
    }
    function closePopout() {
        strip.closePopout();
    }
    // Starts an app from the popout: closes it first, the app starts once the popout let go of the
    // keyboard (BarStrip.launch). Every popout starts what it opens this way. `afterClose(fn)`: any
    // other action that must wait for that (a lookup before the start, a screenshot).
    function launch(cmd, name) {
        strip.launch(cmd, name);
    }
    function afterClose(fn) {
        strip.afterClose(fn);
    }

    // A popout hangs under this pill (its own or a second one: a menu). A DriftReveal pill is `held`
    // in the bar meanwhile: one that would hide itself (Network Traffic after the traffic, Next
    // Meeting once the meeting began) does so once the popout is closed.
    readonly property bool holdsPopout: {
        const p = strip?.popout;
        if (!p)
            return false;
        if (p.key === slotId)
            return true;
        for (let i = p.anchor; i; i = i.parent)
            if (i === slot)
                return true;
        return false;
    }
    // Leaving all the same, and the popout with it, for it would hang under nothing: a narrow bar
    // dropped the pill, it has no width left, or it is on its way out and cannot be held.
    readonly property bool leaving: !shows || (!!pill && pill.natW !== undefined && pill.shown === false && (pill.held !== true || pill.natW <= 0))
    onLeavingChanged: if (leaving && holdsPopout)
        strip.closePopout()
    Component.onDestruction: if (holdsPopout)
        strip.closePopout()

    readonly property real leadNow: Math.round(lead * reveal)
    implicitWidth: shows ? Math.round(pill.implicitWidth + 2 * pad * reveal) + leadNow : 0
    implicitHeight: BarLook.pillHeight
    visible: implicitWidth > 0

    // The pill's own frame: where the slot's body is, behind the widget.
    Item {
        id: frame
        x: slot.leadNow
        width: slot.width - slot.leadNow
        height: parent.height

        // A soft background behind the run of widgets, joined to its neighbours in it (Settings → Bar).
        Rectangle {
            visible: Config.conf.groupBackground
            x: slot.joinsBefore ? -slot.leadNow : 0
            width: parent.width - x
            height: parent.height
            color: Qt.alpha(BarLook.look.surfaceText, BarLook.look.states.hover)
            topLeftRadius: slot.joinsBefore ? 0 : BarLook.radius
            bottomLeftRadius: topLeftRadius
            topRightRadius: slot.joinsAfter ? 0 : BarLook.radius
            bottomRightRadius: topRightRadius
        }
    }

    // The hit area of the pill is its column of the strip, from the screen edge to the strip's
    // lower edge (the pill is centred in the strip, the gap above it belongs to it).
    readonly property real edgeAbove: BarLook.gap + Math.round((BarLook.thickness - BarLook.pillHeight) / 2)
    MouseArea {
        x: slot.leadNow
        y: -slot.edgeAbove
        width: slot.width - slot.leadNow
        height: BarLook.gap + BarLook.thickness
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: slot.popout || slot.runsActivate ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: mouse => slot.click(mouse.button, mouse.source !== Qt.MouseEventNotSynthesized)
        onPressAndHold: slot.longPress()
    }

    // On the slot, not the mouse area: hover reaches the parents of the pill's own areas (Quick
    // Settings' icons), not their siblings.
    HoverHandler {
        id: hover
    }

    // Built-in widgets (parts/<id>/Widget.qml) declare `look` and `conf` and draw from them at once,
    // so they get them as they are created; a drop-in reads them with a fallback and gets them,
    // like the rest, once it is loaded (setting a property it doesn't declare would be an error).
    readonly property string url: def?.url ?? ""
    onUrlChanged: load()
    Component.onCompleted: load()
    function load() {
        if (url === "")
            loader.source = "";
        else
            loader.setSource(url, def.builtin ? { look: slot.look, conf: slot.conf } : {});
    }

    Loader {
        id: loader
        x: slot.leadNow + Math.round(slot.pad * slot.reveal)
        anchors.verticalCenter: parent.verticalCenter
        onLoaded: {
            if ("look" in item)
                item.look = Qt.binding(() => slot.look);
            if ("conf" in item)
                item.conf = Qt.binding(() => slot.conf);
            if ("bar" in item)
                item.bar = slot;
            if ("popoutOpen" in item)
                item.popoutOpen = Qt.binding(() => slot.popoutOpen);
            if ("held" in item)
                item.held = Qt.binding(() => slot.holdsPopout);
            if ("expanded" in item)
                item.expanded = Qt.binding(() => slot.expanded);
        }
    }
}
