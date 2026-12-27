import QtQuick
import "motion.js" as M

// Something that opens inside a panel: a folded card's body, the details of a dialog, a
// form under a row. Its height is the content's natural height times an eased share (the move
// duration on M.sizeCurve, which never passes its end, so what sits below follows without
// bouncing); the content fades with the micro token and stays as it is while it folds. "Reduce
// motion": open and shut in one frame. The content is laid out in a column as wide as the Fold.
//   cfg: the motion settings (DriftSettings.motion, Config.motion; passed in like Appear's)
Item {
    id: fold

    property bool open: false
    property var cfg: ({})
    default property alias content: column.data
    property alias spacing: column.spacing
    property alias bottomPadding: column.bottomPadding
    // How far it is open, 0..1; `moving` while it opens or shuts.
    property real share: open ? 1 : 0
    readonly property bool moving: grow.running || fade.running
    readonly property real naturalHeight: column.implicitHeight

    Behavior on share {
        enabled: !M.reduced(fold.cfg)
        NumberAnimation {
            id: grow
            duration: M.moveMs(fold.cfg)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: M.sizeCurve(fold.cfg)
        }
    }

    implicitWidth: column.implicitWidth
    implicitHeight: Math.round(column.implicitHeight * share)
    // Visible from the moment it opens (at no height yet, clipped: nothing shows early), so what
    // looks for the open part finds it; shut, once it has folded away.
    visible: open || share > 0
    clip: share < 1

    Column {
        id: column
        width: fold.width
        opacity: fold.open ? 1 : 0

        Behavior on opacity {
            enabled: !M.reduced(fold.cfg)
            NumberAnimation {
                id: fade
                duration: M.microMs(fold.cfg)
            }
        }
    }
}
