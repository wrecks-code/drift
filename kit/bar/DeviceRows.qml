import QtQuick
import "../qs"
import "../services"
import "../services/peripherals.js" as Devices

// The devices with a battery, one line each: icon, name, a bolt while it charges, the level (bold
// when it is low, so it reads without colour). Device Batteries' popout and Quick Settings show it.
KeyedColumn {
    id: list

    // Peripherals.devices
    property var devices: []
    source: devices
    key: d => d.id

    delegate: Item {
        id: row
        required property var modelData
        readonly property bool low: Devices.low(modelData, Peripherals.lowPercent)

        width: parent?.width ?? 0
        implicitHeight: name.implicitHeight + 2 * Sizes.spaceXS
        Accessible.role: Accessible.StaticText
        Accessible.name: modelData.name + ", " + Devices.spoken(modelData, Peripherals.lowPercent)

        Glyph {
            id: icon
            x: Sizes.spaceSM
            width: Sizes.iconM
            height: width
            anchors.verticalCenter: parent.verticalCenter
            kind: Devices.glyph(row.modelData.kind)
            level: 1
            value: row.modelData.level / 100
            litColor: Colours.text
        }
        PopoutText {
            id: name
            role: "title"
            font.weight: Font.Medium
            anchors.left: icon.right
            anchors.leftMargin: Sizes.spaceM
            anchors.right: bolt.left
            anchors.rightMargin: Sizes.spaceS
            anchors.verticalCenter: parent.verticalCenter
            text: row.modelData.name
            elide: Text.ElideRight
        }
        Glyph {
            id: bolt
            visible: row.modelData.charging
            anchors.right: value.left
            anchors.rightMargin: Sizes.spaceXS
            anchors.verticalCenter: parent.verticalCenter
            width: visible ? Sizes.iconS : 0
            height: Sizes.iconS
            kind: "bolt"
            litColor: Colours.text
        }
        PopoutText {
            id: value
            role: row.low ? "title" : "quiet"
            anchors.right: parent.right
            anchors.rightMargin: Sizes.spaceSM
            anchors.verticalCenter: parent.verticalCenter
            text: Devices.value(row.modelData) || "Connected"
            font.features: { "tnum": 1 }
        }
    }
}
