import QtQuick
import Quickshell.Services.SystemTray
import "../../kit"
import "../../kit/qs"
import "../../kit/bar/tray.js" as Tray
import "defaults.js" as D
import "../hypr/defaults.js" as HyprD
import "../../kit/qs/settings.js" as DS

// Only what is specific to the bar; motion and look are shared (Appearance).

DriftPage {
    id: page
    store: "driftBar"
    defaults: D.defaults

    // The strength of the windows' blur; with it off the compositor blurs nothing, the bar included.
    readonly property int windowBlur: DS.read(DriftSettings.store("driftHypr"), HyprD.defaults).blur

    // The tray's icons and the ones hidden while they don't run. The list is hiddenTrayIds in
    // Drift's session.json (DriftSession).
    readonly property var hiddenTray: DriftSession.value("hiddenTrayIds", [])
    readonly property var trayRows: {
        const running = SystemTray.items.values.map(it => ({ id: it.id, title: Tray.name(it), icon: it.icon, running: true }));
        const gone = hiddenTray.filter(id => !running.some(r => r.id === id)).map(id => ({ id: id, title: Tray.name({ id: id }), icon: "", running: false }));
        return running.concat(gone);
    }

    DriftCard {
        title: "Layout"
        description: "Drag to arrange; click a widget for its settings"
        BarLayoutEditor { page: page }
        // A folder in ~/.config/drift/widgets that is no widget yet says why.
        Repeater {
            model: UserWidgets.problems
            delegate: DriftNote {
                required property var modelData
                width: parent?.width ?? 0
                kind: "error"
                text: modelData.id + ": " + modelData.text
            }
        }
    }

    DriftCard {
        title: "Behaviour"
        DriftSegments { page: page; key: "hideMode"; description: "Smart: only while a window covers it" }
        DriftMonitors { visible: page.v("hideMode") !== "never"; page: page; key: "autoHideMonitors"; modes: ["all", "these"]; text: "Hide on" }
        DriftSegments { visible: page.v("hideMode") !== "never"; page: page; key: "autoHideMode"; description: "Windows make room for it or keep their size" }
        DriftToggle { page: page; key: "scrollWorkspaces"; description: "Over an empty part of the bar, on its monitor" }
    }

    DriftCard {
        title: "Show on"
        DriftMonitors { page: page; key: "monitors"; modes: ["all", "these"] }
    }

    DriftCard {
        title: "Look"
        DriftSizeRow { page: page; key: "size"; description: "Height, text and icons together" }
        DriftSegments { page: page; key: "iconFamily"; description: "Drift's drawn icons or Material symbols, in every widget" }
        DriftSegments { page: page; key: "groupGap"; description: "The room a separator takes" }
        DriftSegments { page: page; key: "separator" }
        DriftToggle { page: page; key: "groupBackground" }
    }

    DriftCard {
        title: "Background"
        description: "The strip behind the widgets; popouts use Appearance's panel"
        DriftSlider { page: page; key: "opacity"; description: "On monitors where the bar stays shown"; minimumLabel: "Off" }
        DriftSlider { visible: page.v("hideMode") !== "never"; page: page; key: "autoHideOpacity"; description: "On monitors with auto-hide"; minimumLabel: "Off" }
        DriftToggle { visible: page.windowBlur > 0; page: page; key: "blur"; description: "The strength is set in Windows" }
        DriftLink { visible: page.windowBlur <= 0; to: "driftHypr"; description: "Blur is off there; the bar only blurs what is behind it while it is on" }
    }

    DriftCard {
        title: "Tray"
        description: "Icons switched off sit behind the chevron"

        Repeater {
            model: page.trayRows

            delegate: DriftRow {
                id: trayRow
                required property var modelData
                toggle: traySwitch
                width: parent?.width ?? 0
                text: modelData.title
                description: modelData.running ? "" : "Not running now"
                leading: Image {
                    width: 24
                    height: 24
                    sourceSize: Qt.size(24, 24)
                    source: Tray.iconSource(trayRow.modelData.icon)
                    visible: source !== ""
                    anchors.verticalCenter: parent?.verticalCenter
                }

                DriftSwitch {
                    id: traySwitch
                    text: trayRow.modelData.title
                    checked: !page.hiddenTray.includes(trayRow.modelData.id)
                    enabled: DriftSession.writable
                    anchors.verticalCenter: parent.verticalCenter
                    onToggled: on => DriftSession.set("hiddenTrayIds", on ? page.hiddenTray.filter(id => id !== trayRow.modelData.id) : page.hiddenTray.concat([trayRow.modelData.id]))
                }
            }
        }
    }

    DriftCard {
        id: burnCard
        title: "Burn-in protection"
        description: "For OLED monitors, where a bar that never moves can leave a mark"

        Item {
            readonly property bool isSettingsRow: true
            readonly property bool transparentSlot: true
            width: parent?.width ?? 0
            implicitHeight: shiftGroup.implicitHeight
            height: implicitHeight

            DriftGroup {
                id: shiftGroup
                width: parent.width
                slotColor: burnCard.rowColor
                DriftToggle { page: page; key: "pixelShift"; description: "One pixel at a time around its place, centred on average" }
                DriftMonitors { visible: page.v("pixelShift") === true; page: page; key: "pixelShiftMonitors"; modes: ["all", "these"]; text: "Move on" }
                DriftSlider { visible: page.v("pixelShift") === true; page: page; key: "shiftPixels" }
                DriftSelect { visible: page.v("pixelShift") === true; page: page; key: "shiftMinutes" }
            }
        }
        Item {
            readonly property bool isSettingsRow: true
            readonly property bool transparentSlot: true
            width: parent?.width ?? 0
            implicitHeight: dimGroup.implicitHeight + Ui.spaceM
            height: implicitHeight

            DriftGroup {
                id: dimGroup
                y: Ui.spaceM
                width: parent.width
                slotColor: burnCard.rowColor
                DriftToggle { page: page; key: "dimIdle"; description: "Back to full on any key or pointer movement" }
                DriftMonitors { visible: page.v("dimIdle") === true; page: page; key: "dimIdleMonitors"; modes: ["all", "these"]; text: "Dim on" }
                DriftSelect { visible: page.v("dimIdle") === true; page: page; key: "dimMinutes" }
                DriftSlider { visible: page.v("dimIdle") === true; page: page; key: "dimOpacity" }
            }
        }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false

        DriftSegments { visible: page.v("hideMode") !== "never"; page: page; key: "showAfterMs"; description: "The pointer resting on the top edge" }
        DriftSegments { visible: page.v("hideMode") !== "never"; page: page; key: "hideAfterMs"; description: "The pointer gone from the bar" }
        NewWidget {}
        DriftAction {
            command: ["xdg-open", UserWidgets.dir]
            iconName: "folder_open"
            text: "Open the folder of your own widgets"
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftStyle" }
    }
}
