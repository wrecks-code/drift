import QtQuick
import "../../kit/qs"
import "../../kit/services" as K
import "../../kit/services/outputs.js" as Outputs

// The volume icon's own popout (right click): the output in use, the system sounds and every app that
// plays or did and is still open (AppMemory), each a pill like the OSD's, with no card around them
// (the popout's `bare`, DropRows).
DropRows {
    id: popout

    signal settingsRequested

    readonly property var systemSounds: ({ key: "system sounds", name: "System sounds", system: true })
    readonly property var apps: [systemSounds].concat(AppMemory.listed())
    source: apps
    key: a => a.key
    rounds: 1

    K.ServiceRef {
        service: K.Audio
    }
    K.ServiceRef {
        service: K.SystemSounds
    }

    VolumePill {
        objectName: "volumeOutput"
        width: popout.headW
        height: popout.pillH
        bodyX: popout.headX
        bodyWidth: popout.headWidth
        ink: popout.headInk
        name: K.Audio.sink ? K.Audio.displayName(K.Audio.sink) : "No output"
        iconName: Outputs.materialIcon(Outputs.kind(K.Audio.sink, K.Audio.deviceForms))
        value: K.Audio.volume
        muted: K.Audio.muted
        enabled: !!K.Audio.sink?.audio
        onMoved: v => K.Audio.setVolume(v * 100)
        onMuteTapped: K.Audio.toggleMute()
    }
    IconButton {
        objectName: "volumeSettings"
        x: popout.roundX(0) - width / 2
        y: (popout.pillH - height) / 2
        size: "l"
        opacity: popout.spread
        iconName: "settings"
        text: "Sound settings"
        tipAlign: Qt.AlignRight
        onClicked: popout.settingsRequested()
    }

    delegate: DropRow {
        id: drop
        rows: popout
        busy: pill.moving
        // The app as the launcher names it; PipeWire often only has the program's name.
        readonly property bool system: value?.system ?? false
        readonly property var entry: value && !system ? AppLookup.resolveEntry(value.key, value.name, 0) : null

        VolumePill {
            id: pill
            objectName: "app-" + drop.key
            anchors.fill: parent
            bodyX: drop.bodyX
            bodyWidth: drop.bodyW
            ink: drop.ink
            app: !drop.system
            iconName: "notifications"
            appIcon: IconFiles.path(drop.entry?.icon ?? "") || IconFiles.path(drop.value?.icon ?? "")
            name: drop.entry?.name || (drop.value?.name ?? "")
            silent: drop.value?.silent ?? false
            value: drop.system ? K.SystemSounds.volume : AppMemory.volume(drop.value)
            muted: drop.system ? K.SystemSounds.muted : AppMemory.muted(drop.value)
            onMoved: v => drop.system ? K.SystemSounds.setVolume(v * 100) : AppMemory.setVolume(drop.value, v)
            onMuteTapped: drop.system ? K.SystemSounds.toggleMute() : AppMemory.toggleMute(drop.value)
        }
    }
}
