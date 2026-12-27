import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import "kit"
import "kit/motion"
import "kit/qs"
import "kit/motion/motion.js" as M
import "kit/qs/hypr.js" as Hypr
import "kit/qs/listkeys.js" as ListKeys
import "fit.js" as Fit

// What one monitor's switcher window shows: the windows as cards in rows, and the keys.
// `switcher` is the state, `panelWindow` the window (its measures: the fit, the columns),
// `appearance` its Appear.
FocusScope {
    id: cardRoot

    required property var switcher
    required property var panelWindow
    required property Appear appearance

    anchors.fill: parent
    focus: true

    function focusKeys() {
        keys.forceActiveFocus();
    }

    Item {
        id: keys
        focus: true
        Keys.onPressed: event => {
            // Holding Alt+Tab keeps the panel on the window it picked; a held Tab
            // auto-repeating raced through every window.
            if (event.isAutoRepeat) {
                event.accepted = true;
                return;
            }
            // STANDARDS → Behaviour's key table: kit/qs/listkeys.js. The cards stand
            // in rows (Left/Right step too), Page Up/Down a row; a step goes through
            // step(), which also shows the panel on a quick second Tab.
            const to = ListKeys.target({ key: event.key, modifiers: event.modifiers, selected: switcher.sel, count: Math.max(1, switcher.windows.length), page: panelWindow.cols, row: true });
            if (to && to.kind === "step") {
                switcher.step(switcher.screenName, to.by);
            } else if (to && to.kind !== "section") {
                if (switcher.mapped && switcher.shown && switcher.windows.length > 0)
                    switcher.sel = to.select;
            } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                switcher.commit();
            else if (event.key === Qt.Key_Escape)
                switcher.close("Escape");
            else
                return;
            event.accepted = true;
        }
        // Hyprland's Alt-release bind commits too; whichever comes first wins.
        Keys.onReleased: event => {
            if (event.key === Qt.Key_Alt)
                switcher.commit();
        }
    }

    Item {
        id: panel
        readonly property int pad: panelWindow.pad
        anchors.centerIn: parent
        width: grid.implicitWidth + (pad + panelWindow.inset) * 2
        height: panelWindow.fit.viewH + (pad + panelWindow.inset) * 2
        opacity: appearance.o
        scale: appearance.s
        transform: Translate {
            y: appearance.lift
        }

        layer.enabled: DriftSettings.shadow || appearance.blur > 0.001
        layer.effect: DriftShadow { driver: appearance }

        // The panel; clicks on it don't cancel.
        PanelCard {
            anchors.fill: parent
        }

        // Scrolls only when even the smallest previews do not fit.
        Flickable {
            id: view
            x: panel.pad
            y: panel.pad
            width: grid.implicitWidth + panelWindow.inset * 2
            height: panelWindow.fit.viewH + panelWindow.inset * 2
            contentWidth: width
            contentHeight: grid.implicitHeight + panelWindow.inset * 2
            interactive: panelWindow.fit.scroll
            clip: panelWindow.fit.scroll
            boundsBehavior: Flickable.StopAtBounds

            function follow() {
                if (panelWindow.fit.scroll)
                    viewBar.glideTo(Fit.keepInView(contentY, Math.floor(switcher.sel / panelWindow.cols), panelWindow.previewH, panelWindow.titleH, panelWindow.gap, height - panelWindow.inset * 2, grid.implicitHeight));
                else
                    viewBar.scrollTo(0);
            }
            Connections {
                target: switcher
                function onSelChanged() {
                    view.follow();
                }
                function onOpening() {
                    view.contentY = 0;
                    Qt.callLater(view.follow);
                }
            }

            Grid {
                id: grid
                x: panelWindow.inset
                y: panelWindow.inset
                columns: panelWindow.cols
                spacing: panelWindow.gap

                // Keyed by address: a window that closes while the switcher is
                // open takes its card away with the leave motion (the list is read again
                // on Hyprland's window events), the others stay as they are.
                KeyedModel {
                    id: cells
                    source: switcher.windows
                    key: w => w.address
                }
                Repeater {
                    model: cells

                    Item {
                        id: cell
                        required property string key
                        required property bool leaving
                        readonly property var modelData: cells.values[key] ?? ({})
                        required property int index
                        // Its place in root.windows: a leaving card still has a row here.
                        readonly property int at: switcher.windows.findIndex(w => w.address === key)
                        readonly property bool picked: !leaving && at === switcher.sel
                        // Gone while the panel was away: nothing left to animate out.
                        onLeavingChanged: if (leaving && !cap.present)
                            cells.done(key)
                        readonly property var tl: AppLookup.toplevelFor(modelData.address)
                        // The app's picture, "" without one: the title shows its first letter (AppIcon), the
                        // empty thumbnail the generic icon.
                        readonly property string icon: IconFiles.path(AppLookup.resolveEntry(modelData.class, modelData.title, modelData.pid)?.icon ?? "")

                        width: panelWindow.cardW
                        height: panelWindow.previewH + panelWindow.titleH

                        // Own value with a micro Behavior (selection zoom); never derived from cap.
                        property real zoom: picked ? 1.04 : 1
                        Behavior on zoom {
                            NumberAnimation {
                                duration: M.moveMs(switcher.cfg)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: M.microCurve(switcher.cfg)
                            }
                        }

                        Appear {
                            id: cap
                            shown: switcher.shown && !cell.leaving
                            cfg: switcher.cfg
                            index: cell.index
                            onPresentChanged: if (!present && cell.leaving)
                                cells.done(cell.key)
                        }

                        Item {
                            anchors.fill: parent
                            opacity: cap.o
                            scale: cap.s * cell.zoom
                            transform: Translate {
                                y: cap.lift
                            }

                            Item {
                                id: box
                                width: parent.width
                                height: panelWindow.previewH

                                // The window scaled into the box, aspect kept.
                                ClippingRectangle {
                                    id: frame
                                    readonly property real aspect: cell.modelData.size[0] / Math.max(1, cell.modelData.size[1])
                                    width: Math.min(box.width, box.height * aspect)
                                    height: width / aspect
                                    anchors.centerIn: parent
                                    radius: Sizes.radiusS
                                    color: Colours.card

                                    ScreencopyView {
                                        id: shot
                                        anchors.fill: parent
                                        captureSource: switcher.mapped ? (cell.tl?.wayland ?? null) : null
                                        live: Config.conf.livePreviews
                                    }

                                    ThumbPlaceholder {
                                        visible: !shot.hasContent
                                        source: cell.icon || Quickshell.iconPath("application-x-executable")
                                    }
                                }

                                // Every window's bounds: a dark window (a terminal, a dark editor) on the dark
                                // panel has none of its own, and its tile looked empty.
                                Rectangle {
                                    anchors.fill: frame
                                    radius: frame.radius
                                    color: "transparent"
                                    border.width: 1
                                    border.color: Colours.line
                                }

                                // Picked: the thumbnails' one ring (kit/qs PickRing).
                                PickRing {
                                    target: frame
                                    targetRadius: frame.radius
                                    picked: cell.picked
                                }
                            }

                            Row {
                                visible: Config.conf.titles
                                y: box.height + Sizes.spaceM
                                width: parent.width
                                spacing: Sizes.spaceS

                                AppIcon {
                                    id: titleIcon
                                    size: Sizes.appIconS
                                    source: cell.icon
                                    name: cell.modelData.class
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                Text {
                                    textFormat: Text.PlainText
                                    width: parent.width - titleIcon.width - parent.spacing
                                    elide: Text.ElideRight
                                    text: cell.modelData.title || cell.modelData.class
                                    font.family: switcher.font
                                    font.pixelSize: Sizes.textS
                                    font.weight: cell.picked ? Font.DemiBold : Font.Normal
                                    color: cell.picked ? Colours.text : Colours.textSecondary
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }

                        HoverHandler {
                            enabled: !cell.leaving
                            onPointChanged: if (hovered && switcher.moves.moved(point.scenePosition))
                                switcher.sel = cell.at
                        }
                        TapHandler {
                            enabled: !cell.leaving
                            onTapped: {
                                switcher.sel = cell.at;
                                switcher.commit();
                            }
                        }
                    }
                }
            }
        }

        DriftScrollBar {
            id: viewBar
            flickable: view
            slim: true
            x: panel.width - panel.pad + (panel.pad - width) / 2
            y: view.y
            height: view.height
        }
    }
}
