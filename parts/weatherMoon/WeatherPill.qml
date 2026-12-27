import QtQuick
import "../../kit/bar/draw.js" as Draw
import "../../kit/motion"
import "../../kit/bar"
import "../../kit/bar/units.js" as Units

// drift · Weather & Moon, drawn: weather icon (or the moon on clear nights), temperature, and the
// ISS before a visible pass. Host-free: settings as `conf`, the data as `weather` (WeatherMoon.qml),
// the host's look as `look`. The short form is the icons; the numbers fold away (`display`). Without
// current weather (none yet, a failed fetch, a copy older than an hour) the icon is quiet and the
// temperature is left out; the popout says why.
Row {
    id: root

    property var conf: ({})
    property var look: ({})
    property WeatherMoon weather: null
    property bool expanded: true

    readonly property real drawSize: Draw.iconSize(look)

    spacing: look.pillGapSM

    // The ISS comes and goes with the motion.
    DriftReveal {
        shown: root.weather.issSoon
        cfg: root.look.motion
        anchors.verticalCenter: parent.verticalCenter
        FamilyIcon {
            id: issIcon
            look: root.look
            materialName: "satellite_alt"

            SkyIcon {
                anchors.fill: parent
                kind: "iss"
                litColor: issIcon.litColor
            }
        }
    }

    // Material has no moon phases: the crescent stands for the moon.
    FamilyIcon {
        id: moonIcon
        look: root.look
        materialName: "bedtime"
        visible: root.weather.showMoon
        width: root.drawSize
        height: width
        anchors.verticalCenter: parent.verticalCenter

        MoonDisc {
            anchors.fill: parent
            angle: root.weather.quick.angle
            maria: true
            litColor: moonIcon.litColor
            darkColor: Qt.alpha(root.look.surfaceText, root.look.states.track)
        }
    }

    FamilyIcon {
        id: skyIcon
        look: root.look
        tone: root.weather.current ? "normal" : "quiet"
        materialName: root.weather.materialName(root.weather.kind, root.weather.isDay)
        visible: !root.weather.showMoon
        width: root.drawSize
        height: width
        anchors.verticalCenter: parent.verticalCenter

        WeatherIcon {
            anchors.fill: parent
            kind: root.weather.kind
            isDay: root.weather.isDay
            litColor: skyIcon.litColor
        }
    }

    BarDetail {
        look: root.look
        expanded: root.expanded
        // Gone from the row once folded, and with nothing to show, so no spacing stays behind.
        visible: present && (numbers.moonPercent || numbers.temp)
        anchors.verticalCenter: parent.verticalCenter

        Row {
            id: numbers
            readonly property bool moonPercent: root.weather.showMoon && root.conf.moonPercent
            readonly property bool temp: root.conf.tempMode !== "hide" && root.weather.available
            spacing: root.spacing

            BarText {
                look: root.look
                visible: numbers.moonPercent
                text: Units.percent(root.weather.quick.percent)
                anchors.verticalCenter: parent.verticalCenter
            }

            BarText {
                look: root.look
                visible: numbers.temp
                tone: root.weather.current ? "normal" : "quiet"
                text: root.weather.tempText
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
