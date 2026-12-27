import QtQuick
import "../../kit/qs"
import "../../kit/services" as K
import "../../kit/bar"
import "../../kit/services/outputs.js" as Outputs

// Quick Settings' output or input page (`input`): every device the Sound page lists, the one
// in use bold with a tick; a click switches to it. A Bluetooth headset in use gets a row above them
// to pick music quality or calls (with its microphone); below them the apps that play or record,
// each with its volume (AppVolumes). Hiding devices and the rest: drift · Sound.
Column {
    id: audio

    property bool input: false

    signal back
    signal settingsRequested

    readonly property var devices: input ? K.Audio.sources : K.Audio.sinks
    readonly property var inUse: input ? K.Audio.source : K.Audio.sink

    spacing: Sizes.spaceXS

    PageHead {
        title: audio.input ? "Audio input" : "Audio output"
        action: audio.input ? (K.Audio.micMuted ? "Unmute" : "Mute") : (K.Audio.muted ? "Unmute" : "Mute")
        onBack: audio.back()
        onActed: audio.input ? K.Audio.toggleMicMute() : K.Audio.toggleMute()
    }

    // The headset behind the output in use: Music (A2DP) or Calls (headset profile, microphone).
    // A PageRow, so its icon lines up with the device rows under it.
    PageRow {
        id: headset
        readonly property var card: audio.input ? null : K.Audio.headset

        visible: !!card
        clickable: false
        iconName: headset.card?.active === "calls" ? "headset_mic" : "headphones"
        text: "Headset"

        // Music or Calls: a choice of two (Segments).
        trailing: Component {
            Segments {
                objectName: "headsetModes"
                width: Math.round(headset.width / 2)
                model: [{ key: "music", label: "Music" }, { key: "calls", label: "Calls" }]
                current: headset.card?.active ?? ""
                onPicked: key => K.Audio.setHeadsetMode(key)
            }
        }
    }

    // A device that connects while the page is open (a headset) grows in, one that goes shrinks
    // away.
    KeyedColumn {
        width: parent.width
        visible: implicitHeight > 0
        source: audio.devices
        key: d => d.name
        gap: audio.spacing

        delegate: PageRow {
            id: row
            required property var modelData
            text: K.Audio.displayName(modelData)
            current: modelData.name === audio.inUse?.name
            leading: Component {
                Item {
                    Glyph {
                        anchors.fill: parent
                        visible: !audio.input
                        kind: Outputs.kind(row.modelData, K.Audio.deviceForms)
                        // Level 0 is the muted drawing (a slash).
                        level: 2
                        litColor: Colours.text
                    }
                    MaterialIcon {
                        anchors.fill: parent
                        visible: audio.input
                        name: "mic"
                        size: Sizes.iconL
                        filled: row.current
                    }
                }
            }
            onClicked: audio.input ? K.Audio.setSource(modelData) : K.Audio.setSink(modelData)
        }
    }

    EmptyState {
        objectName: "audioEmpty"
        visible: audio.devices.length === 0
        width: parent.width
        iconName: audio.input ? "mic_off" : "volume_off"
        text: audio.input ? "No inputs" : "No outputs"
    }

    AppVolumes {
        width: parent.width
        input: audio.input
    }

    MenuRow {
        text: "Sound settings"
        more: true
        onClicked: audio.settingsRequested()
    }
}
