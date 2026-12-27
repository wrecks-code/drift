import QtQuick
import "../../kit"
import "../../kit/qs"
import "displays.js" as Displays

// drift · Displays' arrangement: the monitors that are on, to scale, by model name. Drag one
// (it snaps to an edge of another, in line within a few pixels) or pick it and use the arrow keys;
// "Try" sends the whole arrangement through drift-displays' 10 s way back, "Keep" saves it into
// the display profile in use. No gap and no overlap: the button waits until there is neither.
// The picked monitor: a thick outline and a bold name, not colour alone.
Column {
    id: root

    required property var page
    objectName: "arrange"
    width: parent?.width ?? 0
    spacing: Ui.spaceS

    // The arrangement being made, null while it is the monitors' own.
    property var draft: null
    readonly property var live: Displays.rects(page.monitors)
    readonly property var shown: draft ?? live
    readonly property string problem: draft ? Displays.problem(draft) : ""
    readonly property bool changed: draft !== null && Displays.changed(draft, page.monitors)
    readonly property real pull: 12

    function pickedId() {
        return page.selected?.id_description ?? "";
    }
    function drop(id, bx, by) {
        const f = map.fitted;
        draft = Displays.snap(shown, id, (bx - f.ox) / f.scale + f.x0, (by - f.oy) / f.scale + f.y0, pull / f.scale);
    }
    function tryIt() {
        page.tryLayout(Displays.layoutValue(draft));
        draft = null;
    }

    Item {
        id: map
        objectName: "arrangeMap"
        width: parent.width
        height: root.page.monitors.length ? 150 : 0
        readonly property var fitted: Displays.fit(root.shown, width - 2 * Ui.spaceL, height - 2 * Ui.spaceS)
        activeFocusOnTab: root.shown.length > 1
        Accessible.role: Accessible.List
        Accessible.name: "Arrangement of the monitors: pick one, then the arrow keys move it"
        Keys.onPressed: event => {
            const dir = { [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down" }[event.key];
            if (!dir || root.pickedId() === "")
                return;
            root.draft = Displays.step(root.shown, root.pickedId(), dir);
            event.accepted = true;
        }

        FocusRing {
            target: map
            radius: Ui.radiusS
        }

        // model-exempt: rebuilt on purpose after each drop, which puts back the boxes' bindings a drag broke
        Repeater {
            model: root.shown
            delegate: Rectangle {
                id: box
                required property var modelData
                readonly property var f: map.fitted
                readonly property bool selected: modelData.id === root.pickedId()
                readonly property var mirrors: root.page.monitors.filter(o => !o.disabled && o.mirror_description === modelData.id).map(o => o.model || o.name)
                objectName: "arrange-" + modelData.id
                x: Ui.spaceL + f.ox + (modelData.x - f.x0) * f.scale + 2
                y: Ui.spaceS + f.oy + (modelData.y - f.y0) * f.scale + 2
                width: Math.max(8, modelData.w * f.scale - 4)
                height: Math.max(8, modelData.h * f.scale - 4)
                z: drag.active ? 10 : 0
                radius: Ui.radiusS
                color: Ui.surfaceContainerHighest
                border.width: selected ? Sizes.ringWidth : 1
                border.color: selected ? Ui.primary : Ui.outline
                opacity: drag.active ? Ui.quietLevel : 1
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData.label
                Accessible.checked: selected
                // A small tile keeps its name inside: one line, smaller to fit, else cut with "…".
                clip: true
                Column {
                    objectName: "mapTileText"
                    anchors.centerIn: parent
                    width: parent.width - 8
                    DriftLabel {
                        objectName: "mapTileName"
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.NoWrap
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: Ui.textS
                        elide: Text.ElideRight
                        text: box.modelData.label
                        font.weight: box.selected ? Font.Bold : Font.Normal
                    }
                    DriftLabel {
                        width: parent.width
                        visible: box.mirrors.length > 0
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        wrapMode: Text.NoWrap
                        text: "+ " + box.mirrors.join(", ")
                        color: Ui.surfaceVariantText
                        font.pixelSize: Ui.textS
                    }
                }
                StateLayer {
                    hovered: hover.hovered
                    pressed: drag.active
                }
                HoverHandler {
                    id: hover
                    cursorShape: root.shown.length > 1 ? Qt.OpenHandCursor : Qt.PointingHandCursor
                }
                TapHandler {
                    onTapped: {
                        root.page.pick(box.modelData.id);
                        map.forceActiveFocus();
                    }
                }
                DragHandler {
                    id: drag
                    enabled: root.shown.length > 1 && root.page.ready
                    onActiveChanged: {
                        if (active) {
                            root.page.pick(box.modelData.id);
                        } else {
                            root.drop(box.modelData.id, box.x - Ui.spaceL - 2, box.y - Ui.spaceS - 2);
                        }
                    }
                }
            }
        }
    }

    DriftRow {
        objectName: "arrangeTry"
        visible: root.draft !== null
        width: parent.width
        iconName: root.problem ? "warning" : "drag_pan"
        text: root.problem ? "Not like this" : root.changed ? "A new arrangement" : "As it is"
        description: root.problem || (root.changed ? "Try it: it goes back after 10 seconds unless you keep it." : "")

        PillButton {
            anchors.verticalCenter: parent.verticalCenter
            text: "Reset"
            onClicked: root.draft = null
        }
        PillButton {
            anchors.verticalCenter: parent.verticalCenter
            text: "Try"
            on: true
            enabled: root.page.ready && root.changed && root.problem === ""
            onClicked: root.tryIt()
        }
    }
}
