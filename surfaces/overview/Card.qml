import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import "kit/motion"
import "kit/qs"
import "kit/qs/hypr.js" as Hypr
import "kit/qs/listkeys.js" as ListKeys
import "kit/qs/monitors.js" as Mon
import "wallpaper.js" as W
import "kit/motion/motion.js" as M

// What one monitor's overview window shows: the workspaces as cards in columns, their
// windows, and the keys. `overview` is the state, `panelWindow` the window (its measures: the
// columns, the card size), `appearance` its Appear.
FocusScope {
    id: cardRoot

    required property var overview
    required property var panelWindow
    required property Appear appearance

    anchors.fill: parent
    focus: true

    Item {
        id: keys
        focus: panelWindow.main
        Component.onCompleted: if (panelWindow.main)
            forceActiveFocus()
        Connections {
            target: overview
            function onMappedChanged() {
                if (overview.mapped && panelWindow.main)
                    keys.forceActiveFocus();
            }
        }
        Keys.onPressed: event => {
            const n = panelWindow.list.length;
            const k = event.key;
            // STANDARDS → Behaviour's key table: kit/qs/listkeys.js. Cards run top to
            // bottom, `rows` to a column: Left/Right and Page Up/Down a column.
            const to = ListKeys.target({ key: k, modifiers: event.modifiers, selected: overview.sel, count: n, page: panelWindow.rows, column: panelWindow.rows });
            const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
            // Shift+arrow: the picked window to the card before or after, a column with
            // Left and Right; the pick goes with it.
            const shiftBy = !shift ? 0 : k === Qt.Key_Up ? -1 : k === Qt.Key_Down ? 1 : k === Qt.Key_Left ? -panelWindow.rows : k === Qt.Key_Right ? panelWindow.rows : 0;
            if (shiftBy !== 0) {
                const dest = overview.sel + shiftBy;
                if (n > 0 && dest >= 0 && dest < n) {
                    overview.moveWindow(overview.pickedWindow(panelWindow.list[overview.sel].id), panelWindow.list[dest].id);
                    overview.sel = dest;
                }
            } else if (k === Qt.Key_Delete) {
                if (n > 0)
                    overview.closeWindow(overview.pickedWindow(panelWindow.list[overview.sel].id));
            } else if (k === Qt.Key_Escape) {
                overview.close("Escape");
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
                if (n > 0)
                    overview.goWorkspace(panelWindow.list[overview.sel].id);
            } else if (to && to.kind !== "section") {
                overview.sel = to.select;
            } else if (k >= Qt.Key_1 && k <= Qt.Key_9) {
                const i = k - Qt.Key_1;
                if (i < n)
                    overview.goWorkspace(panelWindow.list[i].id);
            } else {
                return;
            }
            event.accepted = true;
        }
    }

    // A window dragged out of its card: the card under the pointer takes it on release.
    property var dragged: null
    property int dropOn: -1
    function cardAt(item, x, y) {
        const p = item.mapToItem(grid, x, y);
        const c = grid.childAt(p.x, p.y);
        return c && !c.leaving ? c.modelData?.id ?? -1 : -1;
    }

    // What follows the pointer while a window is dragged: its icon on a card's colour, no
    // animation of its own, so "Reduce motion" changes nothing here.
    Rectangle {
        id: ghost
        function place(p) {
            x = Math.round(p.x - width / 2);
            y = Math.round(p.y - height / 2);
        }
        z: 1
        visible: cardRoot.dragged !== null
        width: Sizes.appIconXL + Sizes.spaceL
        height: width
        radius: Sizes.radiusM
        color: Colours.card
        ThumbPlaceholder {
            share: "alone"
            source: IconFiles.source(AppLookup.resolveEntry(cardRoot.dragged?.class ?? "", cardRoot.dragged?.title ?? "", cardRoot.dragged?.pid ?? 0)?.icon ?? "", "application-x-executable")
        }
    }

    Grid {
        id: grid
        anchors.centerIn: parent
        flow: Grid.TopToBottom
        rows: panelWindow.rows
        columnSpacing: panelWindow.gap + panelWindow.labelW
        rowSpacing: panelWindow.gap
        // The cards that stay make room for one that comes or goes.
        move: Transition {
            NumberAnimation {
                properties: "x,y"
                duration: M.moveMs(overview.cfg)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.microCurve(overview.cfg)
            }
        }

        // One card per workspace id, one preview per window address (kit/qs KeyedModel):
        // a window that opens or closes changes its own card, the others stay as they are. A card
        // or preview that comes or goes while the overview is open plays in or out on its own
        // Appear, as the switcher's cards do.
        KeyedModel {
            id: cards
            source: panelWindow.list
            key: w => w.id
        }

        Repeater {
            model: cards

            Item {
                id: cell
                required property string key
                required property int index
                required property bool leaving
                // A new row is in the model a moment before its value: then the source's own entry.
                readonly property var modelData: cards.values[key] ?? panelWindow.list.find(w => String(w.id) === key)
                // Its place in win.list (what `sel` counts); a leaving card keeps the last one it had.
                readonly property int at: panelWindow.list.findIndex(w => String(w.id) === key)
                property int place: at
                onAtChanged: if (at >= 0)
                    place = at
                // The cards there when the overview comes play in with it; a later one on its own.
                property bool arrived: !overview.shown
                Timer {
                    running: true
                    interval: 1
                    onTriggered: cell.arrived = true
                }
                onLeavingChanged: if (leaving && !cap.present)
                    cards.done(key)
                readonly property KeyedModel windows: KeyedModel {
                    source: overview.windowsOn(cell.modelData.id)
                    key: c => c.address
                }
                readonly property bool isActive: !leaving && modelData.id === panelWindow.active
                // On the main monitor the pointer moves `sel`; on the others (no keyboard there) the card
                // under the pointer is the one picked.
                readonly property bool picked: !leaving && (cardRoot.dragged ? cardRoot.dropOn === modelData.id : panelWindow.main ? at === overview.sel : cardHover.hovered && overview.pointerLive)
                // Own value with a micro Behavior (hover/selection zoom); never derived from ap.
                property real zoom: picked ? Config.zoom : 1
                Behavior on zoom {
                    NumberAnimation {
                        duration: M.moveMs(overview.cfg)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: M.microCurve(overview.cfg)
                    }
                }

                width: panelWindow.cardW
                height: panelWindow.cardH

                Appear {
                    id: cap
                    shown: overview.shown && cell.arrived && !cell.leaving
                    cfg: overview.cfg
                    index: cell.index
                    onPresentChanged: if (!present && cell.leaving)
                        cards.done(cell.key)
                }

                Item {
                    id: card
                    width: panelWindow.cardW
                    height: panelWindow.cardH
                    opacity: cap.o
                    scale: cap.s * cell.zoom
                    transform: Translate {
                        y: cap.lift
                    }

                    layer.enabled: DriftSettings.shadow || cap.blur > 0.001
                    layer.effect: DriftShadow { driver: cap }

                    // The card's corner (its ring and thumbnails follow it).
                    readonly property real corner: Sizes.radiusL

                    ClippingRectangle {
                        anchors.fill: parent
                        radius: card.corner
                        color: DriftSettings.panel

                        Image {
                            visible: Config.conf.wallpaper
                            anchors.fill: parent
                            source: panelWindow.wallpaper !== "" ? "file://" + panelWindow.wallpaper : ""
                            fillMode: Image.PreserveAspectCrop
                            sourceSize.width: Math.ceil(panelWindow.cardW * 1.5)
                            asynchronous: true
                            cache: true
                            opacity: 0.85 // colour-exempt: the wallpaper a touch dimmed under the window cards
                        }

                        Repeater {
                            model: cell.windows

                            Item {
                                id: thumb
                                required property string key
                                required property bool leaving
                                readonly property var modelData: cell.windows.values[key] ?? cell.windows.source.find(c => c.address === key)
                                readonly property var tl: AppLookup.toplevelFor(modelData.address)
                                x: (modelData.at[0] - panelWindow.monX) * panelWindow.k
                                y: (modelData.at[1] - panelWindow.monY) * panelWindow.k
                                width: modelData.size[0] * panelWindow.k
                                height: modelData.size[1] * panelWindow.k
                                // The windows that stay retile into the room one left or makes (not
                                // while the window maps and takes its size).
                                Behavior on x {
                                    enabled: overview.shown
                                    NumberAnimation {
                                        duration: M.moveMs(overview.cfg)
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: M.microCurve(overview.cfg)
                                    }
                                }
                                Behavior on y {
                                    enabled: overview.shown
                                    NumberAnimation {
                                        duration: M.moveMs(overview.cfg)
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: M.microCurve(overview.cfg)
                                    }
                                }
                                Behavior on width {
                                    enabled: overview.shown
                                    NumberAnimation {
                                        duration: M.moveMs(overview.cfg)
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: M.microCurve(overview.cfg)
                                    }
                                }
                                Behavior on height {
                                    enabled: overview.shown
                                    NumberAnimation {
                                        duration: M.moveMs(overview.cfg)
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: M.microCurve(overview.cfg)
                                    }
                                }
                                enabled: !leaving

                                // The windows there when the card comes stand in it; one that
                                // opens later plays in, one that closes plays out.
                                property bool arrived: !cap.present
                                Timer {
                                    running: true
                                    interval: 1
                                    onTriggered: thumb.arrived = true
                                }
                                onLeavingChanged: if (leaving && !tap.present)
                                    cell.windows.done(key)
                                Appear {
                                    id: tap
                                    shown: thumb.arrived && !thumb.leaving
                                    cfg: overview.cfg
                                    onPresentChanged: if (!present && thumb.leaving)
                                        cell.windows.done(thumb.key)
                                }
                                scale: tap.s

                                ClippingRectangle {
                                    anchors.fill: parent
                                    radius: Sizes.radiusS
                                    color: Colours.card

                                    ScreencopyView {
                                        id: shot
                                        anchors.fill: parent
                                        captureSource: overview.mapped ? (thumb.tl?.wayland ?? null) : null
                                        // Off: one picture when the overview opens (less GPU work).
                                        live: Config.conf.livePreviews
                                    }

                                    ThumbPlaceholder {
                                        visible: !shot.hasContent || Config.conf.appIcons
                                        share: shot.hasContent ? "over" : "alone"
                                        source: IconFiles.source(AppLookup.resolveEntry(thumb.modelData.class, thumb.modelData.title, thumb.modelData.pid)?.icon ?? "", "application-x-executable")
                                    }
                                }

                                // Hover on a window: the kit's state layer (a ring is the
                                // selection); a click focuses that window, a middle
                                // click or its close button closes it, a drag moves it to
                                // another card. The window the keys act on is selected.
                                readonly property bool keyed: !leaving && panelWindow.main && cell.picked && !cardRoot.dragged && overview.pickedWindow(cell.modelData.id)?.address === modelData.address
                                opacity: tap.o * (cardRoot.dragged?.address === modelData.address ? Colours.quietLevel : 1)
                                StateLayer {
                                    hovered: winHover.hovered && overview.pointerLive
                                    selected: thumb.keyed
                                    radius: Sizes.radiusS
                                }
                                HoverHandler {
                                    id: winHover
                                    onHoveredChanged: if (panelWindow.main)
                                        overview.hoverWin = hovered ? thumb.modelData.address : (overview.hoverWin === thumb.modelData.address ? "" : overview.hoverWin)
                                }
                                TapHandler {
                                    onTapped: overview.goWindow(thumb.modelData)
                                }
                                TapHandler {
                                    acceptedButtons: Qt.MiddleButton
                                    onTapped: overview.closeWindow(thumb.modelData)
                                }
                                DragHandler {
                                    id: drag
                                    target: null
                                    onActiveChanged: {
                                        if (active) {
                                            cardRoot.dragged = thumb.modelData;
                                        } else {
                                            const p = centroid.position;
                                            const to = cardRoot.cardAt(thumb, p.x, p.y);
                                            if (to >= 0)
                                                overview.moveWindow(thumb.modelData, to);
                                            cardRoot.dragged = null;
                                            cardRoot.dropOn = -1;
                                        }
                                    }
                                    onCentroidChanged: if (active) {
                                        const p = centroid.position;
                                        cardRoot.dropOn = cardRoot.cardAt(thumb, p.x, p.y);
                                        ghost.place(thumb.mapToItem(panelWindow.contentItem, p.x, p.y));
                                    }
                                }
                                IconButton {
                                    anchors.top: parent.top
                                    anchors.right: parent.right
                                    anchors.margins: Sizes.spaceXS
                                    size: "s"
                                    iconName: "close"
                                    text: "Close window"
                                    showTip: false
                                    visible: winHover.hovered && overview.pointerLive && !cardRoot.dragged && thumb.width > width * 2
                                    activeFocusOnTab: false
                                    onClicked: overview.closeWindow(thumb.modelData)
                                }
                            }
                        }
                    }

                    // Picked (keyboard or pointer): the thumbnails' one ring, plus zoom; the
                    // workspace you are on: the same ring at the quiet level (kit/qs PickRing).
                    PickRing {
                        target: parent
                        targetRadius: card.corner
                        picked: cell.picked
                        current: cell.isActive
                    }

                    HoverHandler {
                        id: cardHover
                        onPointChanged: if (hovered && panelWindow.main && overview.pickMoves.moved(point.scenePosition) && overview.pointerLive)
                            overview.sel = cell.at
                    }
                    TapHandler {
                        onTapped: overview.goWorkspace(cell.modelData.id)
                    }
                }

                // Number left of the card, outside it, so the cards themselves stay centred.
                Text {
                    textFormat: Text.PlainText
                    visible: Config.conf.numbers
                    x: -panelWindow.labelW
                    width: panelWindow.labelW - Sizes.spaceXL
                    anchors.verticalCenter: parent.verticalCenter
                    horizontalAlignment: Text.AlignRight
                    opacity: cap.o
                    text: String(cell.place + 1)
                    font.family: overview.font
                    font.pixelSize: Sizes.textL
                    font.weight: cell.isActive ? Font.Bold : Font.Medium
                    color: cell.isActive || cell.picked ? Colours.text : Colours.textSecondary
                }
            }
        }
    }
}
