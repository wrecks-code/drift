import QtQuick
import "oled.js" as O

// Burn-in protection for one monitor's bar (Settings → Bar → Burn-in protection), as state:
// BarWindow tells it where the pointer is, whether a popout is open and whether the user is idle,
// and applies `shown`, `offset` and `opacity`. Tests make the times short.
//   hideMode    "always": hidden until the pointer rests on the top edge (`revealMs`); shown while
//               the pointer is on the bar or one of its popouts is open; hidden again `hideMs`
//               after the pointer left. "smart": the same while a window reaches into the strip
//               (`covered`, kit/qs/hypr.js coveredMonitors), shown while none does.
//               "never": always shown
//   pixelShift  the content one pixel further every `shiftMs`, around a square up to
//               `shiftPixels` from where it belongs (oled.js: on average it stays centred)
//   dim         `dimOpacity` while idle, full again on any input
QtObject {
    id: guard

    property string hideMode: "never"
    property bool covered: false
    // Hiding is on for this monitor (either mode): the shown bar's own opacity, and its strip
    // follows "Make room" or "Over windows".
    readonly property bool hiding: hideMode === "always" || hideMode === "smart"
    // It hides now, until the pointer brings it in.
    readonly property bool autoHide: hideMode === "always" || (hideMode === "smart" && covered)
    property bool pixelShift: false
    property bool dim: false
    property int shiftPixels: 2
    property int shiftMs: 180000
    // The window hands in drift · Bar's setting; without it the bar does not dim.
    property real dimOpacity: 1
    property int revealMs: 250
    property int hideMs: 800

    // The pointer is in the bar window's input area: the top edge while hidden, the bar when shown.
    property bool hovered: false
    property bool popoutOpen: false
    // "Make room" (the default) or "Over windows": whether the shown bar takes its strip from the
    // windows. The strip changes once per show and once per hide, not per frame of the slide.
    property bool makeRoom: true
    property bool idle: false

    property bool revealed: false
    readonly property bool shown: !autoHide || revealed || popoutOpen
    // The strip the bar keeps from the windows: always without hiding; with it only while shown
    // in "Make room" (Smart without a window in the strip too). A popout holds it in place (it
    // holds `shown`).
    readonly property bool reserves: !hiding || (makeRoom && shown)
    property int step: 0
    readonly property var offset: pixelShift ? O.shiftAt(step, shiftPixels) : ({ x: 0, y: 0 })
    readonly property real opacity: dim && idle && !popoutOpen ? dimOpacity : 1

    function update() {
        if (!autoHide) {
            revealTimer.stop();
            hideTimer.stop();
            revealed = false;
            return;
        }
        if (hovered) {
            hideTimer.stop();
            if (!revealed)
                revealTimer.restart();
            return;
        }
        revealTimer.stop();
        if (revealed && !popoutOpen)
            hideTimer.restart();
        else
            hideTimer.stop();
    }
    onHoveredChanged: update()
    onPopoutOpenChanged: update()
    // A window reaching into the strip while the pointer is on the bar (Smart): it stays until the
    // pointer leaves, as if it had come in by the edge.
    onAutoHideChanged: {
        if (autoHide && hovered)
            revealed = true;
        update();
    }
    onPixelShiftChanged: step = 0

    readonly property Timer revealTimer: Timer {
        interval: guard.revealMs
        onTriggered: guard.revealed = true
    }
    readonly property Timer hideTimer: Timer {
        interval: guard.hideMs
        onTriggered: guard.revealed = guard.hovered || guard.popoutOpen
    }
    readonly property Timer shiftTimer: Timer {
        interval: guard.shiftMs
        repeat: true
        running: guard.pixelShift
        onTriggered: guard.step = (guard.step + 1) % Math.max(1, O.cycle(guard.shiftPixels))
    }
}
