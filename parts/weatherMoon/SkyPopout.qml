import QtQuick
import "../../kit/bar"
import "../../kit/qs"
import "tonight.js" as T
import "../../kit/bar/units.js" as Units

// drift · Weather & Moon's sky popout (content only): the moon tonight and what else can be seen.
// Host-free: the data as `weather` (WeatherMoon.qml), the host's look as `look`.
Column {
    id: root

    property var look: ({})
    property WeatherMoon weather: null

    spacing: Sizes.popoutSection

    Row {
        width: parent.width
        spacing: Sizes.spaceL

        MoonDisc {
            id: moon
            width: 64 // size-exempt: the moon now, the popout's picture
            height: width
            maria: true
            angle: root.weather.sky ? root.weather.sky.moon.angle : root.weather.quick.angle
            litColor: Colours.text
            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            width: parent.width - moon.width - parent.spacing
            anchors.verticalCenter: parent.verticalCenter
            spacing: Sizes.spaceXS

            // The moon's phase, as big as the temperature above it.
            PopoutText {
                role: "title"
                text: root.weather.quick.name
                font.pixelSize: Sizes.textL
            }

            PopoutText {
                role: "quiet"
                text: Units.percent(root.weather.quick.percent) + " lit"
            }

            PopoutText {
                role: "quiet"
                visible: root.weather.sky !== null
                text: root.weather.sky ? "Rise " + T.fmtTime(root.weather.sky.moon.rise, root.look) + "  ·  Set " + T.fmtTime(root.weather.sky.moon.set, root.look) : ""
            }
        }
    }

    Column {
        width: parent.width
        spacing: Sizes.spaceS
        visible: root.weather.sky !== null && root.weather.skyTonight.rows.length > 0

        PopoutText {
            role: "title"
            text: "In the sky tonight"
        }

        // Keyed: a body that rises or sets fades in or out.
        KeyedColumn {
            width: parent.width
            gap: Sizes.spaceS
            source: root.weather.skyTonight.rows
            key: r => r.label

            // A two-line PopoutRow without a second line: the body's drawing, its name, when.
            delegate: Component {
                PopoutRow {
                    id: skyRow
                    required property var modelData
                    clickable: false
                    leadingSize: Sizes.iconM
                    text: modelData.label
                    name: modelData.label + ", " + modelData.value

                    leading: Component {
                        SkyIcon {
                            kind: skyRow.modelData.kind
                            litColor: Colours.text
                        }
                    }
                    trailing: Component {
                        PopoutText {
                            role: "quiet"
                            text: skyRow.modelData.value
                        }
                    }
                }
            }
        }
    }
}
