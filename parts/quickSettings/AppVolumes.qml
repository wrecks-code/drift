import QtQuick
import "../../kit/qs"
import "../../kit/services" as K

// The apps that play (or record, `input`), one VolumeRow each: in the volume icon's popout
// (VolumePopout) and under the devices of the output or input page. Streams of one app are one
// row; with none, nothing shows.
Column {
    id: list

    property bool input: false
    property bool heading: true
    readonly property var apps: input ? K.Audio.recordingApps : K.Audio.playingApps

    // Until the last row has shrunk away.
    visible: apps.length > 0 || rows.height > 0
    spacing: Sizes.spaceS

    PopoutText {
        role: "title"
        visible: list.heading
        topPadding: Sizes.spaceS
        leftPadding: Sizes.spaceM
        text: "Apps"
    }

    // A stream that starts or ends grows or shrinks its row.
    KeyedColumn {
        id: rows
        width: list.width
        source: list.apps
        key: a => a.key
        gap: list.spacing

        delegate: Component {
            VolumeRow {
                id: row
                required property var modelData
                // The app as the launcher names it; PipeWire often only has the program's name.
                readonly property var entry: AppLookup.resolveEntry(modelData.key, modelData.name, 0)
                objectName: "app-" + modelData.key
                width: list.width
                app: true
                appIcon: IconFiles.path(entry?.icon ?? "") || IconFiles.path(modelData.icon)
                name: entry?.name || modelData.name
                mutedIcon: list.input ? "mic_off" : "volume_off"
                value: K.Audio.appVolume(modelData)
                muted: K.Audio.appMuted(modelData)
                onMoved: v => K.Audio.setAppVolume(modelData, v * 100)
                onMuteTapped: K.Audio.toggleAppMute(modelData)
            }
        }
    }
}
