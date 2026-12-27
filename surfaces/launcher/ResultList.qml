import QtQuick
import Quickshell
import Quickshell.Widgets
import "kit/motion"
import "kit/qs"
import "kit"
import "kit/motion/motion.js" as M

// The result list under the search pill: grouped rows, keyboard selection scrolled into view,
// long lists scroll above the dock. `l` = the launcher.
Rectangle {
    id: resultList
    required property var l
    // Tallest the list may get before it scrolls (LauncherWindow.listMax).
    required property real listMax
    readonly property alias rows: rowRepeater

    Appear {
        id: listAp
        shown: l.items.length > 0
        cfg: Config.motion
    }
    // A new search opens clean: the last one's rows go at once, not with a fade into the new opening.
    Connections {
        target: resultList.l
        function onOpened() {
            if (!listAp.shown)
                listAp.finish();
        }
    }
    // The rows stay while the list leaves (the query cleared): it fades with them, not empty.
    readonly property Held heldRows: Held {
        value: resultList.l.items
        when: listAp.shown
    }
    readonly property var shownItems: heldRows.kept ?? []

    visible: listAp.present
    opacity: listAp.o
    scale: listAp.s
    width: parent.width
    height: flick.height + 2 * Sizes.popoutPad * l.s
    radius: Sizes.radiusXL * l.s
    color: l.panel

    // Long lists stop above the dock and scroll instead of running under it.
    Flickable {
        id: flick
        x: Sizes.popoutPad * l.s
        y: Sizes.popoutPad * l.s
        width: parent.width - 2 * Sizes.popoutPad * l.s
        height: Math.min(list.height, resultList.listMax)
        contentWidth: width
        contentHeight: list.height
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        // Keyboard selection scrolls the selected row (with its header) into view (DriftScrollBar.reveal).
        function reveal(i) {
            const it = rowRepeater.itemAt(i);
            if (it)
                listBar.reveal(it.y, it.height);
        }
        Connections {
            target: resultList.l
            function onSelectedChanged() {
                flick.reveal(l.selected);
            }
            function onItemsChanged() {
                listBar.scrollTo(0);
            }
        }

        Column {
            id: list
            width: flick.width
            spacing: Sizes.spaceXXS

            // model-exempt: the rows follow the query on each keystroke and hold nothing of their own; the selection is an index
            Repeater {
                id: rowRepeater
                model: resultList.shownItems

                Column {
                    id: li
                    required property var modelData
                    required property int index
                    readonly property Item iconItem: iconBox
                    readonly property Item textItem: rowBg.textItem
                    readonly property Item descriptionItem: rowBg.descriptionItem
                    readonly property Item rowItem: rowBg
                    readonly property bool isSel: index === l.selected

                    property real zf: isSel ? Config.rowZoom : 1
                    Behavior on zf {
                        NumberAnimation {
                            duration: M.moveMs(Config.motion)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: M.microCurve(Config.motion)
                        }
                    }

                    width: list.width
                    spacing: Sizes.spaceXS

                    // A group's name (Apps, Files, Settings …): a heading inside the list.
                    PopoutText {
                        role: "title"
                        zoom: l.s
                        visible: li.modelData.header !== ""
                        topPadding: (li.index === 0 ? Sizes.spaceS : Sizes.spaceL) * l.s
                        leftPadding: Sizes.spaceL * l.s
                        text: li.modelData.header
                    }

                    ListRow {
                        id: rowBg
                        opacity: l.launchingId === "row:" + li.index ? 0 : 1
                        width: list.width
                        zoom: l.s
                        selected: li.isSel
                        text: li.modelData.title
                        description: li.modelData.sub
                        textSize: Sizes.textL
                        textScale: 1 + (li.zf - 1) * 0.25
                        fontFamily: l.font
                        leadingSize: Sizes.appIconL
                        // Qt also reports a "move" when the list reflows under a still cursor while
                        // typing; only a real pointer move selects.
                        onPointerMoved: p => {
                            if (l.shown && listAp.shown && l.pointerMoved(p))
                                l.selected = li.index;
                        }
                        onClicked: mouse => {
                            if (!l.shown || !listAp.shown)
                                return;
                            l.selected = li.index;
                            l.activate((mouse.modifiers & Qt.ControlModifier) !== 0);
                        }

                        // Loaded at full zoom size and scaled down, so the zoomed icon stays sharp.
                        // Never asynchronous: the reader thread runs KIconLoader (via qt6ct-kde),
                        // which isn't thread-safe; it crashed or left every icon on the fallback
                        // gear.
                        leading: Item {
                            id: iconBox
                            objectName: "resultIcon"
                            anchors.fill: parent

                            // An emoji, a symbol or the calculator's "=" takes the icon's place (`glyph`).
                            AppIcon {
                                anchors.centerIn: parent
                                size: Sizes.appIconL * l.s * Config.zoom
                                scale: li.zf / Config.zoom
                                glyph: li.modelData.glyph ?? ""
                                name: li.modelData.name ?? ""
                                source: li.modelData.glyph ? "" : IconFiles.path(li.modelData.icon)
                                fontFamily: l.font
                            }
                        }

                        // An app with actions of its own: Right, or a click here, lists them.
                        trailing: MaterialIcon {
                            id: more
                            visible: !!li.modelData.more
                            name: "chevron_right"
                            size: Sizes.iconL * l.s
                            color: li.isSel ? Colours.text : Colours.textSecondary
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -Sizes.spaceS * l.s
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (!l.shown || !listAp.shown)
                                        return;
                                    l.selected = li.index;
                                    l.openSub();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // The shared scrollbar, slim, in the right padding, only when the list overflows.
    DriftScrollBar {
        id: listBar
        flickable: flick
        slim: true
        x: parent.width - width - Math.max(1, (Sizes.spaceS * l.s - width) / 2)
        y: flick.y
        height: flick.height
    }
}
