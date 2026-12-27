import QtQuick
import Quickshell.Widgets
import "scale.js" as S

// An app's icon: the picture at `size` (S.appIcon steps times a surface's own scale), and
// without one the app's first letter in proportion to it, so the app is still there to see and
// click. `glyph` puts an emoji or symbol in the picture's place (the launcher's calculator).
// `tile` draws the letter on a tile, where every row must keep the same shape (a popout's list).
// Never asynchronous unless asked: the launcher's icon theme loader is not thread-safe.
Item {
    id: a

    property string source: ""
    property string name: ""
    property string glyph: ""
    property real size: S.appIcon.l
    property color color: Colours.text
    property string fontFamily: DriftSettings.font
    property bool asynchronous: false
    property bool tile: false
    property color tileColor: Colours.surfaceHighest
    property real tileRadius: Sizes.radiusXS
    readonly property bool hasPicture: glyph === "" && source !== "" && image.status === Image.Ready

    implicitWidth: size
    implicitHeight: size

    IconImage {
        id: image
        anchors.centerIn: parent
        implicitSize: a.size
        visible: a.hasPicture
        source: a.glyph === "" ? a.source : ""
        asynchronous: a.asynchronous
        smooth: true
        mipmap: true
    }

    Rectangle {
        anchors.fill: parent
        visible: a.tile && !a.hasPicture && a.glyph === ""
        radius: a.tileRadius
        color: a.tileColor
    }

    Text {
        objectName: "appIconLetter"
        visible: !a.hasPicture
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: a.glyph !== "" ? a.glyph : (String(a.name || "?").charAt(0) || "?").toUpperCase()
        color: a.color
        font.family: a.fontFamily
        font.pixelSize: Math.max(1, Math.round(a.size * (a.glyph !== "" ? S.appGlyph : S.appLetter)))
    }
}
