import QtQuick
import Quickshell
import qs.notifications
import "../../kit/qs"

// drift · Quick Settings in the Drift bar. A left click opens Quick Settings (Popout);
// on the volume icon a left click switches to the next output of drift · Sound's quick switch
// (Quick Settings when there is no output at all) and a right click opens the volume per app
// (VolumePopout). A middle click mutes, a right click elsewhere opens the settings page (the slot's). Do not
// disturb comes from the
// notifications (NotifLink), keep awake from KeepAwake
// (parts/quickSettings/KeepAwake.qml).
QuickPill {
    id: root

    property var bar: null

    // Keep awake's one hold, for the tests.
    readonly property QtObject keepAwake: KeepAwake
    // Listens from the start to what plays (the volume popout's list).
    readonly property QtObject appMemory: AppMemory

    // Runs Lock and Suspend from the power page. It lives here, not in the page: the popout (and
    // the page with it) is gone before logind has answered, and a refusal still gets its notification.
    PowerActions {
        id: powerActions
    }

    readonly property Status statusData: Status {
        conf: root.conf
        screenName: root.bar?.screen?.name ?? ""
        session: ({
                doNotDisturb: NotifLink.dndActive,
                idleInhibited: KeepAwake.on
            })
    }
    status: statusData
    onControlsRequested: bar.openPopout()
    onVolumesRequested: icon => bar.togglePopout({
        key: "quickSettings:volumes",
        anchor: icon,
        width: Sizes.popoutNormal,
        content: volumes,
        bare: true
    })
    readonly property Component volumes: Component {
        // popout-root: pills with no card around them (`bare`), placed by their drops.
        VolumePopout {
            onSettingsRequested: root.bar.launch([Paths.tool("drift"), "settings", "driftSound"])
        }
    }

    readonly property real popoutWidth: Sizes.popoutWide
    readonly property Component popout: Component {
        // popout-root: the main view and the pages cross-fade on top of each other in one Item;
        // the main view's sections are Sizes.popoutSection apart.
        Popout {
            status: root.statusData
            strip: root.bar.strip
            notifications: NotifLink
            keepAwake: KeepAwake
            powerRun: powerActions
        }
    }
}
