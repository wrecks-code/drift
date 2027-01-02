import QtQuick
import "kit/motion"
import "kit/motion/motion.js" as M
import "kit/qs"
import "kit/qs/scale.js" as S
import "parts/notifications"
import "popups.js" as P

// The popups of one monitor at "Bottom centre": a stack, the newest in front, the ones before it
// waiting behind with their edges showing. What waits keeps its time; once the front one leaves, the
// next comes forward and is there long enough to be read. Under the pointer the stack opens upwards
// and every popup can be read and clicked. Each card is as wide as what it says. On its way to
// another monitor (Flight) every monitor draws the stack where it is on the desktop.
Item {
    id: deck

    property string screen: ""
    // This monitor's place and size in the desktop.
    property rect area: Qt.rect(0, 0, 0, 0)
    // The middle of the stack's bottom edge at rest.
    property point spot: Qt.point(0, 0)

    readonly property real s: S.step(Config.conf.size)
    readonly property string timeLeftStyle: P.timeLeftStyle(Config.conf.timerStyle)
    readonly property bool reduceMotion: M.reduced(Config.motion)
    readonly property real step: Math.round(Sizes.spaceM * s)
    // size-exempt: the widest card, room for a long title on one line
    readonly property real widest: Math.min(550 * s, area.width - 2 * Sizes.panelPad)
    readonly property bool inFlight: Flight.flying && Flight.path.includes(screen)
    readonly property bool moving: Flight.flying || settle.running || Array.from(children).some(c => c.moving ?? false)
    readonly property bool busy: Array.from(children).some(c => c.present ?? false)
    readonly property bool replying: Array.from(children).some(c => c.replying ?? false)

    // The popups in, newest first: keys, and the cards for them. Worked out once per change, and the
    // last ones keep their places when all leave together.
    property var order: []
    function reorder() {
        const keys = [];
        for (let i = 0; i < cards.count; i++) {
            const c = cards.itemAt(i);
            if (c?.inside)
                keys.push(c.key);
        }
        if (keys.length > 0 && keys.join() !== order.join())
            order = keys;
        settle.restart();
    }
    function cardFor(key) {
        for (let i = 0; i < cards.count; i++)
            if (cards.itemAt(i)?.key === key)
                return cards.itemAt(i);
        return null;
    }
    readonly property Item front: order.length > 0 ? cardFor(order[0]) : null
    property real frontW: front?.ownW ?? 0
    property real frontH: front?.ownH ?? 0
    Behavior on frontW { Move { duration: M.moveMs(Config.motion) } }
    Behavior on frontH { Move { duration: M.moveMs(Config.motion) } }

    // Opened by the pointer: only once it moved, so a popup that comes up under a resting pointer
    // neither opens nor stays for it.
    readonly property bool open: over.hovered && over.moved && !Flight.flying || replying
    property real fan: open ? 1 : 0
    Behavior on fan { Move { duration: M.moveMs(Config.motion) } }
    onOpenChanged: Notifs.pointed(open)
    Component.onDestruction: if (open)
        Notifs.pointed(false)

    // How far a popup's bottom edge is above the stack's while it is open.
    function above(depth) {
        let sum = 0;
        for (let i = 0; i < depth && i < order.length; i++)
            sum += (cardFor(order[i])?.ownH ?? 0) + step;
        return sum;
    }
    readonly property real openW: order.reduce((w, k) => Math.max(w, cardFor(k)?.ownW ?? 0), 0)

    readonly property point now: {
        if (!inFlight)
            return spot;
        const p = Flight.at(Flight.t);
        return Qt.point(p.x - area.x, p.y - area.y);
    }
    width: open ? openW : frontW
    height: fan > 0 ? Math.max(frontH, above(order.length) - step) : frontH + step * Math.min(P.BEHIND, Math.max(0, order.length - 1))
    x: Math.round(now.x - width / 2)
    y: Math.round(now.y - height)

    component Move: NumberAnimation {
        easing.type: Easing.BezierSpline
        easing.bezierCurve: M.sizeCurve(Config.motion)
    }
    // Long enough for the moves above to end (the window repaints meanwhile).
    Timer {
        id: settle
        interval: 2 * M.microMs(Config.motion)
    }

    // How far the cross stands over a card's corner; the pointer still counts as on the stack there.
    readonly property int corner: Math.round(Sizes.spaceS * s)
    HoverHandler {
        id: over
        margin: deck.corner
        property bool moved: false
        property point first
        onHoveredChanged: {
            moved = false;
            first = point.scenePosition;
        }
        onPointChanged: if (hovered && !moved && Math.abs(point.scenePosition.x - first.x) + Math.abs(point.scenePosition.y - first.y) > Sizes.spaceXS)
            moved = true
    }

    Repeater {
        id: cards
        model: Notifs.popups
        onItemAdded: Qt.callLater(deck.reorder)
        onItemRemoved: Qt.callLater(deck.reorder)

        delegate: Item {
            id: pop

            required property string key
            required property int index
            readonly property NotifEntry entry: Notifs.entry(key)
            readonly property bool here: deck.screen === "" || (entry?.screens ?? []).includes(deck.screen)
            readonly property bool inside: here && (entry?.popupShown ?? false)
            // Takes clicks: not while it leaves or waits behind (`enabled` would grey its buttons then).
            readonly property bool usable: inside && (depth === 0 || deck.open)
            readonly property bool moving: ap.running || clock.running
            readonly property bool present: here && ap.present
            readonly property bool replying: present && card.replying
            readonly property real share: clock.share
            readonly property real ownW: card.width
            readonly property real ownH: card.height

            // Its place in the stack, 0 in front; one that leaves keeps the place it had.
            property int depth: 0
            readonly property int place: deck.order.indexOf(key)
            onPlaceChanged: if (place >= 0)
                depth = place
            property real d: depth
            Behavior on d { Move { duration: M.moveMs(Config.motion) } }
            property real openY: deck.above(depth)
            Behavior on openY { Move { duration: M.moveMs(Config.motion) } }
            // 1: a plain edge behind the front card, 0: itself.
            readonly property real hidden: Math.min(1, d) * (1 - deck.fan)
            readonly property real lag: deck.inFlight ? Flight.at(Flight.t - P.LAG_MS * d).x - Flight.at(Flight.t).x : 0

            z: -index
            width: ownW + (deck.frontW - ownW) * hidden
            height: ownH + (deck.frontH - ownH) * hidden
            x: (deck.width - width) / 2 + lag
            y: deck.height - height - (deck.step * d * (1 - deck.fan) + openY * deck.fan) + ap.travel * 2 * deck.step
            visible: present && d < P.BEHIND + 1
            opacity: ap.o * Math.min(1, P.BEHIND + 1 - d * (1 - deck.fan))
            scale: ap.s
            transformOrigin: Item.Bottom
            transform: Scale {
                origin.x: pop.width / 2
                xScale: 1 - P.NARROWER * pop.d * (1 - deck.fan)
            }

            onInsideChanged: Qt.callLater(deck.reorder)
            onIndexChanged: Qt.callLater(deck.reorder)

            Appear {
                id: ap
                shown: pop.inside
                // Joined or left by the stack's flight: it is there, or gone, with no motion of its own.
                // One whose time runs out on the way still leaves as always.
                cfg: Flight.flying && (pop.entry?.popupShown ?? false) ? Object.assign({}, Config.motion, { instant: true }) : Config.motion
            }

            // What waits behind keeps its time, unless the front one stays until closed.
            readonly property bool waits: depth > 0 && (deck.front?.entry?.timeoutMs ?? 0) > 0
            readonly property bool held: present && (entry?.popupShown ?? false) && (deck.open || waits)

            PopupClock {
                id: clock
                key: pop.key
                entry: pop.entry
                present: pop.present
                held: pop.held
                atLeast: P.READ_MS
                look: deck.timeLeftStyle
                reduceMotion: deck.reduceMotion
            }

            Item {
                anchors.fill: parent
                layer.enabled: DriftSettings.shadow || ap.blur > 0.001
                layer.effect: DriftShadow {
                    driver: ap
                }

                // What shows of it behind the front card: a plain edge, a step lighter than the card.
                Rectangle {
                    anchors.fill: parent
                    visible: pop.hidden > 0
                    radius: card.radius
                    color: Colours.panel
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: pop.d > 1.5 ? Colours.fill(true, false, true) : Colours.selected
                        opacity: pop.hidden
                    }
                }
                NotifCard {
                    id: card
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    entry: pop.entry
                    now: Notifs.now
                    cardStyle: "stack"
                    s: deck.s
                    timeLeft: clock.share
                    timeLeftStyle: deck.timeLeftStyle
                    width: Math.min(deck.widest, Math.ceil(naturalWidth(deck.widest)))
                    height: implicitHeight
                    visible: pop.hidden < 1
                    opacity: Math.max(0, 1 - 2 * pop.hidden)

                    onActivated: !pop.usable ? undefined : pop.entry?.hasDefault && pop.entry?.live ? Notifs.invoke(pop.key, "default") : Notifs.hide(pop.key, true)
                    onCloseRequested: if (pop.usable)
                        Notifs.hide(pop.key, true)
                    onActionRequested: id => pop.usable && Notifs.invoke(pop.key, id)
                    onPictureReady: pic => pop.here && Notifs.keepImage(pop.entry, pic)
                    onReplyOpened: open => Notifs.setReplying(pop.key, open)
                    onReplyRequested: text => Notifs.reply(pop.key, text)
                    onMoreRequested: Notifs.openList(deck.screen)
                }
            }
            // Half over the corner, so the words never make room for it.
            Rectangle {
                objectName: "notificationClose"
                visible: deck.open && pop.hidden === 0 && (card.hovered || cross.hovered)
                anchors {
                    right: parent.right
                    top: parent.top
                    margins: -deck.corner
                }
                width: Sizes.buttonS * deck.s
                height: width
                radius: Sizes.circle(width)
                color: Colours.surfaceHighest
                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    color: Colours.fill(false, tap.pressed, cross.hovered)
                }
                MaterialIcon {
                    anchors.centerIn: parent
                    name: "close"
                    size: Sizes.iconS * deck.s
                }
                HoverHandler {
                    id: cross
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    id: tap
                    onTapped: Notifs.hide(pop.key, true)
                }
            }
        }
    }
}
