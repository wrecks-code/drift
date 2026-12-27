import QtQuick
import "tone.js" as Tone
import "../qs/look.js" as L
import "line.js" as Line

// A Material Symbols icon in a bar pill, at the bar's icon size, coloured by `tone` like BarText.
// In a pill it is as tall as the pill, whatever the glyph's own height, and the glyph is centred
// in it (kit/bar/line.js): every icon in the bar is centred on one line, however the widget
// nests it, and a row or reveal around it is one line tall too.
//   BarIcon { look: root.look; name: "event"; tone: root.soon ? "attention" : "normal" }
Item {
    id: i

    property var look: ({})
    property string name: ""
    property string tone: "normal"
    // The slot this icon stands in (null outside the bar: then it is as tall as its glyph).
    property Item barSlot: null
    Component.onCompleted: barSlot = Line.slotOf(i)
    onParentChanged: barSlot = Line.slotOf(i)

    implicitWidth: glyph.implicitWidth
    implicitHeight: barSlot ? barSlot.implicitHeight : glyph.implicitHeight

    Text {
        id: glyph
        anchors.centerIn: parent
        text: i.name
        color: Tone.color(i.look, i.tone)
        font.family: "Material Symbols Rounded"
        font.pixelSize: i.look.iconSize ?? L.defaults.iconSize
        renderType: i.look.renderType ?? Text.QtRendering
    }
    // Attention is more than a colour: a 2 px line under the glyph, as under BarText.
    Rectangle {
        visible: Tone.marked(i.tone) && i.name !== ""
        x: glyph.x + 2
        y: Math.round(glyph.y + glyph.baselineOffset + 3)
        width: glyph.width - 4
        height: 2
        radius: 1
        color: glyph.color
    }
}
