import QtQuick
import "../../kit/qs"
import "../../kit/qs/power.js" as P
import "../../kit/services" as K

// Quick Settings' power page. Reboot, Log out and Power off open the power menu on this
// bar's monitor with that row picked (the hold, the window closing and the failure message are
// the menu's); Lock and Suspend run at once and report a refusal. The popout closes first. Below
// them the charge limit, where the battery has one.
Column {
    id: power

    signal back
    // The bar's monitor (Hyprland output name), where the power menu opens.
    property string screenName: ""
    // The popout closes, then the menu opens: `menuRequested(shortcut)`, a global shortcut name.
    signal menuRequested(string shortcut)
    signal closeRequested
    // Lock or Suspend: whoever outlives the popout runs it.
    signal runRequested(var action)

    function choose(a) {
        power.closeRequested();
        if (P.launcherRoute(a) === "menu")
            power.menuRequested("driftpower:" + P.selectShortcut(a, power.screenName));
        else
            power.runRequested(a);
    }

    // The same list as the power menu (kit/qs/power.js).
    PowerActions {
        id: acts
    }

    spacing: Sizes.spaceXS

    PageHead {
        title: "Power"
        onBack: power.back()
    }

    // model-exempt: the power actions, fixed while the page is open
    Repeater {
        model: acts.actions

        delegate: PageRow {
            id: row
            required property var modelData
            text: modelData.name
            leading: Component {
                MaterialIcon {
                    name: row.modelData.icon
                    size: Sizes.iconL
                }
            }
            onClicked: power.choose(modelData)
        }
    }

    // The battery with its time left, where the charge limit's row doesn't show it.
    PageRow {
        objectName: "battery"
        visible: K.Power.batteryAvailable && !K.Power.chargeLimitAvailable
        clickable: false
        text: "Battery"
        description: K.Power.batteryLine
        leading: Component {
            MaterialIcon {
                name: K.Power.charging ? "battery_charging_full" : "battery_full"
                size: Sizes.iconL
            }
        }
    }

    PageRow {
        objectName: "chargeLimit"
        visible: K.Power.chargeLimitAvailable
        text: "Limit charging"
        description: K.Power.batteryLine
        current: K.Power.chargeLimitEnabled
        button: K.Power.chargeLimitBusy ? "" : K.Power.chargeLimitEnabled ? "Turn off" : "Turn on"
        leading: Component {
            MaterialIcon {
                name: "battery_charging_80"
                size: Sizes.iconL
            }
        }
        onClicked: K.Power.setChargeLimit(!K.Power.chargeLimitEnabled)
        onButtonClicked: K.Power.setChargeLimit(!K.Power.chargeLimitEnabled)
    }
}
