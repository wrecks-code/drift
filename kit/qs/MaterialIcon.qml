import QtQuick

// A Material Symbols icon by name, for surfaces (the font: deps.json, material-symbols;
// settings pages DriftIcon, bar widgets BarIcon). `filled` fills its shape: use it with a second
// cue (text, outline), never as the only sign of a state.
Text {
    property string name: ""
    property real size: Sizes.iconM
    property bool filled: false

    text: name
    color: Colours.text
    font.family: "Material Symbols Rounded"
    font.pixelSize: size
    font.variableAxes: ({ "FILL": filled ? 1 : 0, "wght": 400, "opsz": Math.min(48, Math.max(20, size)) })
    renderType: Text.NativeRendering
    width: size
    height: size
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
}
