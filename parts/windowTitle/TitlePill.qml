import QtQuick
import QtQuick.Effects
import "../../kit/motion"
import "../../kit/motion/motion.js" as M
import "../../kit/bar"

// drift · Window Title, drawn: the pill content of the bar widget. Host-free: settings as
// `conf`, the data as `focused` (Focused.qml), the host's look as `look` (kit/qs/look.js). The
// short form is the app icon (also with "App icon" off); the title folds away (`display`).
DriftReveal {
    id: root

    property var conf: ({})
    property var look: ({})
    property Focused focused: null
    property bool expanded: true
    // Dimmed while another monitor has focus.
    readonly property bool dimmed: !root.focused?.isActive && root.conf.dimInactive === true
    // The title (tests read it).
    readonly property alias label: label

    shown: !!focused?.shownWindow
    cfg: look.motion

    Row {
        spacing: root.look.spaceS
        opacity: root.dimmed ? root.look.states?.quiet ?? 1 : 1
        Behavior on opacity {
            NumberAnimation {
                duration: M.microMs(root.look.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.microCurve(root.look.motion)
            }
        }

        // The bar's app icon: an app without a picture shows its first letter, as in the
        // dock and the lists, instead of no icon at all.
        TopAppIcon {
            id: icon
            look: root.look
            size: root.look.barIcon
            anchors.verticalCenter: parent.verticalCenter
            app: root.focused?.appId ? { name: root.focused.appName || root.focused.appId, icon: root.focused.iconSource } : null
            visible: (root.conf.showIcon === true || !root.expanded) && app !== null
            layer.enabled: root.dimmed
            layer.effect: MultiEffect {
                saturation: -1
            }
        }

        BarDetail {
            look: root.look
            expanded: root.expanded
            visible: present
            anchors.verticalCenter: parent.verticalCenter

            BarText {
                id: label
                look: root.look
                text: root.focused?.title ?? ""
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                maximumLineCount: 1
                width: Math.min(implicitWidth, root.conf.titleWidth * root.look.pillScale - (icon.visible ? icon.width + root.look.spaceS : 0))
            }
        }
    }
}
