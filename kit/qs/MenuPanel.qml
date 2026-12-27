import QtQuick
import "../motion"

// A right-click menu's panel: the dock's and the desktop's. The panel of the tray's menu
// and the bar's popouts: their corners and fill, no frame, so Appearance → "Panel opacity"
// moves it with them, and the shared shadow. It comes and goes with Appear; the menu places
// it (x, y + `lift`, transformOrigin) and keeps its window while `present`. `title` heads it in the
// "title" role; the children are its rows (MenuRow), top to bottom.
Rectangle {
    id: panel

    property bool shown: false
    property var cfg
    property string title: ""
    default property alias rows: column.data
    readonly property bool present: ap.present
    readonly property real lift: ap.lift
    // It moves now: the window repaints (KeepAlive).
    readonly property bool moving: ap.running

    width: Sizes.popoutNarrow
    height: column.implicitHeight + 2 * Sizes.popoutPad
    radius: Sizes.radiusL
    color: DriftSettings.panel
    visible: ap.present
    enabled: shown
    opacity: ap.o
    scale: ap.s
    layer.enabled: DriftSettings.shadow || ap.blur > 0.001
    layer.effect: DriftShadow {
        driver: ap
    }

    Appear {
        id: ap
        shown: panel.shown
        cfg: panel.cfg
        unit: 0.5
    }

    Column {
        id: column
        x: Sizes.popoutPad
        y: Sizes.popoutPad
        width: parent.width - 2 * Sizes.popoutPad

        PopoutText {
            role: "title"
            visible: panel.title !== ""
            width: parent.width
            leftPadding: Sizes.spaceM
            topPadding: Sizes.spaceSM
            bottomPadding: Sizes.spaceSM
            text: panel.title
            elide: Text.ElideRight
        }
    }
}
