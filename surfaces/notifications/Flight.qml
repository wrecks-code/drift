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
    // Ms on the way, in the Drift motion (M.travel); runs on a little so the cards behind arrive too.
    property real t: 0
    property var way: null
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
        const k = way ? way.curve(Math.max(0, when)) : 1;
        return Qt.point(fromX + (toX - fromX) * k, fromY + (toY - fromY) * k);
    }

    function fly(name) {
        const a = screenOf(home);
        const b = screenOf(name);
        if (!b)
            return false;
        to = name;
        if (!a || M.reduced(Config.motion)) {
            way = null;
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
        way = M.travel(M.style(Config.motion), Math.hypot(toX - fromX, toY - fromY));
        t = 0;
        began = Date.now();
        flying = true;
        path = P.onWay(Array.from(Quickshell.screens), { x: fromX, y: fromY }, { x: toX, y: toY });
        return true;
    }
    function land() {
        home = to;
        landed();
        flying = false;
    }

    // By the clock, as Appear: an animation's own time starts over when a window maps, and the next
    // monitor's does on the way. Asked for only without "Reduce motion" (fly).
    property double began: 0
    readonly property real total: (way?.dur ?? 0) + P.LAG_MS * P.BEHIND
    function step() {
        t = (Date.now() - began) * M.speed(Config.motion);
        if (t >= total)
            land();
    }
    FrameAnimation {
        running: root.flying && root.way !== null
        onTriggered: root.step()
    }
    // Without frames (a screen that goes off) it lands all the same.
    Timer {
        interval: M.ms(Config.motion, root.total) + 400
        running: root.flying && root.way !== null
        onTriggered: root.land()
    }
}
