import QtQuick
import "../../kit/bar/draw.js" as Draw
import "../../kit/motion"

// drift · Privacy Indicator, drawn: the pill content of the bar widget. Host-free: settings as
// `conf`, the data as `recording` (Recording.qml), the host's look as `look` (kit/qs/look.js).
// `coming` and `gone` tell the host to make room and to give it back.
DriftReveal {
    id: root

    property var conf: ({})
    property var look: ({})
    property Recording recording: null

    readonly property real drawSize: Draw.iconSize(look)

    // Drift motion: comes and goes with the shared style (Appearance page).
    shown: recording?.shown ?? false
    cfg: look.motion

    Item {
        implicitWidth: capsule.width
        implicitHeight: capsule.height

        PrivacyCapsule {
            id: capsule
            look: root.look
            height: Math.round(root.drawSize * 1.2)
            width: implicitWidth
            items: root.recording?.items ?? []
            word: root.recording?.word ?? ""
            variant: root.conf.style
        }
    }
}
