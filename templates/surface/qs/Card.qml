import QtQuick
import "kit/qs"

// What one window of Drift · $human shows, given its state. `active`: this is the window with the
// keyboard (the monitor it opened on).
Item {
    id: card

    required property ${Name}State state
    property bool active: false

    Keys.onEscapePressed: card.state.close("Escape")

    Connections {
        target: card.state
        function onShownChanged() {
            if (card.state.shown && card.active)
                card.forceActiveFocus();
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: Sizes.radiusXL
        color: DriftSettings.panel
    }

    // Clicks inside stay inside.
    MouseArea {
        anchors.fill: parent
    }

    Text {
        textFormat: Text.PlainText
        anchors.centerIn: parent
        text: "$human"
        font.family: DriftSettings.font
        font.pixelSize: Sizes.textXL
        color: Colours.text
    }
}
