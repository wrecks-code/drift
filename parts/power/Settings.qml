import QtQuick
import "../../kit"
import "../../kit/services"
import "../../kit/qs"
import "defaults.js" as D
import "../../kit/qs/power.js" as P

// Only what is specific to the power menu; motion and look are shared (Appearance).
DriftPage {
    id: page
    store: "driftPower"
    defaults: D.defaults

    // The actions the menu shows, in the menu's order (stored empty while it shows all); one always stays.
    readonly property var ids: P.ACTIONS.map(a => a.id)
    readonly property var shown: {
        const list = page.v("actions") || [];
        const kept = ids.filter(id => list.includes(id));
        return kept.length > 0 ? kept : ids;
    }
    function show(id, on) {
        const next = ids.filter(x => x === id ? on : shown.includes(x));
        // The last one stays: a menu without actions does nothing.
        if (next.length === 0)
            return;
        page.set("actions", next.length === ids.length ? [] : next);
    }

    DriftCard {
        title: "Behaviour"
        description: "Super+X opens the menu"
        DriftSegments { page: page; key: "holdMs"; description: "How long a press is held before it runs; Lock runs at once" }
        DriftSegments { page: page; key: "defaultAction"; options: [{ label: "Power off", value: "poweroff" }, { label: "Suspend", value: "suspend" }, { label: "Reboot", value: "reboot" }, { label: "Log out", value: "logout" }].filter(o => page.shown.includes(o.value)) }
        // The menu on this monitor as set now; its hold still confirms, so nothing runs by a click.
        DriftAction { command: ["qs", "-c", "power", "ipc", "call", "power", "openOnMonitor", page.Screen.name]; iconName: "visibility"; text: "Show"; description: "Opens the menu on this monitor; Escape closes it" }
    }

    DriftCard {
        title: "Actions shown"
        description: "The menu lists only these"
        Repeater {
            model: P.ACTIONS
            DriftToggleRow {
                required property var modelData
                width: parent ? parent.width : 0
                text: modelData.name
                iconName: modelData.icon
                checked: page.shown.includes(modelData.id)
                onEdited: on => page.show(modelData.id, on)
            }
        }
        DriftRow {
            visible: !page.resets.isDefault(["actions"])
            iconName: "restart_alt"
            text: "Reset to default"
            textColor: Ui.primary
            clickable: true
            onClicked: page.resets.resetToDefault(["actions"])
        }
    }

    // The battery and its charge limit, while the page is open.
    ServiceRef {
        service: Power
    }

    DriftCard {
        objectName: "batteryCard"
        title: "Battery"
        visible: Power.isLaptop
        description: "One warning at the low level, one at the critical level"
        // Only where the battery can stop below full; UPower keeps it, not this page's settings.
        DriftToggleRow {
            objectName: "chargeLimit"
            width: parent ? parent.width : 0
            visible: Power.chargeLimitAvailable
            text: "Limit charging"
            description: Power.chargeLimitText + ", which keeps a battery that stays plugged in healthy longer"
            checked: Power.chargeLimitEnabled
            toggling: Power.chargeLimitBusy
            onEdited: on => Power.setChargeLimit(on)
        }
        DriftToggle { page: page; key: "batteryAlerts" }
        DriftSegments { page: page; key: "batteryLowThreshold"; visible: page.v("batteryAlerts") }
        DriftSegments { page: page; key: "batteryCriticalThreshold"; visible: page.v("batteryAlerts"); description: "Never above the low level" }
        DriftSegments { page: page; key: "batteryCriticalAction"; visible: page.v("batteryAlerts") }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftIdle"; description: "When the screens go off, lock and suspend; what the lid does" }
        DriftLink { to: "driftStyle" }
    }
}
