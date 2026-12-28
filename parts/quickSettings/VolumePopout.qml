import QtQuick
import "../../kit/qs"
import "../../kit/services" as K
import "../../kit/services/outputs.js" as Outputs

// The volume icon's own popout (right click): the output in use, below it every app that plays,
// each with its volume.
PopoutColumn {
    id: popout

    K.ServiceRef {
        service: K.Audio
    }

    VolumeRow {
        objectName: "volumeOutput"
        width: parent.width
        name: K.Audio.sink ? K.Audio.displayName(K.Audio.sink) : "No output"
        iconName: Outputs.materialIcon(Outputs.kind(K.Audio.sink, K.Audio.deviceForms))
        value: K.Audio.volume
        maximum: K.Audio.sinkMaxPercent / 100
        muted: K.Audio.muted
        enabled: !!K.Audio.sink?.audio
        onMoved: v => K.Audio.setVolume(v * 100)
        onMuteTapped: K.Audio.toggleMute()
    }

    PopoutDivider {}

    AppVolumes {
        id: apps
        width: parent.width
        heading: false
    }

    PopoutText {
        role: "quiet"
        visible: !apps.visible
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: "No app is playing"
    }
}
