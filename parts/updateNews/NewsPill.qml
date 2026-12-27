import QtQuick
import "../../kit/motion"
import "../../kit/bar"
import "news.js" as N

// drift · Update News, drawn: the pill content of the bar widget. One sign, the most pressing thing
// there is: a restart, a step by hand, or a box with the number of updates; the popout has the rest.
// Host-free: settings as `conf`, the data as `news` (News.qml), the host's look as `look`
// (kit/qs/look.js).
DriftReveal {
    id: root

    property var conf: ({})
    property var look: ({})
    property News news: null

    readonly property string wanted: N.sign(news?.rebootPending ?? false, news?.attention.length ?? 0, news?.count ?? 0)
    // Keeps the last sign while the pill leaves.
    property string sign: "box"
    onWantedChanged: if (wanted !== "")
        sign = wanted

    shown: news?.hasNews ?? false
    cfg: look.motion

    Item {
        implicitWidth: pillRow.implicitWidth
        implicitHeight: pillRow.implicitHeight

        Row {
            id: pillRow
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: root.look.pillGapSM

            // Also while there is no news (the pill is hidden then): a Row in a hidden slot does
            // not measure again when a child turns visible, so an empty one would keep the pill at
            // 0 px for good.
            FamilyIcon {
                id: newsIcon
                look: root.look
                materialName: ({ restart: "restart_alt", attention: "warning", box: "inventory_2" })[root.sign]
                tone: root.sign === "attention" ? "attention" : "normal"
                anchors.verticalCenter: parent.verticalCenter

                NewsIcon {
                    anchors.fill: parent
                    kind: root.sign
                    litColor: newsIcon.litColor
                }
            }

            // The count comes and goes with the motion.
            DriftReveal {
                shown: root.conf.showCount === true && root.sign === "box" && (root.news?.count ?? 0) > 0
                cfg: root.look.motion
                anchors.verticalCenter: parent.verticalCenter
                BarText {
                    look: root.look
                    text: root.news?.count ?? 0
                }
            }
        }
    }
}
