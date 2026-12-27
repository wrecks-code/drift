import QtQuick
import "../../kit/qs"
import "../../kit/bar"
import "../../kit/motion"
import "../../kit/services"
import "../../kit/services/peripherals.js" as Devices

// drift · Device Batteries' pill: per device its icon and its level (a word where it knows only
// steps), a bolt while it charges; one that runs low in the attention tone. Gone with nothing to show.
DriftReveal {
    id: root

    property var look: ({})
    property var conf: ({})
    property var devices: []

    // Once the last one goes it stays as it was until the pill is gone.
    readonly property var due: Devices.inPill(devices, conf.others, Peripherals.lowPercent)
    property var kept: []
    onDueChanged: if (due.length > 0)
        kept = due
    readonly property var inBar: due.length > 0 || !present ? due : kept

    shown: due.length > 0
    cfg: look.motion ?? ({})

    Row {
        spacing: 0

        Repeater {
            id: slots
            model: KeyedModel {
                id: rows
                source: root.inBar
                key: d => d.id
            }

            DriftReveal {
                id: slot
                required property string key
                required property int index
                required property bool leaving
                readonly property var device: rows.values[key]
                readonly property string tone: Devices.low(device, Peripherals.lowPercent) ? "attention" : "normal"

                shown: !leaving
                cfg: root.look.motion ?? ({})
                onGone: rows.done(key)

                Row {
                    spacing: root.look.spaceXS
                    leftPadding: slot.index > 0 ? root.look.spaceS : 0

                    FamilyIcon {
                        id: icon
                        look: root.look
                        materialName: Devices.materialIcon(slot.device.kind)
                        tone: slot.tone
                        anchors.verticalCenter: parent.verticalCenter
                        Glyph {
                            anchors.fill: parent
                            kind: Devices.glyph(slot.device.kind)
                            level: 1
                            value: slot.device.level / 100
                            litColor: icon.litColor
                        }
                    }
                    BarText {
                        objectName: "deviceLevel"
                        visible: text !== ""
                        look: root.look
                        text: Devices.value(slot.device)
                        tone: slot.tone
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    FamilyIcon {
                        id: bolt
                        objectName: "deviceBolt"
                        visible: slot.device.charging
                        look: root.look
                        small: true
                        materialName: "bolt"
                        anchors.verticalCenter: parent.verticalCenter
                        Glyph {
                            anchors.fill: parent
                            kind: "bolt"
                            litColor: bolt.litColor
                        }
                    }
                }
            }
        }
    }
}
