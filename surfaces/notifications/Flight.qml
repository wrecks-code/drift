pragma Singleton
import QtQuick
import Quickshell
import "kit/qs"
import "kit/motion/motion.js" as M
import "popups.js" as P

// Where the stack at "Bottom centre" stands, and its way to the monitor you changed to (drift ·
// Notifications → Comes along): one path across the desktop, every monitor on it draws its part,
// so the stack goes over the edge between two monitors in one move. Notifs says when.
Singleton {
    id: root

    // The monitor the stack is on, and the one it flies to.
    property string home: ""
    property string to: ""
    property bool flying: false
    // The monitors the way leads over, both ends included.
    property var path: []
    // 0 at the start, 1 there; runs on a little so the cards behind arrive too (`at`).
    property real t: 1
    property real fromX: 0
    property real fromY: 0
    property real toX: 0
    property real toY: 0
    signal landed

    function screenOf(name) {
        return Array.from(Quickshell.screens).find(s => s.name === name) ?? null;
    }
    // The middle of the stack's bottom edge on a monitor, on that monitor.
    function spot(screen) {
        return Qt.point(screen.width / 2, screen.height - P.deckRaise(screen.height, Config.conf.offset, Config.dock.room(screen.name)));
    }
    // That point on the way at `when`, in the desktop's coordinates.
    function at(when) {
        const k = Math.max(0, Math.min(1, when));
        return Qt.point(fromX + (toX - fromX) * k, fromY + (toY - fromY) * k);
    }

    function fly(name) {
        const a = screenOf(home);
        const b = screenOf(name);
        if (!b)
            return false;
        to = name;
        if (!a || M.reduced(Config.motion)) {
            flying = true;
            path = Array.from(new Set([home, name]));
            land();
            return true;
        }
        const pa = spot(a);
        const pb = spot(b);
        fromX = a.x + pa.x;
        fromY = a.y + pa.y;
        toX = b.x + pb.x;
        toY = b.y + pb.y;
        t = 0;
        flying = true;
        path = P.onWay(Array.from(Quickshell.screens), { x: fromX, y: fromY }, { x: toX, y: toY });
        run.restart();
        return true;
    }
    function land() {
        home = to;
        landed();
        flying = false;
        t = 1;
    }

    // Asked for only without "Reduce motion" (fly).
    NumberAnimation {
        id: run
        target: root
        property: "t"
        from: 0
        to: 1 + P.LAG * 3
        duration: M.ms(Config.motion, root.path.length > 2 ? 1100 : 820)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.42, 0.04, 0.32, 1, 1, 1]
        onFinished: root.land()
    }
}
