import QtQuick
import QtQuick.Effects
import "../../kit/qs"
import "../../kit/launch"
import "../../kit/services/notifications.js" as N
import "../../kit/bar/units.js" as Units

// One notification drawn, in the style drift · Notifications picked (`cardStyle`):
//   "app"      a quiet app line on top (icon, name, age), then picture, summary, text
//   "message"  picture with the app as a badge, summary and age on one line, text below
//   "compact"  small picture, summary, two lines of text, no app and no age
//   "stack"    (popups at "Bottom centre" only) a large picture or app icon, summary and text beside
//              it, no app, no age and no cross (NotifDeck's), the buttons across the card, as wide
//              as what it says (`naturalWidth`)
// Progress and the app's buttons follow. Every size is multiplied by `s` (the popups' scale).
// The same card in a popup (the Drift panel) and in the list under the bell (`inList`: flatter,
// a dot while unread, the cross always there). Critical ones have an outline and a "!": never
// colour alone. A popup with a timeout shows its time left (`timeLeft`, the share left; -1 shows
// none) the way `timeLeftStyle` says: "water", "light" and "tint" fill the whole card and drain to
// the left (TimeFill.qml), "bar" is a thin line on its bottom edge, "off" shows nothing.
// Host-free: drawn by drift-notifications (popups) and the Drift bar (the list).
Item {
    id: card

    property NotifEntry entry: null
    property bool inList: false
    property string cardStyle: "app"
    property real s: 1
    // The time ages are counted to (the host ticks it).
    property real now: Date.now()
    // The share of the popup's time left, 0..1; -1: no bar (the list, a popup that stays).
    property real timeLeft: -1
    // drift · Notifications "Time left as": "water", "light", "tint", "bar" or "off".
    property string timeLeftStyle: "water"
    // Water's wave rolls on its own clock while it shows (TimeFill); still with "Reduce motion".
    readonly property bool waveRolls: timeFill.item?.rolling ?? false
    readonly property bool counts: timeLeft >= 0 && !inList
    readonly property real radius: (inList || compact ? Sizes.radiusM : Sizes.radiusL) * s
    readonly property bool hovered: hover.hovered
    readonly property string appName: AppLookup.shownName(entry?.appName)
    readonly property bool critical: entry?.urgency === 2
    readonly property bool appLine: cardStyle === "app"
    readonly property bool compact: cardStyle === "compact"
    readonly property bool stacked: cardStyle === "stack"
    readonly property bool hasPic: pic.status === Image.Ready && (entry?.image ?? "") !== ""
    readonly property bool hasIcon: (entry?.appIcon ?? "") !== ""
    readonly property real pad: (compact ? Sizes.spaceM : Sizes.spaceL) * s
    readonly property bool unread: inList && !(entry?.read ?? true)
    readonly property bool showClose: inList || hovered
    readonly property string age: N.age(entry?.time ?? 0, card.now, DriftSettings.timeLook)

    signal activated
    signal closeRequested
    signal actionRequested(string id)
    // The picture is drawn: the host may keep it (raw picture data lives only as long as the
    // notification).
    signal pictureReady(Item pic)
    // The reply field: opened or closed (a popup takes the keyboard while it is open), and
    // the text to send.
    signal replyOpened(bool open)
    signal replyRequested(string text)
    // Grouped by app: in the list the count opens or closes the app's group; on a popup it
    // opens the list.
    signal groupToggled
    signal moreRequested

    property bool replying: false
    // The buttons. A popup that leaves keeps the ones it had: the app is gone by then, and the card
    // would shrink on its way out.
    readonly property bool mayReply: (entry?.canReply ?? false) && (entry?.live ?? false)
    readonly property var liveActions: entry?.actions ?? []
    property bool canReply: false
    property var actions: []
    function takeButtons() {
        if (!inList && entry && !entry.popupShown)
            return;
        canReply = mayReply;
        actions = liveActions;
    }
    onMayReplyChanged: Qt.callLater(takeButtons)
    onLiveActionsChanged: Qt.callLater(takeButtons)
    Component.onCompleted: {
        canReply = mayReply;
        actions = liveActions;
    }
    onCanReplyChanged: if (!canReply)
        closeReply()
    function openReply() {
        if (!canReply)
            return;
        replying = true;
        replyOpened(true);
        Qt.callLater(() => replyField.input.forceActiveFocus());
    }
    function closeReply() {
        if (!replying)
            return;
        replying = false;
        replyField.text = "";
        replyOpened(false);
    }
    function sendReply() {
        const t = replyField.text.trim();
        if (t === "")
            return;
        replyRequested(t);
        replying = false;
        replyField.text = "";
    }
    // "3 more", "Show less".
    readonly property int more: inList ? (entry?.groupMore ?? 0) : (entry?.popupMore ?? 0)
    readonly property string moreText: more <= 0 ? "" : inList && (entry?.groupOpen ?? false) ? "Show less" : more + " more"

    // The "N more" line under everything else, and the height of the picture and the text above it.
    readonly property real footer: moreButton.visible ? moreButton.height + Sizes.spaceM * s : 0
    readonly property real contentHeight: Math.max(body.implicitHeight + (stacked ? body.y - pad : 0), lead.visible ? lead.height : 0)
    // "stack": the summary, text and progress, what stands beside the picture.
    readonly property real wordsHeight: titleRow.height + (words.visible ? words.height + body.spacing : 0) + (meter.visible ? meter.height + body.spacing : 0)
    readonly property real leadGap: (stacked ? Sizes.spaceL : Sizes.spaceM) * s

    // "stack": the width its words need, at most `widest`; text too long for one line shares
    // itself out over its lines instead of leaving a word alone on the last.
    function naturalWidth(widest) {
        const around = 2 * pad + lead.width + leadGap;
        const room = widest - around;
        // A tenth more than an even share: words don't break evenly.
        const share = w => w <= room ? w : Math.min(room, w / Math.ceil(w / room) * 1.12);
        const buttonsWide = buttonRow.n > 0 ? buttonRow.n * buttonRow.needs + (buttonRow.n - 1) * buttonRow.spacing + 2 * pad : 0;
        return Math.min(widest, Math.max(around + Math.max(share(titleSize.implicitWidth), share(wordsSize.implicitWidth), meter.visible ? 4 * lead.width : 0) + 1, buttonsWide, replying ? Sizes.popoutNormal * s : 0));
    }
    Text {
        id: titleSize
        visible: false
        text: title.text
        textFormat: Text.PlainText
        font: title.font
    }
    Text {
        id: wordsSize
        visible: false
        text: words.text
        textFormat: Text.StyledText
        font: words.font
    }

    implicitHeight: contentHeight + 2 * pad + (appLine ? header.height + Sizes.spaceM * s : 0) + footer

    Rectangle {
        anchors.fill: parent
        radius: card.radius
        color: card.inList ? Colours.fill(false, false, card.hovered, true) : Colours.panel
        border.width: card.critical ? Math.max(1.5, 2 * card.s) : 0
        border.color: Colours.text
    }

    // The time left across the card, under everything else (only built while a popup counts with
    // one of the fills).
    Loader {
        id: timeFill
        anchors.fill: parent
        active: card.counts && ["water", "light", "tint"].includes(card.timeLeftStyle)
        sourceComponent: TimeFill {
            kind: card.timeLeftStyle
            level: card.timeLeft
            radius: card.radius
            amp: Sizes.spaceSM * card.s
        }
    }

    // The time left as a bar: 2 px on the straight part of the bottom edge, the text colour faint,
    // running out towards the left. No numbers: a hint, not a countdown.
    Rectangle {
        visible: card.counts && card.timeLeftStyle === "bar"
        x: card.radius
        y: card.height - height
        width: Math.max(0, card.width - 2 * card.radius) * Math.max(0, Math.min(1, card.timeLeft))
        height: 2
        radius: 1
        color: Colours.outlineVariant
    }

    HoverHandler {
        id: hover
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: card.entry?.hasDefault && card.entry?.live ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: mouse => mouse.button === Qt.RightButton ? card.closeRequested() : card.activated()
    }

    component Dim: Text {
        color: Colours.textSecondary
        font.family: DriftSettings.font
        font.pixelSize: Sizes.textXS * card.s
        font.features: { "tnum": 1 }
        textFormat: Text.PlainText
    }

    // The age at the top right. On a popup the cross takes its place on hover; in the list (the
    // history, where the time matters) the cross is always there and the age stays before it.
    component Corner: Item {
        property bool withAge: true
        readonly property bool ageShown: withAge && (card.inList || !card.showClose)
        readonly property real gap: Sizes.spaceS * card.s
        width: (card.showClose ? close.width : 0) + (ageShown ? ageText.implicitWidth : 0) + (card.showClose && ageShown ? gap : 0)
        height: 20 * card.s
        Dim {
            id: ageText
            objectName: "notificationAge"
            anchors.right: card.showClose ? close.left : parent.right
            anchors.rightMargin: card.showClose ? parent.gap : 0
            anchors.verticalCenter: parent.verticalCenter
            visible: parent.ageShown
            text: card.age
        }
        Rectangle {
            id: close
            objectName: "notificationClose"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: card.showClose
            width: 24 * card.s
            height: width
            radius: Sizes.circle(width)
            color: Colours.fill(false, false, closeHover.hovered)
            MaterialIcon {
                anchors.centerIn: parent
                name: "close"
                size: Sizes.iconM * card.s
                color: Colours.textSecondary
            }
            HoverHandler {
                id: closeHover
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                onTapped: card.closeRequested()
            }
        }
    }

    // The app's own icon, else a bell.
    component AppIcon: Item {
        Image {
            id: ai
            anchors.fill: parent
            visible: status === Image.Ready
            source: card.entry?.appIcon ?? ""
            sourceSize: Qt.size(parent.width * 2, parent.height * 2)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
        }
        MaterialIcon {
            anchors.centerIn: parent
            visible: !ai.visible
            name: "notifications"
            size: parent.width * 0.8 // size-exempt: in proportion to the app icon's tile
            color: Colours.textSecondary
        }
    }

    // "app": the app line.
    Item {
        id: header
        visible: card.appLine
        x: card.pad
        y: card.pad - 2 * card.s
        width: card.width - 2 * card.pad
        height: 20 * card.s

        Row {
            width: parent.width - hc.width - 8 * card.s
            spacing: Sizes.spaceS * card.s
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
                visible: card.unread
                width: 8 * card.s
                height: width
                radius: Sizes.circle(width)
                color: Colours.text
                anchors.verticalCenter: parent.verticalCenter
            }
            MaterialIcon {
                visible: card.critical
                name: "priority_high"
                size: Sizes.iconS * card.s
                anchors.verticalCenter: parent.verticalCenter
            }
            AppIcon {
                visible: !card.critical
                width: 16 * card.s
                height: width
                anchors.verticalCenter: parent.verticalCenter
            }
            Dim {
                width: Math.min(implicitWidth, parent.width - 40 * card.s)
                text: (card.critical ? "Urgent · " : "") + (card.appName || "Notification")
                color: card.critical ? Colours.text : Colours.textSecondary
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                anchors.verticalCenter: parent.verticalCenter
            }
        }
        Corner {
            id: hc
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    // The picture the notification carries (round when square, like a chat avatar), else in
    // "message" and "compact" the app's icon, or a "!" for a critical one.
    Item {
        id: lead
        visible: !card.appLine || card.hasPic
        x: card.pad
        y: card.stacked ? card.pad + Math.max(0, (card.wordsHeight - height) / 2) : card.appLine ? header.y + header.height + 12 * card.s : card.compact ? card.pad + (card.contentHeight - height) / 2 : card.pad
        width: (card.compact ? 34 : card.appLine ? 42 : 44) * card.s
        height: width

        Image {
            id: pic
            anchors.fill: parent
            visible: card.hasPic
            source: card.entry?.image ?? ""
            sourceSize: Qt.size(160, 0)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
            layer.enabled: true
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: mask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }
            onStatusChanged: if (status === Image.Ready)
                card.pictureReady(pic)
        }
        Rectangle {
            id: mask
            anchors.fill: parent
            readonly property real ratio: pic.implicitHeight > 0 ? pic.implicitWidth / pic.implicitHeight : 1
            radius: ratio > 0.9 && ratio < 1.1 ? Sizes.circle(width) : Sizes.radiusS * card.s // size-exempt: the bounds of a square picture's aspect ratio, not sizes
            visible: false
            layer.enabled: true
        }
        Rectangle {
            anchors.fill: parent
            visible: !card.hasPic && card.critical
            radius: Sizes.circle(width)
            color: Colours.text
            MaterialIcon {
                anchors.centerIn: parent
                name: "priority_high"
                size: parent.width * 0.55 // size-exempt: in proportion to the app icon's tile
                color: Colours.surface
            }
        }
        AppIcon {
            anchors.fill: parent
            visible: !card.hasPic && !card.critical
        }
        // "message": the app (or the "!") as a badge on the picture.
        Rectangle {
            visible: card.cardStyle === "message" && card.hasPic && (card.hasIcon || card.critical)
            width: 20 * card.s
            height: width
            radius: Sizes.circle(width)
            x: parent.width - 15 * card.s
            y: parent.height - 15 * card.s
            color: card.critical ? Colours.text : Colours.surface
            AppIcon {
                visible: !card.critical
                anchors.centerIn: parent
                width: 16 * card.s
                height: width
            }
            MaterialIcon {
                visible: card.critical
                anchors.centerIn: parent
                name: "priority_high"
                size: Sizes.iconS * card.s
                color: Colours.surface
            }
        }
    }

    Column {
        id: body
        x: lead.visible ? lead.x + lead.width + card.leadGap : card.pad
        y: card.stacked ? card.pad + Math.max(0, (lead.height - card.wordsHeight) / 2) : card.appLine ? lead.y : card.compact ? card.pad + (card.contentHeight - height) / 2 : card.pad
        width: card.width - x - card.pad
        spacing: Sizes.spaceXXS * card.s

        // Summary; the age (or the cross) on its line unless the app line has it.
        Item {
            id: titleRow
            width: parent.width
            height: Math.max(title.height, bc.visible ? bc.height : 0)

            Rectangle {
                id: dot
                visible: card.unread && !card.appLine
                width: 8 * card.s
                height: width
                radius: Sizes.circle(width)
                color: Colours.text
                anchors.verticalCenter: title.verticalCenter
            }
            Text {
                id: title
                x: dot.visible ? dot.width + 6 * card.s : 0
                width: parent.width - x - (bc.visible ? bc.width + 8 * card.s : 0)
                text: card.entry?.summary || card.appName || "Notification"
                color: Colours.text
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font.family: DriftSettings.font
                font.pixelSize: (card.stacked ? Sizes.textM : Sizes.textS) * card.s
                font.weight: card.inList && !card.unread ? Font.DemiBold : Font.Bold
            }
            Corner {
                id: bc
                visible: !card.appLine && !card.stacked && (card.showClose || !card.compact)
                withAge: !card.compact
                anchors.right: parent.right
                y: (Math.min(title.height, title.font.pixelSize * 1.4) - height) / 2
            }
        }

        Text {
            id: words
            width: parent.width
            visible: text !== ""
            // b, i, u and http(s)/mailto links only: StyledText would load any <img>.
            text: N.markup(card.entry?.body ?? "")
            color: Colours.textSecondary
            linkColor: Colours.text
            wrapMode: Text.Wrap
            maximumLineCount: card.compact ? 2 : 3
            elide: Text.ElideRight
            textFormat: Text.StyledText
            lineHeight: 1.1
            font.family: DriftSettings.font
            font.pixelSize: (card.compact ? Sizes.textXS : Sizes.textS) * card.s
            // Only http(s) and mailto, in a scope of its own (Launch.app), never from this cgroup.
            onLinkActivated: link => {
                const url = N.safeLink(link);
                if (url !== "")
                    Launch.app(["xdg-open", url], "link");
            }
            HoverHandler {
                enabled: parent.hoveredLink !== ""
                cursorShape: Qt.PointingHandCursor
            }
        }

        // Progress: a thin meter and the number.
        Item {
            id: meter
            visible: (card.entry?.progress ?? -1) >= 0
            width: parent.width
            height: Math.max(pct.implicitHeight, 4 * card.s) + 8 * card.s

            Item {
                width: parent.width - (pct.visible ? pct.width + 12 * card.s : 0)
                height: 4 * card.s
                anchors.bottom: parent.bottom
                anchors.bottomMargin: (pct.implicitHeight - height) / 2

                Rectangle {
                    anchors.fill: parent
                    radius: Sizes.pill(height)
                    color: Colours.outlineVariant
                }
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(100, card.entry?.progress ?? 0)) / 100
                    height: parent.height
                    radius: Sizes.pill(height)
                    color: Colours.text
                }
            }
            Dim {
                id: pct
                visible: !card.compact
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                text: Units.percent(card.entry?.progress ?? 0)
            }
        }

        // The app's buttons, Reply first when the app offers it: sharing one line while
        // every label fits its share, else one under the other at the full width.
        Flow {
            id: buttonRow
            readonly property int n: buttons.count + (card.canReply ? 1 : 0)
            readonly property real needs: Array.from(children).reduce((m, b) => b.visible && b.fits !== undefined ? Math.max(m, b.fits) : m, 0)
            readonly property int perLine: n > 1 && needs > (width - (n - 1) * spacing) / n ? 1 : Math.max(1, n)
            readonly property real each: (width - (perLine - 1) * spacing) / perLine
            visible: n > 0 && !card.replying
            x: card.stacked ? card.pad - body.x : 0
            width: card.stacked ? card.width - 2 * card.pad : parent.width
            spacing: Sizes.spaceS * card.s
            topPadding: (card.stacked ? Sizes.spaceM : Sizes.spaceS) * card.s

            PillButton {
                id: replyButton
                objectName: "notificationReply"
                visible: card.canReply
                text: "Reply"
                iconName: "reply"
                textSize: Sizes.textS * card.s
                zoom: card.s
                width: buttonRow.each
                onClicked: card.openReply()
            }
            // model-exempt: the actions of one notification, fixed for it
            Repeater {
                id: buttons
                model: N.buttons(card.actions).slice(0, card.canReply ? 2 : 3)

                PillButton {
                    required property var modelData
                    text: modelData.text
                    textSize: Sizes.textS * card.s
                    zoom: card.s
                    width: buttonRow.each
                    onClicked: card.actionRequested(modelData.id)
                }
            }
        }

        // The reply field: Enter sends, Escape leaves it and keeps the notification.
        Item {
            visible: card.replying
            x: card.stacked ? card.pad - body.x : 0
            width: card.stacked ? card.width - 2 * card.pad : parent.width
            height: replyField.height + Sizes.spaceS * card.s

            DriftInput {
                id: replyField
                objectName: "notificationReplyField"
                y: Sizes.spaceS * card.s
                width: parent.width
                tall: 38 * card.s
                textSize: Sizes.textS * card.s
                placeholderText: card.entry?.replyHint || "Reply"
                accessibleName: "Reply to " + (card.appName || "the notification")
                onAccepted: card.sendReply()
                onKeyPressed: e => {
                    if (e.key === Qt.Key_Escape) {
                        card.closeReply();
                        e.accepted = true;
                    }
                }
            }
        }
    }

    // Grouped by app: how many more of the app's there are. Its own line at the bottom left,
    // at the card's content edge under the picture and the text, so it sits in the same place on
    // every card, with or without a picture or buttons.
    PillButton {
        id: moreButton
        objectName: "notificationMore"
        visible: card.moreText !== ""
        x: card.pad
        y: card.height - card.pad - height
        text: card.moreText
        iconName: card.inList && (card.entry?.groupOpen ?? false) ? "expand_less" : "expand_more"
        iconAfter: true
        textSize: Sizes.textXS * card.s
        size: "s"
        zoom: card.s
        onClicked: card.inList ? card.groupToggled() : card.moreRequested()
    }
}
