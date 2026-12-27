import QtQuick
import "qs"

// Text on a settings page: the page font, its text colour, native rendering.
Text {
    color: Ui.surfaceText
    font.family: Ui.fontFamily
    font.pixelSize: Ui.textM
    renderType: Text.NativeRendering
    textFormat: Text.PlainText
    wrapMode: Text.WordWrap
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter
}
