import QtQuick
import "motion.js" as M

// "This one starts now": the picked icon pulses, then grows and fades out where it is, while
// everything around it leaves with its Appear. Hosts multiply their scale by `s` and set their
// opacity to `o` while `running`. Same choreography for every part (launcher favourites and
// result rows so far); speed follows Appearance, Reduce motion leaves only the fade.
Item {
    id: lp

    property var cfg: ({})
    property real peak: 1.18
    property real end: 1.6

    property real s: 1
    property real o: 1
    readonly property bool running: anim.running

    signal done

    visible: false
    width: 0
    height: 0

    function start() {
        anim.stop();
        s = 1;
        o = 1;
        anim.start();
    }

    function reset() {
        anim.stop();
        s = 1;
        o = 1;
    }

    readonly property bool _calm: M.reduced(cfg)

    SequentialAnimation {
        id: anim
        NumberAnimation {
            target: lp
            property: "s"
            to: lp._calm ? 1 : lp.peak
            duration: M.ms(lp.cfg, 140)
            easing.type: Easing.OutCubic
        }
        ParallelAnimation {
            NumberAnimation {
                target: lp
                property: "s"
                to: lp._calm ? 1 : lp.end
                duration: M.ms(lp.cfg, 320)
                easing.type: Easing.InCubic
            }
            NumberAnimation {
                target: lp
                property: "o"
                to: 0
                duration: M.ms(lp.cfg, 320)
                easing.type: Easing.InQuad
            }
        }
        onFinished: lp.done()
    }
}
