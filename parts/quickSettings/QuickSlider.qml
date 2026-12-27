import QtQuick
import "../../kit/qs"
import "../../kit/bar/units.js" as Units

// A Quick Settings slider: a round button with the icon (mute and the like), the bar, the value in
// words ("64%", "Muted") and, with `more`, a chevron to its page (without one the value stays in the same column). Muted reads as an icon with a
// slash, the word and a faint bar, not as a colour. The bar is a PopoutSlider: drag, click, the
// wheel and the keys step 5%. Tab reaches the round button, the bar and the chevron.
Item {
    id: s

    property string iconName: ""
    // 0..maximum (1 = 100%).
    property real value: 0
    property real maximum: 1
    property bool muted: false
    property bool more: false
    property string mutedText: "Muted"
    // What a screen reader calls the slider ("Volume") and the round button ("Mute"); without a
    // button name the button does nothing and Tab passes it by.
    property string accessibleName: ""
    property string buttonName: ""

    signal moved(real value)
    signal iconTapped
    signal opened

    // The value text, for the test that measures the column.
    readonly property alias valueLabel: label
    // The bar, for the test that compares the popouts' key tables.
    readonly property alias bar: track

    height: Sizes.controlM

    IconButton {
        id: button
        size: "l"
        on: s.muted
        iconName: s.iconName
        text: s.buttonName
        tipAlign: Qt.AlignLeft
        // Without a name the icon only says what the slider sets (brightness): no button.
        enabled: s.enabled && s.buttonName !== ""
        opacity: s.enabled ? 1 : Colours.disabledLevel
        onClicked: s.iconTapped()
    }

    // The bar (kit/qs PopoutSlider): the media popout's keys and wheel too.
    PopoutSlider {
        id: track
        // size-exempt: the gap after the slider's button, between two steps of the scale
        x: button.width + 10
        width: label.x - x - Sizes.spaceM
        height: parent.height
        value: s.value
        maximum: s.maximum
        dim: s.muted
        live: s.enabled
        accessibleName: s.accessibleName
        onMoved: v => s.moved(v)
    }

    TextMetrics {
        id: percentWidth
        font.family: label.font.family
        font.pixelSize: label.font.pixelSize
        text: "100%"
    }
    TextMetrics {
        id: mutedWidth
        font.family: label.font.family
        font.pixelSize: label.font.pixelSize
        font.weight: Font.Bold
        text: s.mutedText
    }

    PopoutText {
        id: label
        role: "quiet"
        // One column for every slider, with a chevron or without: the chevron's room is kept.
        x: s.width - chevron.width - Sizes.spaceXS - width
        // The widest value ("100%", or the muted word in bold), the same for every slider.
        width: Math.ceil(Math.max(percentWidth.advanceWidth, mutedWidth.advanceWidth))
        anchors.verticalCenter: parent.verticalCenter
        horizontalAlignment: Text.AlignRight
        text: s.muted ? s.mutedText : Units.percent(s.value * 100)
        // Muted reads bold, not only in words: no role says "off".
        font.weight: s.muted ? Font.Bold : Font.Normal
        font.features: {
            "tnum": 1
        }
    }

    IconButton {
        id: chevron
        visible: s.more
        x: s.width - width
        anchors.verticalCenter: parent.verticalCenter
        size: "l"
        iconName: "chevron_right"
        text: s.accessibleName + " page"
        tipAlign: Qt.AlignRight
        enabled: s.enabled
        onClicked: s.opened()
    }
}
