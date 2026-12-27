import QtQuick

// The darkening behind a panel that takes over its monitor (drift · Appearance → "Darken the
// screen behind it"): `Colours.scrim` over the whole window at `dim`, faded in and out with the
// panel's Appear (`driver`).
//
//   Scrim { driver: ap; dim: Config.dim }
Rectangle {
    required property var driver
    property real dim: 0

    anchors.fill: parent
    color: Colours.scrim
    opacity: dim * driver.o
}
