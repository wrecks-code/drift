import QtQuick
import "../../kit/qs"
import "voicecall.js" as V

// drift · Voice Call's popout, in the shape of the volume icon's (DropRows): on top the user with
// the channel's name and their own buttons, under it everybody else, each pill how loud they are
// here. The ring says who talks, the mark on the picture who is silent; a click on the picture
// silences somebody for the user alone. Host-free: the call comes in as `discord`.
DropRows {
    id: popout

    property var discord: null
    readonly property var call: discord?.call ?? null
    readonly property var me: V.people(call).find(m => m.me) ?? null

    source: V.people(call).filter(m => !m.me)
    key: m => m.id
    rounds: call ? 3 : 0

    Item {
        id: head
        x: Sizes.spaceL
        width: popout.headW - 2 * Sizes.spaceL
        height: popout.pillH
        opacity: popout.headInk

        Item {
            id: picture
            width: Sizes.iconXL
            height: Sizes.iconXL
            anchors.verticalCenter: parent.verticalCenter

            Face {
                visible: popout.me !== null
                anchors.centerIn: parent
                size: Sizes.controlM
                person: popout.me ?? ({})
            }
            MaterialIcon {
                visible: popout.me === null
                anchors.centerIn: parent
                name: "headset_off"
                size: Sizes.iconL
            }
        }
        PopoutText {
            objectName: "channel"
            role: "body"
            anchors.left: picture.right
            anchors.leftMargin: Sizes.spaceM
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            font.pixelSize: Sizes.textS
            font.weight: Font.Medium
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            text: popout.call ? popout.call.name || "Call" : popout.discord?.connected ? "Not in a call" : "Discord is not connected"
        }
    }

    component Round: IconButton {
        property int place: 0
        x: popout.roundX(place) - width / 2
        y: (popout.pillH - height) / 2
        visible: popout.call !== null
        size: "l"
        opacity: popout.headInk
        tipAlign: place === 2 ? Qt.AlignRight : Qt.AlignHCenter
    }
    Round {
        objectName: "mute"
        place: 0
        iconName: on ? "mic_off" : "mic"
        text: on ? "Unmute" : "Mute"
        on: popout.discord?.mute ?? false
        onClicked: popout.discord.toggleMute()
    }
    Round {
        objectName: "deafen"
        place: 1
        iconName: on ? "headset_off" : "headphones"
        text: on ? "Undeafen" : "Deafen"
        on: popout.discord?.deaf ?? false
        onClicked: popout.discord.toggleDeaf()
    }
    Round {
        objectName: "leave"
        place: 2
        iconName: "call_end"
        text: "Leave"
        onClicked: popout.discord.leave()
    }

    delegate: DropRow {
        id: drop
        rows: popout
        busy: volume.moving
        objectName: key
        readonly property string silence: value ? V.silence(value) : ""

        VolumePill {
            id: volume
            objectName: "volume"
            anchors.fill: parent
            bodyX: drop.bodyX
            bodyWidth: drop.bodyW
            ink: drop.ink
            name: drop.value?.name ?? ""
            face: Component {
                Face {
                    size: Sizes.controlM
                    // A letter instead of a picture stands out from the water.
                    back: Colours.outlineVariant
                    person: drop.value ?? ({})
                }
            }
            maximum: 2
            snap: v => V.snap(v * 100) / 100
            value: (drop.value?.volume ?? 0) / 100
            muted: drop.value?.volume === 0
            badge: muted ? "volume_off" : drop.silence === "deaf" ? "headset_off" : drop.silence === "mute" ? "mic_off" : ""
            onMoved: v => popout.discord.setVolume(drop.key, Math.round(v * 100))
            onMuteTapped: popout.discord.toggleSilence(drop.key)
        }
    }
}
