import QtQuick

// On a static screen Hyprland stops sending frame callbacks and animations stall until the next
// input. A 1 px dot that changes every frame keeps the monitor repainting. Every surface that
// animates puts one in each window, running only while something moves (one that ran as
// long as its window was open repainted the monitor without end, Landing's whole time):
//   running   something moves now (an Appear's `running`, a drain, a slide)
//   kick()    something starts moving now (a new selection, new content): the dot runs `settle`
//             ms more, long enough for a hover fade or a list to move into place
//   area      an item whose pointer kicks it (hover fades under the pointer, a press), and so
//             does a new focus in its window (Tab)
Rectangle {
    id: dot

    property bool running: false
    property int settle: 1000
    property Item area: null
    readonly property bool active: running || hold.running

    function kick() {
        hold.restart();
    }

    // A move that ends leaves a last frame or two to draw.
    onRunningChanged: if (!running)
        hold.restart()

    width: 1
    height: 1
    color: "white" // colour-exempt: an invisible 1 px dot, not a colour anyone sees
    opacity: 0.004 // colour-exempt: all but invisible, still drawn so frames keep coming

    Timer {
        id: hold
        interval: dot.settle
    }

    // The area's pointer, through handlers of its own on it, and the focus of its window.
    property var _handlers: []
    onAreaChanged: {
        for (const h of _handlers)
            h.destroy();
        _handlers = area ? [hoverHandler.createObject(area), pointHandler.createObject(area)] : [];
    }
    Component {
        id: hoverHandler
        HoverHandler {
            // Qt reports the point again after a frame, at the same place while the pointer rests: only
            // a new place counts, or the dot's own frames would keep it running for good.
            property point last
            onPointChanged: {
                if (point.scenePosition.x === last.x && point.scenePosition.y === last.y)
                    return;
                last = point.scenePosition;
                dot.kick();
            }
            onHoveredChanged: dot.kick()
        }
    }
    Component {
        id: pointHandler
        PointHandler {
            onActiveChanged: dot.kick()
        }
    }
    readonly property Item focusNow: area ? area.Window.activeFocusItem : null
    onFocusNowChanged: if (focusNow)
        kick()

    NumberAnimation on opacity {
        running: dot.active
        from: 0.003
        to: 0.006
        duration: 400
        loops: Animation.Infinite
    }
}
