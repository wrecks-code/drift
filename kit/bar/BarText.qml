import QtQuick
import "tone.js" as Tone
import "../qs/look.js" as L
import "line.js" as Line

// Text in a bar pill: font, size and rendering from `look`, colour and weight from `tone`
// ("normal", "quiet", "attention": kit/bar/tone.js, docs/WIDGETS.md). A pill sets no colour, weight,
// size, family or opacity on its text, and never places it vertically: in a pill it is as tall as
// the pill and centres its line there, so every text in the bar stands on one baseline however
// the widget nests it (kit/bar/line.js). `drift lint` holds pills to both.
Text {
    id: t
    property var look: ({})
    property string tone: "normal"
    // The time's weight: drift · Time only.
    property bool clock: false
    // The slot this text stands in (null outside the bar: a popout keeps the text's own height).
    property Item barSlot: null
    Component.onCompleted: barSlot = Line.slotOf(t)
    onParentChanged: barSlot = Line.slotOf(t)

    lineHeightMode: barSlot ? Text.FixedHeight : Text.ProportionalHeight
    lineHeight: barSlot ? barSlot.implicitHeight : 1

    color: Tone.color(look, tone)
    font.pixelSize: look.textSize ?? L.defaults.textSize
    font.family: look.fontFamily ?? L.defaults.fontFamily
    font.weight: Tone.weight(look, tone, clock)
    // Digits of one width: a number that changes keeps the pill's width.
    font.features: ({ "tnum": 1 })
    renderType: look.renderType ?? Text.QtRendering
    renderTypeQuality: look.renderQuality ?? Text.DefaultRenderTypeQuality
    textFormat: Text.PlainText
    wrapMode: Text.WordWrap
    elide: Text.ElideRight
    verticalAlignment: Text.AlignVCenter

    // Attention is more than a colour and a weight: a 2 px line under the text, drawn here so
    // it takes no room (the pill keeps its width and the text its baseline).
    Rectangle {
        readonly property real w: Math.min(t.contentWidth, t.width)
        visible: Tone.marked(t.tone) && t.text !== ""
        x: t.horizontalAlignment === Text.AlignHCenter ? (t.width - w) / 2 : t.horizontalAlignment === Text.AlignRight ? t.width - w : 0
        y: Math.round(t.baselineOffset + 3)
        width: w
        height: 2
        radius: 1
        color: t.color
    }
}
