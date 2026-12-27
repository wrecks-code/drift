import QtQuick
import Quickshell
import Quickshell.Widgets
import "kit/motion"
import "kit/qs"
import "kit/motion/motion.js" as M

// A picked side window: a still of its card flies to the middle and grows while it fades, over
// the window that is moving in underneath. `l` = the launcher. The flight takes the chosen motion
// style's own entering curve (a spring overshoots, a glide eases in) over a time that follows the
// speed, as the launch does; the fade runs on the time, so an overshoot never cuts it.
Item {
    required property var l
    // What the card flies across: its middle is where it ends.
    required property Item area

    id: pullGhost
    z: 11
    visible: l.launchingId === "pull"
    // Time through the flight 0..1, and the style's curve on it (may pass 1 with a spring).
    property real u: 0
    readonly property var m: M.motion(M.style(Config.motion), true)
    readonly property real f: u >= 1 ? 1 : m.curve(u * m.dur)
    property rect a: Qt.rect(0, 0, 0, 0)
    property rect b: Qt.rect(0, 0, 0, 0)
    x: a.x + (b.x - a.x) * f
    y: a.y + (b.y - a.y) * f
    width: a.width + (b.width - a.width) * f
    height: a.height + (b.height - a.height) * f
    opacity: u < 0.45 ? 1 : 1 - (u - 0.45) / 0.55
    ShaderEffectSource {
        id: pullSrc
        anchors.fill: parent
        live: false
        hideSource: false
    }
    NumberAnimation {
        id: pullAnim
        target: pullGhost
        property: "u"
        from: 0
        to: 1
        duration: M.ms(Config.motion, 380)
        onFinished: l.launchDone()
    }
    Connections {
        target: pullGhost.l
        function onPullCard(item, c) {
            if (M.reduced(Config.motion)) {   // "Reduce motion": no flight, the new window just appears
                pullGhost.l.launchDone();
                return;
            }
            const p = item.mapToItem(pullGhost.parent, 0, 0);
            pullGhost.a = Qt.rect(p.x, p.y, item.width, item.height);
            const asp = item.width / Math.max(1, item.height);
            const w = Math.min(area.width * 0.8, area.height * 0.8 * asp);
            pullGhost.b = Qt.rect((area.width - w) / 2, (area.height - w / asp) / 2, w, w / asp);
            pullGhost.u = 0;
            pullSrc.sourceItem = item;
            pullSrc.scheduleUpdate();
            pullAnim.restart();
        }
    }
}
