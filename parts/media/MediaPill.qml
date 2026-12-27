import QtQuick
import "../../kit/bar"
import "../../kit/qs"
import "../../kit/motion"
import "media.js" as Med

// drift · Media's pill: an icon and the title. A click on the icon pauses or plays; the rest of the
// pill opens the popout.
DriftReveal {
    id: root

    property var look: ({})
    property var conf: ({})
    property bool expanded: true
    property Players media: null

    shown: media?.shown ?? false
    cfg: look.motion ?? ({})

    Row {
        spacing: root.look.pillGapSM

        FamilyIcon {
            id: icon
            look: root.look
            materialName: root.media.playing ? "pause" : "play_arrow"
            anchors.verticalCenter: parent.verticalCenter

            PlayIcon {
                anchors.fill: parent
                playing: root.media.playing
                litColor: icon.litColor
            }

            // The icon does what the pill is about: pause or play (docs/WIDGETS.md, The contract).
            MouseArea {
                objectName: "playPause"
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                enabled: !!root.media.player && root.media.player.canTogglePlaying
                onClicked: root.media.player.togglePlaying()
            }
        }

        BarDetail {
            look: root.look
            expanded: root.expanded
            visible: present
            anchors.verticalCenter: parent.verticalCenter

            BarText {
                look: root.look
                width: Math.min(implicitWidth, root.conf.titleWidth * root.look.pillScale)
                wrapMode: Text.NoWrap
                text: root.media.player ? Med.line(root.media.player.trackTitle, root.media.player.identity) : ""
            }
        }
    }
}
