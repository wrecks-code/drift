import QtQuick
import Quickshell
import "../../kit"
import "../../kit/qs"
import "../../kit/services/notifications.js" as N
import "../../kit/qs/notify.js" as Notify
import "defaults.js" as D

// Notifications: Drift's own server, in its own process (drift-notifications). Rules have the
// shape the previous shell stored (`drift migrate` copied them over once).
DriftPage {
    id: page
    store: "driftNotifications"
    defaults: D.defaults

    readonly property var times: [{ label: "3 s", value: 3 }, { label: "5 s", value: 5 }, { label: "8 s", value: 8 }, { label: "10 s", value: 10 }, { label: "15 s", value: 15 }, { label: "Until closed", value: 0 }]
    readonly property var rules: Array.isArray(page.v("rules")) ? page.v("rules") : []

    // Do not disturb as the user left it, from the state drift-notifications keeps.
    property bool dnd: false
    readonly property LiveFile state: LiveFile {
        path: Paths.state + "/notifications/state.json"
        onRead: text => {
            try {
                page.dnd = JSON.parse(text).dnd === true;
            } catch (e) {
                page.dnd = false;
            }
        }
        onGone: page.dnd = false
    }

    // The rule being written in "Add a rule".
    property string newField: "appName"
    property string newMatch: "contains"
    property string newAction: "mute"
    property string newPattern: ""

    function setRules(list) {
        page.set("rules", list);
    }
    function addRule() {
        if (newPattern.trim() === "")
            return;
        setRules(rules.concat([{ enabled: true, field: newField, pattern: newPattern.trim(), matchType: newMatch, conditions: [], action: newAction, urgency: "default", bypassDnd: false }]));
        newPattern = "";
        patternField.text = "";
    }

    DriftCard {
        title: "Do not disturb"
        description: "Popups stay away; notifications still go to the list"
        DriftToggleRow {
            objectName: "dndNow"
            width: parent?.width ?? 0
            text: "On now"
            description: "Until you switch it off; also in Quick Settings"
            checked: page.dnd
            onEdited: on => Quickshell.execDetached(["qs", "-c", "notifications", "ipc", "call", "notifications", "setDnd", on])
        }
        DriftSegments { page: page; key: "quietHours"; description: "Do not disturb turns itself on at these times" }
        DriftTimeRow { page: page; key: "quietFrom"; visible: page.v("quietHours") !== "off"; text: "From" }
        DriftTimeRow { page: page; key: "quietTo"; visible: page.v("quietHours") !== "off"; text: "Until"; description: "Switched off inside them, it stays off until they end" }
        DriftToggle { page: page; key: "dndWhileSharing"; description: "Screen casts and recordings turn it on until they end" }
        DriftToggle { page: page; key: "dndAllowCritical"; description: "While do not disturb is on" }
    }

    DriftCard {
        title: "Behaviour"
        description: "Pointing at a popup holds its time"
        DriftSelect { page: page; key: "timeoutNormalSeconds"; description: "Low priority ones stay about two thirds as long"; options: page.times }
        DriftSegments { page: page; key: "timeoutCriticalSeconds"; options: page.times.slice(2) }
        DriftSegments { page: page; key: "overFullscreen"; description: "A game or video in fullscreen: held-back popups wait in the list" }
        DriftToggle { page: page; key: "sound"; description: "With every popup; none while do not disturb holds it back" }
        DriftSystemSounds { visible: page.v("sound"); text: "System sounds"; description: "How loud, also for other programs' alerts" }
        DriftToggle { page: page; key: "quietWhileMedia"; visible: page.v("sound"); description: "No sound while music or a video plays" }
    }

    DriftCard {
        title: "Show on"
        description: "Where popups appear; closing one closes it on every monitor"

        DriftMonitors {
            page: page
            key: "monitors"
        }
        DriftSegments {
            page: page
            key: "position"
            description: "Bottom centre stacks them: the rest opens on hover"
        }
        DriftToggle { page: page; key: "follow"; visible: page.v("position") === "bottom" && !Array.isArray(page.v("monitors")) && page.v("monitors") !== "all"; description: "What is still showing flies over when you change monitor" }
        DriftAction {
            command: Notify.args({ summary: "Notifications work", body: "This is how a popup looks. Hover to keep it, click to close it." })
            iconName: "notifications_active"
            text: "Send a test notification"
            description: "Shows where popups come and how they look"
        }
    }

    DriftCard {
        title: "Look"

        DriftSizeRow { page: page; key: "size" }

        DriftTiles {
            page: page
            key: "cardStyle"
            visible: page.v("position") !== "bottom"
            columns: 3
            previewHeight: 54
            // A sketch of the card: picture, lines of text, the app line on top for "app".
            preview: Component {
                Item {
                    id: sketch
                    readonly property string style: parent.option.value
                    readonly property real pic: style === "compact" ? Ui.iconS : Ui.iconM
                    width: 96
                    height: 44
                    Rectangle {
                        visible: parent.style === "app"
                        width: 30
                        height: 4
                        radius: Ui.pill(height)
                        color: Ui.surfaceVariantText
                    }
                    Rectangle {
                        id: sketchPic
                        y: parent.style === "app" ? 12 : parent.style === "compact" ? 10 : 4
                        width: parent.pic
                        height: width
                        radius: Ui.circle(width)
                        color: Ui.surfaceVariantText
                    }
                    Column {
                        x: sketchPic.width + 8
                        y: sketchPic.y + 1
                        spacing: Ui.spaceXS
                        Rectangle { width: 40; height: 5; radius: Ui.pill(height); color: Ui.surfaceText }
                        Rectangle { width: 64; height: 4; radius: Ui.pill(height); color: Ui.surfaceVariantText }
                        Rectangle { visible: sketch.style !== "compact"; width: 50; height: 4; radius: Ui.pill(height); color: Ui.surfaceVariantText }
                    }
                }
            }
        }
        DriftTiles {
            page: page
            key: "timerStyle"
            description: "How a popup with a time shows what is left of it"
            columns: 5
            previewHeight: 54
            // A card half through its time with the look drawn by the popups' own shader (or the
            // bar at its edge, or nothing), the lines of text over it.
            preview: Component {
                Rectangle {
                    readonly property string how: parent.option.value
                    width: 80
                    height: 44
                    radius: Ui.radiusS
                    color: Ui.surfaceContainerHighest
                    TimeFill {
                        visible: ["water", "light", "tint"].includes(parent.how)
                        anchors.fill: parent
                        kind: parent.how
                        level: 0.55
                        phase: 1.2
                        radius: parent.radius
                        amp: 3 // the edge in miniature
                        body: Ui.outlineVariant
                        rim: Ui.surfaceVariantText
                    }
                    Rectangle {
                        visible: parent.how === "bar"
                        x: parent.radius
                        y: parent.height - height
                        width: (parent.width - 2 * parent.radius) * 0.55
                        height: 2
                        radius: 1
                        color: Ui.surfaceVariantText
                    }
                    Column {
                        x: 9
                        y: 10
                        spacing: Ui.spaceXS
                        Rectangle { width: 36; height: 5; radius: Ui.pill(height); color: Ui.surfaceText }
                        Rectangle { width: 60; height: 4; radius: Ui.pill(height); color: Ui.surfaceVariantText }
                        Rectangle { width: 48; height: 4; radius: Ui.pill(height); color: Ui.surfaceVariantText }
                    }
                }
            }
        }
    }

    DriftCard {
        id: rulesCard
        title: "Rules"
        description: "Per app or text; the first one that fits counts, drag to reorder"

        DriftEmpty {
            visible: page.rules.length === 0
            text: "No rules: every notification pops up and is kept"
        }

        DriftReorderList {
            id: ruleList
            width: parent.width
            model: page.rules
            resets: page.resets
            resetKeys: ["rules"]
            onReordered: indices => page.setRules(indices.map(i => page.rules[i]))

            delegate: DriftReorderRow {
                id: rule
                required property var modelData
                toggle: ruleSwitch
                reorderList: ruleList
                reorderEnabled: page.rules.length > 1
                rowColor: rulesCard.rowColor
                iconName: modelData.enabled === false ? "pause_circle" : "rule"
                text: N.describe(modelData)
                description: modelData.enabled === false ? "Off" : ""

                DriftRemoveButton {
                    anchors.verticalCenter: parent.verticalCenter
                    onConfirmed: page.setRules(page.rules.filter((r, i) => i !== rule.index))
                }
                DriftSwitch {
                    id: ruleSwitch
                    checked: rule.modelData.enabled !== false
                    text: rule.text
                    anchors.verticalCenter: parent.verticalCenter
                    onToggled: on => page.setRules(page.rules.map((r, i) => i === rule.index ? Object.assign({}, r, { enabled: on }) : r))
                }
            }
        }

        DriftRow {
            width: parent?.width ?? 0
            below: DriftField {
                id: patternField
                width: parent.width
                iconName: "search"
                placeholderText: "Add a rule: an app's name, or words to look for"
                onTextEdited: page.newPattern = text
                onAccepted: page.addRule()
            }
        }
        DriftSegmentsRow {
            width: parent?.width ?? 0
            text: "Look in"
            visible: page.newPattern.trim() !== ""
            model: ["App", "Summary", "Text"]
            values: ["appName", "summary", "body"]
            value: page.newField
            onEdited: v => page.newField = v
        }
        DriftSegmentsRow {
            width: parent?.width ?? 0
            text: "Matches by"
            visible: page.newPattern.trim() !== ""
            model: ["Contains", "Is", "Regex"]
            values: ["contains", "exact", "regex"]
            value: page.newMatch
            onEdited: v => page.newMatch = v
        }
        DriftSegmentsRow {
            width: parent?.width ?? 0
            text: "Then"
            visible: page.newPattern.trim() !== ""
            model: ["No popup", "Not kept", "Popup only", "Drop"]
            values: ["mute", "no_history", "popup_only", "ignore"]
            value: page.newAction
            onEdited: v => page.newAction = v
        }
        DriftRow {
            width: parent?.width ?? 0
            visible: page.newPattern.trim() !== ""
            iconName: "add"
            text: "Add: " + N.describe({ field: page.newField, matchType: page.newMatch, pattern: page.newPattern.trim(), action: page.newAction })
            clickable: true
            onClicked: page.addRule()
        }
    }

    DriftCard {
        title: "The list"
        description: "What the bell shows"
        DriftSegments { page: page; key: "historyDays"; description: "The list under the bell: the last 100 at most" }
        DriftToggle { page: page; key: "groupApps"; description: "An app with 3 or more shows its newest with a count" }
        DriftToggle { page: page; key: "keepAfterRestart"; description: "Off: the list starts empty after a log out or a restart" }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false
        DriftSegments {
            page: page
            key: "offset"
            description: "How far the popups sit from the bar or the bottom edge"
        }
        DriftToggle { page: page; key: "appTimeouts"; description: "An app that asks for a time gets it" }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftNotificationBell"; description: "The bell in the bar: dot or number" }
        DriftLink { to: "driftStyle" }
    }
}
