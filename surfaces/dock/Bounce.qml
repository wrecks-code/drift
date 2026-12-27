import QtQuick
import "kit/motion/motion.js" as M

// The dock's launch / urgent bounce: the icon jumps twice. "Reduce motion" (cfg) leaves it out;
// an urgent app still brings the dock up and carries its attention mark (DockItem). `icon` has a `lift` (px, negative is up).
SequentialAnimation {
    id: b

    required property Item icon
    property var cfg: ({})
    property real size: 0

    function bounce() {
        if (!M.reduced(cfg))
            restart();
    }

    // Back to rest at once: the app did not start.
    function settle() {
        stop();
        b.icon.lift = 0;
    }

    loops: 2
    NumberAnimation {
        target: b.icon
        property: "lift"
        to: -b.size * 0.3
        duration: M.ms(b.cfg, 260)
        easing.type: Easing.OutQuad
    }
    NumberAnimation {
        target: b.icon
        property: "lift"
        to: 0
        duration: M.ms(b.cfg, 320)
        easing.type: Easing.OutBounce
    }
}
