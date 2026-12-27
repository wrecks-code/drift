import QtQuick
import Quickshell.Io
import "../../kit"
import "../../kit/services"
import "defaults.js" as D
import "idle.js" as Idle

// Screen & Sleep: when the screens go off, the session locks and the PC suspends, and what closing
// the lid does. Hypridle and Hyprland can't read the settings store, so every change runs
// `drift apply --reload`: it writes ~/.config/drift/hypridle.conf and lid-settings.lua, restarts
// drift-idle and starts or stops drift-lid (the lid-inhibit file).
DriftPage {
    id: page
    store: "driftIdle"
    defaults: D.defaults

    // Whether this is a laptop (the Lid card), while the page is open.
    ServiceRef {
        service: Power
    }

    readonly property DriftApply applier: DriftApply {
        page: page
        onFinished: page.lidUnit.running = true
    }

    // Whether drift-lid.service starts at login: `drift install` enables it.
    property bool lidUnitEnabled: true
    readonly property Process lidUnit: Process {
        running: true
        command: ["systemctl", "--user", "is-enabled", "drift-lid.service"]
        onExited: code => page.lidUnitEnabled = code === 0
    }
    // After "Let Drift watch the lid": ask again once systemctl had its moment.
    readonly property Timer lidCheck: Timer {
        interval: 1000
        onTriggered: page.lidUnit.running = true
    }

    readonly property int suspendMinutes: page.v("suspendMinutes")
    readonly property string lid: page.v("lidClosed")
    readonly property string lidUndocked: page.v("lidUndocked")
    // "Reset this page" never turns suspend back on: the rows without a reset button stay.
    keepOnReset: ["suspendMinutes", "lidClosed", "lidUndocked"]

    DriftCard {
        title: "Timeouts"
        description: "Minutes without keyboard or mouse; a video or a game holds them off"

        DriftSelect {
            page: page
            key: "screenOffMinutes"
            options: Idle.options(Idle.SCREEN, page.v("screenOffMinutes"))
        }
        DriftSegments {
            visible: page.v("screenOffMinutes") > 0
            page: page
            key: "dimSeconds"
        }
        DriftSelect {
            page: page
            key: "lockMinutes"
            options: Idle.options(Idle.LOCK, page.v("lockMinutes"))
        }
        DriftSelect {
            page: page
            key: "suspendMinutes"
            // No reset button: the default (60 min) turns suspend on, and where it was set to Never that has a reason (hardware that does not survive it).
            resetKeys: []
            description: page.suspendMinutes > 0 ? "" : "The PC never suspends on its own"
            options: Idle.options(Idle.SUSPEND, page.v("suspendMinutes"))
        }
        DriftToggle {
            visible: page.suspendMinutes > 0 || (page.v("batteryTimes") && page.v("batterySuspendMinutes") > 0) || page.lid === "suspend" || page.lidUndocked === "suspend" || page.lid === "hibernate" || page.lidUndocked === "hibernate"
            page: page
            key: "lockBeforeSuspend"
            description: "The lock screen is up when the PC wakes"
        }
        DriftToggle {
            visible: Power.isLaptop
            page: page
            key: "batteryTimes"
        }
    }

    DriftCard {
        title: "On battery"
        visible: Power.isLaptop && page.v("batteryTimes")
        description: "Used while the laptop runs on battery; the ones above on power"

        DriftSelect {
            page: page
            key: "batteryScreenOffMinutes"
            options: Idle.options(Idle.SCREEN, page.v("batteryScreenOffMinutes"))
        }
        DriftSelect {
            page: page
            key: "batteryLockMinutes"
            options: Idle.options(Idle.LOCK, page.v("batteryLockMinutes"))
        }
        DriftSelect {
            page: page
            key: "batterySuspendMinutes"
            // No reset button, as on mains: a default must never switch suspend on by one click.
            resetKeys: []
            options: Idle.options(Idle.SUSPEND, page.v("batterySuspendMinutes"))
        }
    }

    DriftCard {
        objectName: "lidCard"
        title: "Lid"
        visible: Power.isLaptop
        description: "What closing the lid does, with and without an external monitor"

        DriftSelect {
            page: page
            key: "lidClosed"
            // No reset button: the default (suspend) must not come back by one click where suspend was turned off for a reason.
            resetKeys: []
            description: Idle.lidText(page.lid)
            options: Idle.LID
        }
        DriftSegments {
            page: page
            key: "lidUndocked"
            // No reset button, as above: the default (suspend) must never come by one click.
            resetKeys: []
            description: Idle.lidText(page.lidUndocked, Idle.LID_UNDOCKED)
            options: Idle.LID_UNDOCKED
        }
        DriftNote {
            visible: (page.lid !== "suspend" || page.lidUndocked !== "suspend") && !page.lidUnitEnabled
            kind: "warning"
            text: "Drift does not watch the lid yet, so closing it may still suspend."
        }
        DriftAction {
            visible: (page.lid !== "suspend" || page.lidUndocked !== "suspend") && !page.lidUnitEnabled
            iconName: "power_settings_new"
            text: "Let Drift watch the lid"
            command: ["systemctl", "--user", "enable", "drift-lid.service"]
            onClicked: lidCheck.restart()
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftPower"; description: "The battery warnings and the menu's actions" }
    }
}
