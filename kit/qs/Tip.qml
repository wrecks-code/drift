import QtQuick
import "../motion"

// The one tooltip bubble: the solid panel colour with a line around it, 14 px corners,
// its text a name or a few short lines. Its owner places it; `above` says on which side of the
// thing it names, so it slides in from there. It shows once the pointer has rested `delay` ms on
// the owner (0: at once, the dock's names while the pointer runs along the icons). The settings app
// places it with DriftTip (kit/), the tray and Quick Settings' drives with TipWindow.
Rectangle {
    id: tip

    property bool shown: false
    property alias text: label.text
    property int delay: 300
    property bool above: true
    readonly property alias present: ap.present
    readonly property alias moving: ap.running

    width: label.implicitWidth + 24
    height: label.implicitHeight + 12
    radius: Sizes.radiusM
    color: DriftSettings.panelSolid
    border.width: 1
    border.color: Colours.line
    opacity: ap.o
    visible: ap.present
    transform: Translate {
        y: tip.above ? ap.lift : -ap.lift
    }

    Timer {
        id: rest
        interval: tip.delay
        running: tip.shown && tip.delay > 0
    }
    Appear {
        id: ap
        shown: tip.shown && tip.text !== "" && !rest.running
        cfg: DriftSettings.motion
        unit: 0.25
    }

    Text {
        id: label
        anchors.centerIn: parent
        color: Colours.text
        textFormat: Text.PlainText
        font.family: DriftSettings.font
        font.pixelSize: Sizes.textS
    }
}
