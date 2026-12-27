import QtQuick
import "../../kit"
import "../../kit/qs"
import "../../kit/bar"
import "../../kit/bar/drives.js" as Drives
import "defaults.js" as D
import "../bar/defaults.js" as BarD
import "../../kit/qs/settings.js" as DS
import "quick.js" as Q
import "../../kit/services"

DriftPage {
    id: page
    store: "driftQuickSettings"

    // Same ids as the widget (quick.js GROUPS, SECTIONS).
    readonly property var groups: [
        { id: "network", key: "showNetworkIcon", icon: "wifi", title: "Network", sub: "Always · Wi-Fi, ethernet or mobile" },
        { id: "vpn", key: "showVpnIcon", icon: "vpn_key", title: "VPN", sub: "While a VPN is connected" },
        { id: "bluetooth", key: "showBluetoothIcon", icon: "bluetooth", title: "Bluetooth", sub: "While Bluetooth is on" },
        { id: "audio", key: "showAudioIcon", icon: "volume_up", title: "Volume", sub: "Always · the device in use" },
        { id: "microphone", key: "showMicIcon", icon: "mic", title: "Microphone", sub: "Always · crossed out when muted" },
        { id: "brightness", key: "showBrightnessIcon", icon: "light_mode", title: "Brightness", sub: "Always · with a dimmable display" },
        { id: "battery", key: "showBatteryIcon", icon: "battery_full", title: "Battery", sub: "Always · with a battery" },
        { id: "idleInhibitor", key: "showIdleInhibitorIcon", icon: "coffee", title: "Keep awake", sub: "While keep awake is on" },
        { id: "doNotDisturb", key: "showDoNotDisturbIcon", icon: "do_not_disturb_on", title: "Do not disturb", sub: "While notifications are muted" }
    ]
    readonly property var popoutParts: [
        { id: "user", icon: "account_circle", title: "User and power", sub: "Name, settings and power buttons" },
        { id: "sliders", icon: "tune", title: "Sliders", sub: "Volume, microphone, brightness" },
        { id: "powerProfile", icon: "speed", title: "Power profile", sub: "With power-profiles-daemon" },
        { id: "tiles", icon: "grid_view", title: "Tiles", sub: "Wi-Fi, Bluetooth and the others" },
        { id: "drives", icon: "hard_drive", title: "Drives", sub: "How full they are" },
        { id: "devices", icon: "battery_horiz_075", title: "Device batteries", sub: "Controller, mouse, headset" }
    ]

    defaults: D.defaults

    // The headset battery shows in the drawn icon only (Settings → Bar → Icons).
    readonly property bool drawnIcons: DS.read(DriftSettings.store("driftBar"), BarD.defaults).iconFamily !== "material"

    // `list` (groups or sections) in the order `orderKey` keeps, each with the key that shows it.
    function ordered(list, ids, keys, orderKey) {
        return Q.ordered(v(orderKey), ids).map(id => Object.assign({ key: keys.find(k => k.id === id).key }, list.find(e => e.id === id)));
    }
    readonly property var orderedGroups: ordered(groups, Q.GROUPS, groups, "order")
    readonly property var orderedSections: ordered(popoutParts, Q.SECTIONS.map(e => e.id), Q.SECTIONS, "sectionOrder")

    function shown(id) {
        return v(groups.find(g => g.id === id).key);
    }

    // Rows with a switch each, in an order the user drags (`entries`: { id, key, icon, title, sub }).
    component ShownList: DriftReorderList {
        id: list
        required property var entries
        required property string orderKey
        required property DriftCard card

        width: parent?.width ?? 0
        model: entries
        rowColor: card.rowColor
        resets: page.resets
        resetKeys: [orderKey]
        onReordered: indices => page.set(orderKey, indices.map(i => entries[i].id))

        delegate: DriftReorderRow {
            id: row
            required property var modelData
            readonly property bool on: page.v(modelData.key)

            reorderList: list
            rowColor: list.card.rowColor
            text: modelData.title
            description: modelData.sub
            iconName: modelData.icon
            iconColor: on ? Ui.primary : Ui.surfaceVariantText
            textColor: on ? Ui.surfaceText : Ui.surfaceVariantText

            toggle: rowSwitch

            DriftSwitch {
                id: rowSwitch
                anchors.verticalCenter: parent.verticalCenter
                checked: row.on
                text: row.modelData.title
                onToggled: isChecked => page.set(row.modelData.key, isChecked)
            }
        }
    }

    DriftCard {
        DriftAction {
            iconName: "edit"
            text: "Arrange the tiles"
            description: "Opens Quick Settings; the pencil there adds, removes and moves them"
            command: ["qs", "-c", "bar", "ipc", "call", "bar", "popout", "quickSettings"]
        }
    }

    DriftCard {
        id: iconListCard
        title: "Icons in the bar"
        description: "The first one is on the left"

        ShownList {
            entries: page.orderedGroups
            orderKey: "order"
            card: iconListCard
        }
    }

    DriftCard {
        title: "Look"
        DriftSegments {
            page: page
            key: "bluetoothBattery"
            visible: page.shown("bluetooth") && page.drawnIcons
            description: "The lowest of several devices"
        }
        visible: page.shown("audio") || page.shown("microphone") || page.shown("brightness") || page.shown("battery") || page.shown("bluetooth")
        DriftToggle { page: page; key: "showAudioPercent"; visible: page.shown("audio") }
        DriftToggle { page: page; key: "showMicPercent"; visible: page.shown("microphone") }
        DriftToggle { page: page; key: "showBrightnessPercent"; visible: page.shown("brightness") }
        DriftToggle { page: page; key: "showBatteryPercent"; visible: page.shown("battery") }
        DriftToggle { page: page; key: "showBluetoothBatteryPercent"; visible: page.shown("bluetooth") }
    }

    DriftCard {
        id: popoutCard
        title: "Parts of the popout"
        description: "From top to bottom"

        ShownList {
            entries: page.orderedSections
            orderKey: "sectionOrder"
            card: popoutCard
        }
    }

    DriftCard {
        title: "Sliders"
        visible: page.v("showSliders")
        DriftToggle { page: page; key: "showVolumeSlider" }
        DriftToggle { page: page; key: "showMicSlider" }
        DriftToggle { page: page; key: "showBrightnessSlider"; description: "With a dimmable display" }
    }

    DriveScan {
        id: scan
        running: page.v("showDrives")
    }

    DriftCard {
        title: "Drives"
        visible: page.v("showDrives")
        Repeater {
            model: Drives.selectable(scan.found)
            delegate: DriftToggleRow {
                required property var modelData
                width: parent ? parent.width : 0
                text: modelData.mount === "/" ? "System drive" : modelData.title
                description: [modelData.model, Drives.long(modelData.size), modelData.mount].filter(x => x).join("  ·  ")
                checked: Drives.chosen(scan.found, page.v("drives")).some(d => d.id === modelData.id)
                // The last drive switched off: no drive line at all, not the system drive again.
                onEdited: on => {
                    const ids = Drives.choose(scan.found, page.v("drives"), modelData.id, on);
                    page.setMany(ids.length > 0 ? { drives: ids } : { drives: [], showDrives: false });
                }
            }
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftSound"; description: "Outputs and inputs of the quick switch" }
    }
}
