import QtQuick
import QtQuick.Window
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import "kit/motion"
import "kit/qs"
import "kit/motion/motion.js" as M
import "kit/qs/listkeys.js" as ListKeys

// What the launcher's window shows on the monitor it is open on: the search pill, the
// most-used row, the result list, Landing's side windows. `l` is the launcher's state, `win` its
// window, `ap` the window's Appear.
Item {
    id: content

    required property var l
    required property var win
    required property Appear ap
    anchors.fill: parent

    // Landing: pill and most-used row stay faded back until you type, pick or
    // point at them (Config.landingOpacity).
    readonly property bool engaged: l.mode !== "landing" || l.query !== "" || l.favSel >= 0 || l.selected >= 0 || boxHover.hovered || favHover.hovered
    property real restK: engaged ? 1 : Config.landingOpacity
    Behavior on restK {
        NumberAnimation {
            duration: M.microMs(Config.motion)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: M.microCurve(Config.motion)
        }
    }

    Component.onCompleted: if (l.mapped)
        input.forceActiveFocus()

    HoverHandler {
        onHoveredChanged: if (hovered && l.mode === "landing")
            l.landingKeys = true
    }

    Connections {
        target: win.l
        function onOpened() {
            input.text = "";
            if (win.main)
                input.forceActiveFocus();
        }
    }

    // Follows the panel's fade/lift/scale directly; only the own on/off toggle is animated.
    // (A Behavior on box.opacity * toggle restarted every frame and lagged behind on close.)
    Item {
        visible: win.main && l.mapped && Config.conf.favoritesStyle === "above"
        x: box.x + (box.width - width) / 2
        y: box.baseY - height - Sizes.spaceL * l.s
        width: favRow.width
        height: favRow.height
        opacity: l.launchingId === "" ? content.restK : 1
        HoverHandler {
            id: favHover
        }

    FavTile {
        l: win.l
        content: favRow
        visible: Config.conf.favoritesTiles
        x: -pad
        y: -pad
    }
    Row {
        id: favRow
        spacing: Sizes.spaceXS * l.s
        layer.enabled: Config.shadow || ap.blur > 0.001
        layer.effect: DriftShadow { driver: ap; blur: l.launchingId !== "" ? 0 : ap.blur }
        // model-exempt: worked out when the launcher opens; after a .desktop rescan its rows must be built from the new entries (Search.qml favorites)
        Repeater {
            model: l.favorites
            // Each icon moves on its own, so Cascade can stagger them; leaving is one timeline.
            FavIcon {
                l: win.l
                size: Config.favoriteSize * l.s
                animated: true
                shown: l.shown && l.favShown
            }
        }
    }
    }

    SideColumns {
        l: win.l
    }


    PullGhost {
        l: win.l
        area: content
    }


    LaunchGhost {
        id: ghost
        l: win.l
        rows: resultList.rows
    }


    Item {
        id: box
        visible: win.main
        width: Config.panelWidth
        height: col.height
        x: (parent.width - width) / 2
        readonly property real baseY: parent.height * Config.topOffset
        y: baseY + ap.lift
        scale: ap.s
        opacity: ap.o * content.restK

        HoverHandler {
            id: boxHover
        }

        layer.enabled: Config.shadow || ap.blur > 0.001
        layer.effect: DriftShadow { driver: ap }

        // Swallow clicks on the panels so they don't close the launcher.
        MouseArea {
            anchors.fill: parent
        }

        Column {
            id: col
            width: parent.width
            spacing: Sizes.spaceL * l.s

            // The search: the shared field, large, as a panel of its own.
            DriftInput {
                id: input
                width: parent.width
                kind: "search"
                onPanel: true
                tall: 84 * l.s
                textSize: Sizes.textXXL * l.s
                iconSize: Sizes.iconXL * l.s
                textWeight: Font.DemiBold
                placeholderText: l.favSel >= 0 && l.favShown ? l.favorites[l.favSel]?.name ?? "Search" : "Search"
                placeholderStrong: l.favSel >= 0 && l.favShown
                accessibleName: "Search apps"
                trailing: insideAp.present ? insideRow.width + Sizes.spaceXL * l.s : 0
                onTextChanged: if (win.main)
                    l.query = text
                onKeyPressed: e => {
                    switch (e.key) {
                    // Right at the end of the query opens the selected app's own actions,
                    // Left goes back.
                    case Qt.Key_Left:
                        e.accepted = l.closeSub() || l.favMove(-1);
                        return;
                    case Qt.Key_Right:
                        e.accepted = l.favMove(1) || (input.input.cursorPosition === input.text.length && l.openSub());
                        return;
                    case Qt.Key_Escape:
                        if (!l.closeSub())
                            l.close("Escape");
                        break;
                    case Qt.Key_Return:
                    case Qt.Key_Enter:
                        l.activate((e.modifiers & Qt.ControlModifier) !== 0);
                        break;
                    default:
                        {
                            // STANDARDS → Behaviour's key table: kit/qs/listkeys.js.
                            // Ctrl+Tab the next section; a step goes through move() (it
                            // also starts browsing from an empty query).
                            const to = ListKeys.target({ key: e.key, modifiers: e.modifiers, selected: l.selected, count: Math.max(1, l.items.length) });
                            if (!to)
                                return;
                            if (to.kind === "section")
                                l.nextSection(to.by);
                            else if (to.kind === "step")
                                l.move(to.by);
                            else
                                l.jump(to.select);
                        }
                    }
                    e.accepted = true;
                }

                Appear {
                    id: insideAp
                    shown: l.favShown && Config.conf.favoritesStyle === "inside"
                    cfg: Config.motion
                    unit: l.s * 0.3
                }
                FavTile {
                    l: win.l
                    content: insideRow
                    onField: true
                    visible: insideAp.present && Config.conf.favoritesTiles
                    opacity: insideAp.o
                    scale: insideAp.s
                    anchors.centerIn: insideRow
                }
                Row {
                    id: insideRow
                    visible: insideAp.present
                    opacity: insideAp.o
                    scale: insideAp.s
                    anchors.right: parent.right
                    anchors.rightMargin: Sizes.spaceXL * l.s
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.verticalCenterOffset: Sizes.spaceXXS * l.s
                    spacing: Sizes.spaceXXS * l.s
                    // model-exempt: worked out when the launcher opens; after a .desktop rescan its rows must be built from the new entries (Search.qml favorites)
                    Repeater {
                        model: l.favorites
                        FavIcon {
                            l: win.l
                            size: Sizes.iconXL * l.s
                        }
                    }
                }

            }

            Appear {
                id: belowAp
                shown: l.favShown && Config.conf.favoritesStyle === "below"
                cfg: Config.motion
                unit: l.s * 0.5
            }
            // Its room slides open and shut with it, so the results below follow instead of
            // jumping once its fade has ended.
            Fold {
                width: parent.width
                open: belowAp.shown
                cfg: Config.motion

                FavTile {
                    l: win.l
                    content: belowRow
                    visible: belowAp.present
                    opacity: belowAp.o
                    scale: belowAp.s
                    x: (parent.width - width) / 2
                    color: Config.conf.favoritesTiles ? Colours.panel : "transparent"
                    Row {
                        id: belowRow
                        anchors.centerIn: parent
                        spacing: Sizes.spaceXS * l.s
                        // model-exempt: worked out when the launcher opens; after a .desktop rescan its rows must be built from the new entries (Search.qml favorites)
                        Repeater {
                            model: l.favorites
                            FavIcon {
                                l: win.l
                                size: Config.favoriteSize * l.s
                            }
                        }
                    }
                }
            }

            ResultList {
                id: resultList
                l: win.l
                listMax: win.listMax
            }
        }
    }
}
