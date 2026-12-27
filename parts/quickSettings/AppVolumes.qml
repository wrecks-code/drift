import QtQuick
import Quickshell
import Quickshell.Widgets
import "../../kit/qs"
import "../../kit/services" as K

// Quick Settings' "Apps" under the devices of the output or input page: one line per app
// that plays (or records, `input`) with its icon and name, and a slider whose button mutes it.
// Streams of one app are one line; with none, nothing shows.
Column {
    id: list

    property bool input: false
    readonly property var apps: input ? K.Audio.recordingApps : K.Audio.playingApps

    // Until the last line has shrunk away.
    visible: apps.length > 0 || rows.height > 0
    spacing: Sizes.spaceXS

    PopoutText {
        role: "title"
        topPadding: Sizes.spaceS
        leftPadding: Sizes.spaceM
        text: "Apps"
    }

    // A stream that starts or ends grows or shrinks its line.
    KeyedColumn {
        id: rows
        width: list.width
        source: list.apps
        key: a => a.key
        gap: list.spacing

        delegate: Component {
            Column {
                id: app
                required property var modelData
                width: list.width
                spacing: Sizes.spaceXXS

                Row {
                    x: Sizes.spaceM
                    spacing: Sizes.spaceS
                    AppIcon {
                        size: Sizes.appIconS
                        anchors.verticalCenter: parent.verticalCenter
                        source: IconFiles.path(app.modelData.icon)
                        name: app.modelData.name ?? ""
                    }
                    PopoutText {
                        role: "body"
                        width: list.width - 2 * Sizes.spaceM - Sizes.appIconS - Sizes.spaceS
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: app.modelData.name
                    }
                }
                QuickSlider {
                    objectName: "app-" + app.modelData.key
                    width: parent.width
                    iconName: list.input ? (muted ? "mic_off" : "mic") : (muted ? "volume_off" : "volume_up")
                    value: K.Audio.appVolume(app.modelData)
                    muted: K.Audio.appMuted(app.modelData)
                    onMoved: v => K.Audio.setAppVolume(app.modelData, v * 100)
                    buttonName: (muted ? "Unmute " : "Mute ") + app.modelData.name
                    onIconTapped: K.Audio.toggleAppMute(app.modelData)
                }
            }
        }
    }
}
