import QtQuick

// Time left as water: the notifications' water in the item it lies under (a timer's
// readout, a running meeting's row, a held power action), up to `level` (0..1), in the shape
// `radius`. Always there while something runs out or fills up (no surface styles). The wave
// rolls on TimeFill's own clock and stands still with "Reduce motion".
TimeFill {
    id: water


    visible: level > 0
    kind: "water"
    body: Colours.selected
    rim: Colours.text
}
