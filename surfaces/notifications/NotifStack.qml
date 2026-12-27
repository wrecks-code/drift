import QtQuick
import "kit/motion"
import "kit/motion/motion.js" as M
import "kit/qs"
import "kit/qs/scale.js" as S
import "parts/notifications"
import "popups.js" as P

// The popups of one monitor, without their window (tests load it as it is): the newest nearest the
// corner (on top, or at the bottom for "Bottom right"). Each comes in from the side it sits on
// with the Drift motion and leaves on one timeline while its room closes, so the others close up.
// Every monitor a popup shows on draws its own copy; the copies share one entry, so its time, a
// close or an action are the same on all of them. Hovering any copy holds its time; a click runs
// its default action (or just closes it), right-click or the cross closes it.
Column {
    id: stack

    // The monitor's connector name; "" draws every popup (the tests).
    property string screen: ""

    // drift · Notifications: the style, the size (text, pictures, spacing and width alike), the
    // position and its distance from the edge.
    readonly property string cardStyle: Config.conf.cardStyle
    readonly property real s: S.step(Config.conf.size)
    readonly property int cardWidth: Math.round((cardStyle === "compact" ? Sizes.popoutNarrow : Sizes.popoutNormal) * s)
    readonly property var place: P.place(Config.conf.position, Config.conf.offset)
    readonly property bool reduceMotion: M.reduced(Config.motion)
    // "Time left as": water, bar or off.
    readonly property string timeLeftStyle: P.timeLeftStyle(Config.conf.timerStyle)
    readonly property bool moving: Array.from(children).some(c => c.moving ?? false)
    // A popup is drawn here (in or leaving): the window stays mapped.
    readonly property bool busy: Array.from(children).some(c => c.present ?? false)
    // A reply field is open on one of this monitor's popups: its window takes the keyboard.
    readonly property bool replying: Array.from(children).some(c => c.replying ?? false)

    width: cardWidth

    // "Bottom right": the column is mirrored top to bottom and each popup mirrored back, so the
    // newest (the model's first) sits at the bottom and the others go up.
    transform: Scale {
        origin.y: stack.height / 2
        yScale: stack.place.newestAtBottom ? -1 : 1
    }

    Repeater {
        model: Notifs.popups

        delegate: Item {
            id: pop

            required property string key
            readonly property NotifEntry entry: Notifs.entry(key)
            readonly property bool here: stack.screen === "" || (entry?.screens ?? []).includes(stack.screen)
            // Coming, going, or its time running down (the water or the bar).
            readonly property bool moving: ap.running || drain.running
            readonly property bool present: here && ap.present
            readonly property bool replying: present && card.replying
            readonly property bool held: present && card.hovered && (entry?.popupShown ?? false)
            readonly property int gap: Math.round(Sizes.spaceM * stack.s)

            width: stack.cardWidth
            height: Math.round((card.implicitHeight + gap) * Math.min(1, Math.max(0, ap.room)))
            visible: present
            transform: Scale {
                origin.y: pop.height / 2
                yScale: stack.place.newestAtBottom ? -1 : 1
            }

            Appear {
                id: ap
                shown: pop.here && (pop.entry?.popupShown ?? false)
                cfg: Config.motion
            }

            // Notifs counts the copies drawn (the popup is gone once none is left) and the ones
            // under the pointer (its time holds while any is).
            property bool counted: false
            property bool holding: false
            onPresentChanged: tell()
            onHeldChanged: tell()
            Component.onCompleted: tell()
            Component.onDestruction: {
                if (counted)
                    Notifs.presence(key, false);
                if (holding && entry)
                    entry.holds = Math.max(0, entry.holds - 1);
            }
            function tell() {
                if (holding !== held && entry) {
                    holding = held;
                    entry.holds = Math.max(0, entry.holds + (held ? 1 : -1));
                }
                if (counted !== present) {
                    counted = present;
                    Notifs.presence(key, present);
                }
            }

            // The share of its time left, for the water or the bar (-1: none, it stays until
            // closed). It runs down with the entry's one clock and stops with it on hover; with
            // "Reduce motion" it drops once a second instead of sliding. Nothing runs with "off".
            property real share: -1
            function sync() {
                drain.stop();
                const e = entry;
                if (!e || e.timeoutMs <= 0 || stack.timeLeftStyle === "off") {
                    share = -1;
                    return;
                }
                const ms = e.counting && e.since > 0 ? e.leftMs - (Date.now() - e.since) : e.leftMs;
                share = stack.reduceMotion ? P.stepped(ms, e.timeoutMs) : P.fraction(ms, e.timeoutMs);
                if (e.counting && !stack.reduceMotion && share > 0) {
                    drain.from = share;
                    drain.duration = Math.max(1, ms);
                    drain.start();
                }
            }
            // Not a transition: it lasts exactly as long as the popup's time (none with "Reduce motion", above).
            NumberAnimation {
                id: drain
                target: pop
                property: "share"
                to: 0
            }
            Timer {
                interval: P.STEP_MS
                repeat: true
                running: stack.reduceMotion && stack.timeLeftStyle !== "off" && (pop.entry?.counting ?? false)
                onTriggered: pop.sync()
            }
            Connections {
                target: pop.entry
                function onCountingChanged() {
                    pop.sync();
                }
                function onSinceChanged() {
                    pop.sync();
                }
                function onLeftMsChanged() {
                    pop.sync();
                }
                function onTimeoutMsChanged() {
                    pop.sync();
                }
            }
            Connections {
                target: stack
                function onReduceMotionChanged() {
                    pop.sync();
                }
                function onTimeLeftStyleChanged() {
                    pop.sync();
                }
            }

            NotifCard {
                id: card
                entry: pop.entry
                now: Notifs.now
                cardStyle: stack.cardStyle
                s: stack.s
                timeLeft: pop.share
                timeLeftStyle: stack.timeLeftStyle
                width: stack.cardWidth
                height: implicitHeight
                opacity: ap.o
                scale: ap.s
                transformOrigin: stack.place.from === "top" ? Item.Top : Item.Right
                transform: Translate {
                    x: stack.place.from === "right" ? ap.lift : 0
                    y: stack.place.from === "top" ? -ap.lift : 0
                }
                // Gone with its popup: nothing to click while it leaves.
                enabled: pop.entry?.popupShown ?? false

                onActivated: pop.entry?.hasDefault && pop.entry?.live ? Notifs.invoke(pop.key, "default") : Notifs.hide(pop.key, true)
                onCloseRequested: Notifs.hide(pop.key, true)
                onActionRequested: id => Notifs.invoke(pop.key, id)
                // Only the copy on a monitor that shows it: the others have no window to draw it in.
                onPictureReady: pic => pop.here && Notifs.keepImage(pop.entry, pic)
                onReplyOpened: open => Notifs.setReplying(pop.key, open)
                onReplyRequested: text => Notifs.reply(pop.key, text)
                onMoreRequested: Notifs.openList(stack.screen)

                layer.enabled: DriftSettings.shadow || ap.blur > 0.001
                layer.effect: DriftShadow {
                    driver: ap
                }
            }
        }
    }
}
