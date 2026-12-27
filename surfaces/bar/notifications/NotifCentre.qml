import QtQuick
import "../kit/qs"
import "../kit/motion"
import "../kit/motion/motion.js" as M
import "../kit"
import "../parts/notifications"
import qs

// The list under the bell (and Super+N): every notification newest first, as
// drift-notifications keeps them (NotifLink). A click runs a card's default action, its buttons
// the app's ones, Reply opens a field (Enter sends); the cross takes it out of the list, Clear all
// empties it and closes it. An app's notifications are one card with a count that opens the rest
//. Opening the list marks everything in it read.
// While a shared screen holds new ones back, a line on top says so and lets them through.
PopoutColumn {
    id: centre

    property var strip: null
    readonly property alias list: view
    // The rows' move up after a close, for the notify suite.
    readonly property alias rowsUp: rowsUp

    // How many cards the list is as tall as: Notification Bell's `listShown`, handed in by whoever
    // opens the list (the bell, or Super+N without one); defaults.js has the default.
    required property int shownAtOnce

    width: parent?.width ?? Sizes.popoutWide

    // The rows there when the list opens are in place; one that arrives while it is open grows in
    //. Keyed, not by when a row is made: the list makes rows lazily as it scrolls.
    property var known: ({})
    property bool ready: false
    Component.onCompleted: {
        const k = {};
        for (let i = 0; i < NotifLink.shown.count; i++)
            k[NotifLink.shown.get(i).key] = true;
        known = k;
        Qt.callLater(() => centre.ready = true);
        NotifLink.markAllRead();
        NotifLink.listOpened();
    }
    Component.onDestruction: NotifLink.listClosed()
    // What comes in while the list is open is seen too.
    Connections {
        target: NotifLink
        function onUnreadChanged() {
            if (NotifLink.unread > 0)
                Qt.callLater(NotifLink.markAllRead);
        }
        function onClearedAll() {
            centre.strip?.closePopout();
        }
    }

    function act(key, id) {
        NotifLink.invoke(key, id);
        strip?.closePopout();
    }

    Row {
        visible: NotifLink.sharing
        width: parent.width
        spacing: Sizes.spaceS

        MaterialIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: "screen_share"
            size: Sizes.iconM
            color: Colours.textSecondary
        }
        Text {
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - Sizes.iconM - anyway.width - 2 * parent.spacing
            text: "Held back while the screen is shared"
            wrapMode: Text.WordWrap
            color: Colours.textSecondary
            font.family: DriftSettings.font
            font.pixelSize: Sizes.textS
        }
        PillButton {
            id: anyway
            anchors.verticalCenter: parent.verticalCenter
            text: "Show notifications anyway"
            textSize: Sizes.textS
            onClicked: NotifLink.showAnyway()
        }
    }

    // The list and, while it is empty, the empty state, in one item: the first notification grows
    // in while the empty state folds away, so the card's height moves from one to the other with no
    // step (no column spacing between them that would come and go).
    Item {
        width: parent.width
        height: listBox.height + empty.height

        // The list: as tall as `shownAtOnce` cards, then it scrolls inside the popout (shared scrollbar);
        // the header with Clear all stays where it is.
        Item {
            id: listBox
            width: parent.width
            height: view.count > 0 ? view.height : 0
            visible: view.count > 0

            ListView {
                id: view
                // Room for the scroll bar when cards lie beyond the first `shownAtOnce` (`beyond`, set
                // by measure()), not by the bar's own `needed`: that reads the content height, which
                // the width changes (cards wrap) and the rows' moves pass through.
                width: parent.width - (beyond ? bar.width + Sizes.spaceXS : 0)
                height: limitH > 0 ? Math.min(contentHeight, limitH) : contentHeight
                clip: true
                interactive: contentHeight > height + 0.5
                boundsBehavior: Flickable.StopAtBounds
                // The rows carry the gap above them themselves (a folded row has none).
                spacing: 0
                readonly property real gap: Sizes.spaceS
                // Grouped by app unless the setting is off.
                model: NotifLink.shown

                // The height of the first `shownAtOnce` cards and the gaps between them (folded rows
                // count with their height, none once folded, but not as a card); 0 until they exist.
                // They are the ones the list creates first, so they are there to measure.
                property real limitH: 0
                property bool beyond: false
                function measure() {
                    let h = 0;
                    let n = 0;
                    let i = 0;
                    for (; i < count && n < centre.shownAtOnce; i++) {
                        const it = itemAtIndex(i);
                        if (!it)
                            return;
                        h += it.height;
                        if (!it.folded)
                            n++;
                    }
                    limitH = Math.round(h);
                    let more = false;
                    for (; i < count && !more; i++)
                        more = !(itemAtIndex(i)?.folded ?? false);
                    beyond = more;
                }
                onContentHeightChanged: Qt.callLater(measure)
                onCountChanged: Qt.callLater(measure)
                Connections {
                    target: centre
                    function onShownAtOnceChanged() {
                        Qt.callLater(view.measure);
                    }
                }

                // A row: the gap above its card (none on top), the card, and under a closed group's
                // newest the edge of a stack. A group's others open and
                // close by the row's own height, between none and the card's, on one timeline: the
                // list and the popout around it follow it frame by frame, nothing is laid out twice
                // and nothing jumps.
                delegate: Item {
                    id: row

                    required property string key
                    required property int index
                    // The last one seen is held while the row leaves: NotifLink has let go of it by then.
                    readonly property NotifEntry entry: NotifLink.entry(key) ?? held
                    property NotifEntry held: null
                    onEntryChanged: if (entry)
                        held = entry
                    readonly property alias card: card
                    readonly property bool folded: entry?.groupFolded ?? false
                    readonly property real gap: index > 0 ? view.gap : 0
                    property real share: folded ? 0 : 1
                    // 0 .. 1 while a new notification grows in: 1 for a row the list had when
                    // it opened, or that came before and is made again by scrolling.
                    property real arrive: 1
                    // The card itself comes in Drift's motion: scale and opacity from an
                    // Appear; the height stays on the move duration above (one timeline).
                    property bool arrived: true
                    Appear {
                        id: arriveMotion
                        shown: row.arrived
                        cfg: Config.motion
                    }
                    Timer {
                        id: arriveSoon
                        interval: 1
                        onTriggered: row.arrived = true
                    }
                    Component.onCompleted: {
                        if (!centre.ready || centre.known[key])
                            return;
                        centre.known[key] = true;
                        arrived = false;
                        arriveSoon.start();
                        if (M.reduced(Config.motion))
                            return;
                        arrive = 0;
                        arriving.start();
                    }
                    NumberAnimation {
                        id: arriving
                        target: row
                        property: "arrive"
                        to: 1
                        duration: M.moveMs(Config.motion)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: M.sizeCurve(Config.motion)
                    }
                    // A closed group: the edge of a stack under its newest card, gone while open.
                    property real edgeShare: (entry?.groupMore ?? 0) > 0 && !(entry?.groupOpen ?? false) ? 1 : 0
                    readonly property real edgeH: Sizes.spaceXS

                    Behavior on share {
                        enabled: !M.reduced(Config.motion)
                        NumberAnimation {
                            duration: M.moveMs(Config.motion)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: M.sizeCurve(Config.motion)
                        }
                    }
                    Behavior on edgeShare {
                        enabled: !M.reduced(Config.motion)
                        NumberAnimation {
                            duration: M.moveMs(Config.motion)
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: M.sizeCurve(Config.motion)
                        }
                    }

                    width: view.width
                    // 1 .. 0 while a closed row leaves: it gives its room back by its own height,
                    // so the rows below move up with it and never over it.
                    property real stay: 1
                    ListView.onRemove: leaving.start()
                    SequentialAnimation {
                        id: leaving
                        PropertyAction {
                            target: row
                            property: "ListView.delayRemove"
                            value: true
                        }
                        NumberAnimation {
                            target: row
                            property: "stay"
                            to: 0
                            duration: rowsUp.duration
                            easing: rowsUp.easing
                        }
                        PropertyAction {
                            target: row
                            property: "ListView.delayRemove"
                            value: false
                        }
                    }

                    height: Math.round((card.implicitHeight + gap + edgeH * edgeShare) * share * arrive * stay)
                    visible: share > 0 && stay > 0
                    clip: share < 1 || arrive < 1 || stay < 1
                    onHeightChanged: Qt.callLater(view.measure)

                    // Only the part below the card: the card's fill is see-through.
                    Item {
                        objectName: "notificationStackEdge"
                        visible: row.edgeShare > 0
                        x: Sizes.spaceS
                        y: row.gap + card.implicitHeight
                        width: parent.width - 2 * x
                        height: row.edgeH * row.edgeShare
                        clip: true

                        Rectangle {
                            y: -radius
                            width: parent.width
                            height: parent.height + radius
                            radius: Sizes.radiusM
                            color: Colours.card
                            opacity: 0.7 // colour-exempt: the stacked card behind, fainter than the front one
                        }
                    }

                    NotifCard {
                        id: card
                        y: row.gap
                        entry: row.entry
                        inList: true
                        now: NotifLink.now
                        cardStyle: NotifLink.conf.cardStyle
                        width: parent.width
                        height: implicitHeight
                        opacity: row.share * row.stay * arriveMotion.o
                        scale: arriveMotion.s
                        onActivated: if (row.entry?.hasDefault && row.entry.live)
                            centre.act(row.key, "default")
                        onCloseRequested: NotifLink.remove(row.key)
                        onActionRequested: id => centre.act(row.key, id)
                        onReplyRequested: text => NotifLink.reply(row.key, text)
                        onGroupToggled: NotifLink.toggleGroup(row.entry?.appName ?? "")
                    }
                }
            }
            // Rows below a closed one move up as it gives back its room (`stay`), on the move
            // duration: none with "Reduce motion" and never past their place. Not the list's
            // displaced Transition: that sends a row to where it was at the close and missed the
            // group's next card growing in there, so the row lay over it.
            NumberAnimation {
                id: rowsUp
                duration: M.moveMs(Config.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.sizeCurve(Config.motion)
            }
            DriftScrollBar {
                id: bar
                flickable: view
                slim: true
                anchors.right: parent.right
                height: view.height
            }
        }

        // drift-notifications not running (or restarting): its list comes back with it (NotifLink).
        Fold {
            id: empty
            y: listBox.height
            width: parent.width
            open: view.count === 0
            cfg: Config.motion

            EmptyState {
                objectName: "notificationsEmpty"
                width: parent.width
                topPadding: Sizes.spaceS
                bottomPadding: Sizes.spaceS
                iconName: NotifLink.connected ? "notifications" : "notification_important"
                text: NotifLink.connected ? "No notifications" : "Notifications are not running"
            }
        }
    }
}
