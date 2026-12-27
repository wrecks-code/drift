import QtQuick
import "../../kit/qs"

// One large sample of a font: a clock, a heading, a sentence, and the characters that tell one font
// from another. `mono`: the font for numbers and codes, so a code, a PIN and look-alikes.
Rectangle {
    id: sample

    property string family: ""
    property bool mono: false

    implicitHeight: lines.implicitHeight + 2 * Ui.spaceL
    radius: Ui.radiusS
    color: Ui.surfaceContainerLowest
    clip: true

    component Line: Text {
        width: lines.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: Ui.surfaceText
        font.family: sample.family
        font.pixelSize: Ui.textM
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: Ui.textS
    }

    Column {
        id: lines
        x: Ui.spaceL
        width: parent.width - 2 * x
        anchors.verticalCenter: parent.verticalCenter
        spacing: Ui.spaceS

        Line {
            text: sample.mono ? "482 913" : "18:06"
            font.pixelSize: Sizes.textDisplay
            wrapMode: Text.NoWrap
        }
        Line {
            visible: !sample.mono
            text: "Tuesday, 22 December"
            font.pixelSize: Ui.textL
            font.weight: Font.DemiBold
        }
        Line {
            text: sample.mono ? "if (left != 0) { wait(10); }" : "Quiet fog lay over the valley, just as the ferry left."
            color: Ui.surfaceVariantText
        }
        Line {
            objectName: "telling"
            text: sample.mono ? "0O 1lI\n69 @&" : "Rag l1I\nQy& 69"
            font.pixelSize: Sizes.textDisplay
            fontSizeMode: Text.FixedSize
        }
    }
}
