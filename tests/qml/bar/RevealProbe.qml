import QtQuick
import "kit/motion"

// A pill that comes and goes, for the slot checks in shell.qml.
DriftReveal {
    shown: false
    cfg: ({ style: "fade" })

    Rectangle {
        implicitWidth: 40
        implicitHeight: 10
    }
}
