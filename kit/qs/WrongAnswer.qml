import QtQuick
import "../motion/motion.js" as M

// The one look of a wrong answer in a prompt (the password dialog, Wi-Fi, Bluetooth): a line
// under the fields, bold with an error icon while `bad` (never by colour alone), quiet otherwise
// ("Checking…"), and a shake of the card. The card moves with `transform: Translate { x: <this>.nudge }`
// and keeps its window repainting while `moving`. With "Reduce motion" there is no shake; the line says it.
Row {
    id: w

    property string text: ""
    property bool bad: false
    readonly property real nudge: _x
    readonly property bool moving: shakeAnim.running
    property real _x: 0

    function shake() {
        if (!M.reduced(DriftSettings.motion))
            shakeAnim.restart();
    }

    spacing: Sizes.spaceS

    MaterialIcon {
        id: icon
        name: "error"
        size: Sizes.iconM
        filled: true
        visible: w.bad
        anchors.verticalCenter: parent.verticalCenter
    }
    Text {
        id: line
        objectName: "wrongAnswerLine"
        textFormat: Text.PlainText
        anchors.verticalCenter: parent.verticalCenter
        width: w.width - (w.bad ? icon.width + w.spacing : 0)
        elide: Text.ElideRight
        text: w.text
        color: w.bad ? Colours.text : Colours.textSecondary
        font.family: DriftSettings.font
        font.pixelSize: Sizes.textS
        font.weight: w.bad ? Font.Bold : Font.Normal
    }

    // Side to side, smaller each time.
    SequentialAnimation {
        id: shakeAnim
        NumberAnimation { target: w; property: "_x"; to: 12; duration: M.ms(DriftSettings.motion, 40); easing.type: Easing.OutQuad }
        NumberAnimation { target: w; property: "_x"; to: -10; duration: M.ms(DriftSettings.motion, 70); easing.type: Easing.InOutQuad }
        NumberAnimation { target: w; property: "_x"; to: 6; duration: M.ms(DriftSettings.motion, 60); easing.type: Easing.InOutQuad }
        NumberAnimation { target: w; property: "_x"; to: -3; duration: M.ms(DriftSettings.motion, 50); easing.type: Easing.InOutQuad }
        NumberAnimation { target: w; property: "_x"; to: 0; duration: M.ms(DriftSettings.motion, 40); easing.type: Easing.OutQuad }
    }
}
