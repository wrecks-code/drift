import QtQuick
import "../../kit"
import "../../kit/qs"
import "../../kit/motion"

// A panel as Drift draws them (the shared colour, opacity, corners and shadow), with stand-in
// results: what the Motion and Panels stages show. `driver` (an Appear) moves the whole panel;
// `cascade` brings its rows in one after another on top of that.
Item {
    id: panel

    property var driver: null
    property bool cascade: false
    readonly property var rows: [["folder", "Documents"], ["music_note", "Music"], ["image", "Pictures"]]
    readonly property bool resting: Array.from(lines.children).every(r => !(r.ap?.running ?? false))

    implicitWidth: Sizes.popoutNarrow
    implicitHeight: lines.implicitHeight + 2 * lines.y

    function finish() {
        for (const r of lines.children)
            r.ap?.finish();
    }

    layer.enabled: DriftSettings.shadow || (driver?.blur ?? 0) > 0.001
    layer.effect: DriftShadow {
        driver: panel.driver
    }

    Rectangle {
        anchors.fill: parent
        radius: Sizes.radiusXL
        color: DriftSettings.panel
    }

    Column {
        id: lines
        x: Sizes.popoutPad
        y: Sizes.popoutPad
        width: parent.width - 2 * x
        spacing: Sizes.spaceXS

        Rectangle {
            width: parent.width
            height: Sizes.controlM
            radius: Sizes.pill(height)
            color: Colours.card

            DriftIcon {
                id: glass
                x: Sizes.spaceM
                anchors.verticalCenter: parent.verticalCenter
                name: "search"
                size: Sizes.iconM
                color: Colours.textSecondary
            }
            DriftLabel {
                anchors.left: glass.right
                anchors.leftMargin: Sizes.spaceS
                anchors.verticalCenter: parent.verticalCenter
                text: "Search"
                font.pixelSize: Sizes.textS
                color: Colours.textSecondary
            }
        }

        // model-exempt: three fixed stand-in rows, the list never changes
        Repeater {
            model: panel.rows

            Item {
                id: row
                required property int index
                required property var modelData
                readonly property alias ap: rowAp
                width: lines.width
                height: Sizes.controlM

                Appear {
                    id: rowAp
                    shown: panel.driver?.shown ?? true
                    cfg: panel.driver?.cfg ?? ({})
                    index: row.index + 1
                }

                Row {
                    x: Sizes.spaceM
                    y: (parent.height - height) / 2 + (panel.cascade ? rowAp.lift : 0)
                    spacing: Sizes.spaceM
                    opacity: panel.cascade ? rowAp.o : 1
                    scale: panel.cascade ? rowAp.s : 1

                    DriftIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: row.modelData[0]
                        size: Sizes.iconL
                        color: Colours.text
                    }
                    DriftLabel {
                        anchors.verticalCenter: parent.verticalCenter
                        text: row.modelData[1]
                        font.pixelSize: Sizes.textM
                        color: Colours.text
                    }
                }
            }
        }
    }
}
