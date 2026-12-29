import QtQuick
import "../../kit/qs"
import "voicecall.js" as V

// drift · Voice Call's popout: everybody in the call with how loud they are here, who talks and who
// is silent, and the user's own buttons. Host-free: the call comes in as `source`.
PopoutColumn {
    id: popout

    property var source: null
    readonly property var call: source?.call ?? null

    // The names share one column, as wide as the longest; past the limit they wrap, never cut.
    TextMetrics {
        id: longest
        font.family: DriftSettings.font
        font.pixelSize: Sizes.textM
        text: (popout.call?.members ?? []).reduce((l, m) => m.name.length > l.length ? m.name : l, "")
    }
    readonly property real nameWidth: Math.min(Math.ceil(longest.advanceWidth * 1.15) + Sizes.spaceS, width * 0.42)

    EmptyState {
        width: parent.width
        visible: !popout.call
        iconName: "headset_off"
        text: popout.source?.connected ? "Not in a call" : "Discord is not connected"
    }

    KeyedColumn {
        width: popout.width
        gap: Sizes.spaceXS
        source: V.people(popout.call)
        key: m => m.id

        delegate: Item {
            id: row
            required property var modelData
            objectName: modelData.id
            width: popout.width
            implicitHeight: Math.max(face.height, name.height)
            height: implicitHeight

            Face {
                id: face
                size: Sizes.controlL
                person: row.modelData
                anchors.verticalCenter: parent.verticalCenter
            }
            PopoutText {
                id: name
                objectName: "name"
                role: "body"
                anchors.left: face.right
                anchors.leftMargin: Sizes.spaceS
                anchors.verticalCenter: parent.verticalCenter
                width: row.modelData.me ? state.x - x - Sizes.spaceS : popout.nameWidth
                wrapMode: Text.Wrap
                text: row.modelData.me ? "You" : row.modelData.name
            }
            PopoutSlider {
                id: volume
                objectName: "volume"
                visible: !row.modelData.me
                anchors.left: name.right
                anchors.leftMargin: Sizes.spaceS
                anchors.right: state.left
                anchors.rightMargin: Sizes.spaceM
                anchors.verticalCenter: parent.verticalCenter
                accessibleName: row.modelData.name + ", volume"
                maximum: 200
                step: 0.05
                dim: row.modelData.volume === 0
                value: row.modelData.volume
                onMoved: v => popout.source.setVolume(row.modelData.id, V.snap(v))
            }
            MaterialIcon {
                id: state
                objectName: "state"
                readonly property string silence: V.silence(row.modelData)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Sizes.iconM
                name: silence === "deaf" ? "headset_off" : silence === "mute" ? "mic_off" : "graphic_eq"
                visible: silence !== "" || row.modelData.talking
                size: Sizes.iconM
            }
        }
    }

    PopoutFooter {
        visible: popout.call !== null

        PillButton {
            objectName: "mute"
            iconName: popout.source?.mute ? "mic_off" : "mic"
            text: popout.source?.mute ? "Unmute" : "Mute"
            on: popout.source?.mute ?? false
            onClicked: popout.source.toggleMute()
        }
        PillButton {
            objectName: "deafen"
            iconName: popout.source?.deaf ? "headset_off" : "headphones"
            text: popout.source?.deaf ? "Undeafen" : "Deafen"
            on: popout.source?.deaf ?? false
            onClicked: popout.source.toggleDeaf()
        }
        PillButton {
            objectName: "leave"
            iconName: "call_end"
            text: "Leave"
            onClicked: popout.source.leave()
        }
    }
}
