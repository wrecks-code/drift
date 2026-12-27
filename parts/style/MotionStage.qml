import QtQuick
import "../../kit/qs"
import "../../kit/motion"

// A panel that closes and opens once in a motion style, at full size and real speed, then rests
// open. Nothing plays by itself: `play(style)` does, `slow` at a quarter of the speed. The outline
// is where the panel lands, so travel, growth and overshoot have something to be seen against.
Backdrop {
    id: stage

    // What is playing, or played last.
    property string style: ""
    property bool slow: false
    property real speed: 100
    property bool cascade: false
    readonly property alias appear: ap
    readonly property bool resting: ap.shown && !ap.running && panel.resting && !dwell.running

    // `after`: a pointer that only crosses a name on its way plays nothing.
    function play(name, slowly, after) {
        dwell.next = name;
        dwell.slowly = slowly === true;
        dwell.interval = after ?? 0;
        dwell.restart();
    }
    function cancel() {
        dwell.stop();
    }

    function start(name, slowly) {
        const open = ap.shown && !ap.running;
        pause.stop();
        style = name;
        slow = slowly;
        ap.shown = false;
        // Caught in the middle of another run: shut at once, so the new style is not seen half way.
        if (!open) {
            ap.finish();
            panel.finish();
            pause.restart();
        }
    }

    Timer {
        id: dwell
        property string next: ""
        property bool slowly: false
        onTriggered: stage.start(next, slowly)
    }
    Timer {
        id: pause
        interval: 250
        onTriggered: ap.shown = true
    }

    Appear {
        id: ap
        shown: true
        cfg: ({ style: stage.style, speed: stage.speed * (stage.slow ? 0.25 : 1), cascade: stage.cascade })
        onSettled: open => {
            if (!open)
                pause.restart();
        }
    }

    Rectangle {
        anchors.fill: panel
        radius: Sizes.radiusXL
        color: "transparent"
        border.width: 1
        border.color: Colours.text
        visible: !stage.resting
    }

    SamplePanel {
        id: panel
        anchors.horizontalCenter: parent.horizontalCenter
        y: (parent.height - height) / 2
        width: Math.min(implicitWidth, parent.width - 2 * Sizes.spaceXL)
        driver: ap
        cascade: stage.cascade
        opacity: ap.o
        scale: ap.s
        transform: Translate {
            y: ap.lift
        }
    }

    KeepAlive {
        running: !stage.resting
    }
}
