import QtQuick
import "../../kit/bar"
import "../../kit/qs"
import "news.js" as N

// drift · Update News's popout content, one short card each, the most pressing first: a restart that
// is due, what needs the user, the system's pending updates, the news since it was last open.
// Host-free: settings as `conf`, the data as `news` (News.qml), the host's look as `look`.
PopoutColumn {
    id: popout

    property var conf: ({})
    property var look: ({})
    property News news: null
    // "Update in terminal": the widget runs it.
    signal updateRequested

    // When the news was last open, as this popout opened: marking it as seen takes nothing away.
    property real since: 0
    Component.onCompleted: since = news?.lastSeen ?? 0

    readonly property var fresh: N.fresh(news?.news, since)
    readonly property int pending: news?.systemPending ?? 0
    // Nothing to restart, update, do or read.
    readonly property bool empty: !(news?.rebootPending ?? false) && pending === 0 && (news?.attention.length ?? 0) === 0 && fresh.length === 0

    // A notice on a card: a PopoutRow, its drawing in front, or the app's own icon.
    component Notice: PopoutRow {
        id: notice
        property string kind: "box"
        property string appIcon: ""
        clickable: false
        pad: Sizes.spaceM
        color: Colours.card
        leadingSize: Sizes.iconM
        leading: Component {
            Item {
                AppIcon {
                    visible: notice.appIcon !== ""
                    anchors.centerIn: parent
                    size: parent.width
                    source: notice.appIcon
                    name: notice.text
                }
                NewsIcon {
                    visible: notice.appIcon === ""
                    anchors.fill: parent
                    kind: notice.kind
                    litColor: Colours.text
                }
            }
        }
    }

    Column {
        width: parent.width
        spacing: Sizes.spaceS
        visible: !popout.empty

        Notice {
            visible: popout.news?.rebootPending ?? false
            kind: "restart"
            text: "Restart recommended"
            description: popout.news?.rebootReason ?? ""
        }

        // Keyed: Refresh fades a notice in or out.
        KeyedColumn {
            width: parent.width
            gap: Sizes.spaceS
            source: popout.news?.attention ?? []
            key: a => a.text

            delegate: Component {
                Notice {
                    required property var modelData
                    kind: "attention"
                    text: modelData.title || modelData.text
                    textLines: 2
                }
            }
        }

        // The system's pending updates (drift-sysupdates), on every machine.
        Notice {
            visible: popout.pending > 0
            text: N.systemTitle(popout.pending)
            description: N.systemLine(popout.news?.system)
        }

        KeyedColumn {
            width: parent.width
            gap: Sizes.spaceS
            source: popout.fresh
            key: n => n.app + "|" + (n.version ?? "") + "|" + n.time

            // The step to take where there is one, else what is new.
            delegate: Component {
                Notice {
                    required property var modelData
                    appIcon: modelData.icon ? IconFiles.path(modelData.icon) : ""
                    text: modelData.app + (modelData.version ? " " + modelData.version : "")
                    description: modelData.tryIt || modelData.text
                    descriptionLines: 2
                }
            }
        }
    }

    EmptyState {
        visible: popout.empty
        width: parent.width
        iconName: "campaign"
        text: "No news"
    }

    PopoutFooter {
        visible: popout.pending > 0
        PillButton {
            text: "Update in terminal"
            onClicked: popout.updateRequested()
        }
    }
}
