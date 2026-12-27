import QtQuick
import "../qs"

// An app's icon in a bar pill: the app behind a load or a transfer (Performance Monitor, Network
// Traffic), the focused window's (Window Title). `app` is { name, icon }, without an icon its first
// letter on a tile as in the popout's list (ProcList), null nothing. It keeps its place, so an app
// that comes, goes or changes never moves the numbers. `size`: the bar's icon size unless set.
Item {
    id: top

    property var look: ({})
    property var app: null
    property real size: look.iconSize

    implicitWidth: size
    implicitHeight: size

    AppIcon {
        visible: top.app !== null
        size: top.size
        source: top.app?.icon ?? ""
        name: top.app?.name ?? ""
        tile: true
        tileColor: top.look.surfaceHighest
        color: top.look.textColor
        fontFamily: top.look.fontFamily
    }
}
