import QtQuick
import "../kit/bar"
import qs

// A separator or a spacer in the bar's layout (kit/bar/layout.js): no widget, only room. A
// separator takes the spacing (Settings → Bar) with its mark in the middle, and grows and shrinks
// with the widgets it stands between, so they slide in once; a spacer takes the free room of its
// zone (Section.spacerWidth).
Item {
    id: mark

    required property string modelData
    required property int index
    property var zone: null

    readonly property int cellIndex: index
    readonly property string kind: modelData
    readonly property var at: zone?.arranged[index] ?? ({})
    readonly property real grow: at.shown ? Math.min(zone.revealOf(at.from), zone.revealOf(at.to)) : 0

    implicitWidth: kind === "spacer" ? (zone?.spacerWidth ?? 0) : Math.round(Config.groupGap * grow)
    implicitHeight: BarLook.pillHeight
    visible: implicitWidth > 0

    BarText {
        visible: mark.kind === "separator" && Config.conf.separator === "dot"
        x: Math.round((mark.width - implicitWidth) / 2)
        anchors.verticalCenter: parent.verticalCenter
        look: BarLook.look
        text: "•"
        color: BarLook.look.mutedColor
        font.pixelSize: BarLook.look.textS
    }
    Rectangle {
        visible: mark.kind === "separator" && Config.conf.separator === "line"
        x: Math.round((mark.width - width) / 2)
        anchors.verticalCenter: parent.verticalCenter
        width: BarLook.look.dividerWidth
        height: Math.round(BarLook.pillHeight * 0.5)
        color: BarLook.look.mutedColor
    }
}
