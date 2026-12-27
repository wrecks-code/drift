import QtQuick
import Quickshell
import "../../kit"
import "../../kit/qs"
import "../../kit/motion"
import "../../kit/launch/launch.js" as L
import "displays.js" as Displays
import "defaults.js" as D

// Displays: what each monitor runs and the controls to change it. Everything goes through
// drift-displays, which applies a change, takes it back after 10 s unless it is kept, and saves a
// kept one to ~/.config/hypr/monitors.lua and to the display profile in use: mode, scale, rotation,
// colour, where a monitor sits (a side of another one), mirroring and off/on. A profile per set of
// monitors comes back when they are connected; named ones ("Laptop only") switch with the same way back. A later file of the Hyprland config that sets the
// monitor too is named, since its rule wins at the next reload. nwg-displays stays for free positions. Both run in
// their own scope: closing Settings must not end a countdown.
DriftPage {
    id: page
    store: "driftDisplays"
    defaults: D.defaults

    property var monitors: []
    property var pending: null
    property var profiles: null
    property string blocked: ""
    property string message: ""
    property string picked: ""
    // The picked monitor's fold under Monitors is open; one at a time, its row shuts it.
    property bool shut: false
    readonly property string openId: shut ? "" : selected?.id_description ?? ""
    property string shown: ""
    // The monitor with the keyboard focus, which is the one this window is on while it is used.
    property string focused: ""
    readonly property var selected: monitors.find(m => m.id_description === picked) ?? monitors[0] ?? null
    readonly property int selectedIndex: monitors.indexOf(selected)
    readonly property bool ready: wired && !pending && !blocked
    // Without monitors.lua loaded (Drift's Hyprland module does) a saved change would do nothing.
    readonly property bool wired: Displays.loadsMonitors(mainLua.text) || Displays.loadsMonitors(customLua.text)

    readonly property string tool: Paths.tool("drift-displays")
    readonly property string hypr: Paths.configHome + "/hypr/"

    function command(args) {
        return L.command([tool].concat(args), Math.random().toString(36).slice(2, 8), "displays");
    }
    // The dragged arrangement (Arrange.qml): every monitor that is on, with the same way back.
    function tryLayout(value) {
        Quickshell.execDetached(command(["try", selected.id_description, "layout", value]));
        shown = "";
        soon.restart();
    }
    // Picking a monitor (its row or the arrangement) opens its fold.
    function pick(id) {
        picked = id;
        shut = false;
    }
    // A search hit or `drift settings displays <row>` on a monitor's row (App.qml reveal): the
    // picked monitor's fold opens and is where the row is looked for.
    function unfoldFor(hit) {
        if (hit.card !== "Monitors" || !selected)
            return null;
        shut = false;
        return monitorRows.itemAt(selectedIndex)?.fold ?? null;
    }
    function change(monitor, key, value) {
        Quickshell.execDetached(command(["try", monitor.id_description, key, value]));
        // The buttons show what was clicked; redraw them from what the monitor really does.
        shown = "";
        soon.restart();
    }
    // Switching has the way back, so it runs in a scope of its own like a change; saving and
    // removing a profile change nothing on screen.
    function useProfile(name) {
        Quickshell.execDetached(command(["profile", name]));
        shown = "";
        soon.restart();
    }
    function saveProfile(name) {
        Quickshell.execDetached([tool, "save"].concat(name ? [name] : []));
        soon.restart();
    }
    function forgetProfile(name) {
        Quickshell.execDetached([tool, "forget", name]);
        shown = "";
        soon.restart();
    }
    function answer(verdict) {
        Quickshell.execDetached([tool, verdict]);
        pending = null;
        soon.restart();
    }

    readonly property LiveFile mainLua: LiveFile {
        path: page.hypr + "hyprland.lua"
    }

    readonly property LiveFile customLua: LiveFile {
        path: page.hypr + "custom.lua"
    }
    readonly property DriftHelper query: DriftHelper {
        command: [page.tool, "state"]
        runAtStart: false
        onAnswered: s => {
            page.pending = s.pending;
            page.profiles = s.profiles ?? null;
            page.blocked = s.blocked;
            page.message = s.message;
            page.focused = s.monitors.find(m => m.focused)?.id_description ?? "";
            const list = Displays.ordered(s.monitors);
            const now = Displays.signature(list);
            if (now !== page.shown) {
                page.shown = now;
                page.monitors = list;
            }
        }
    }
    // Why "Arrange displays" can't be used here ("" when it can): an nwg-displays before 0.4.3 saves no
    // monitors.lua, so its arrangement would be lost at the next reload. Asked once per page.
    property string arrangeBlock: ""
    readonly property DriftHelper arrangeCheck: DriftHelper {
        command: [page.tool, "can-arrange"]
        quiet: true
        onAnswered: data => page.arrangeBlock = data.why
    }
    readonly property Timer refresh: Timer {
        running: true
        repeat: true
        triggeredOnStart: true
        interval: page.pending ? 500 : 2000
        onTriggered: page.query.refresh()
    }
    readonly property Timer soon: Timer {
        interval: 600
        onTriggered: page.query.refresh()
    }

    DriftCard {
        visible: !!page.pending
        title: "Confirm"

        DriftRow {
            width: parent?.width ?? 0
            iconName: "timer"
            text: `Going back in ${page.pending?.left ?? 0} s`
            description: "Closing this window goes back too"

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: "Revert"
                onClicked: page.answer("revert")
            }
            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: "Keep"
                on: true
                onClicked: page.answer("keep")
            }
        }
    }

    DriftCard {
        title: "Monitors"
        description: "Pick one for its settings; a change goes back after 10 s unless kept"

        DriftModuleNote {
            visible: !page.wired
        }
        DriftNote {
            visible: !!(page.message || page.blocked)
            kind: "warning"
            text: page.message || page.blocked
        }
        // The arrangement, dragged to change it (Arrange.qml).
        Arrange {
            page: page
        }
        // One row per monitor, folding open to its settings. The fold's rows read its own
        // monitor, so one that shuts keeps what it showed; a row stays while its monitor does.
        KeyedModel {
            id: monitorKeys
            source: page.monitors
            key: m => m.id_description
            keepLeaving: false
        }
        Repeater {
            id: monitorRows
            model: monitorKeys

            delegate: DriftRow {
                id: monitorRow
                required property string key
                required property int index
                readonly property var modelData: monitorKeys.values[key] ?? ({})
                readonly property var mon: modelData
                readonly property bool isOpen: modelData.id_description === page.openId
                readonly property alias fold: monitorFold
                width: parent?.width ?? 0
                clickable: true
                iconName: modelData.disabled ? "desktop_access_disabled" : isOpen ? "expand_less" : "monitor"
                text: Displays.title(page.monitors, page.monitors.indexOf(modelData))
                description: Displays.summary(modelData, page.monitors)
                onClicked: {
                    if (isOpen)
                        page.shut = true;
                    else
                        page.pick(modelData.id_description);
                }

                below: Fold {
                    id: monitorFold
                    open: monitorRow.isOpen
                    cfg: Ui.motion
                    width: parent.width

                    DriftNote {
                        readonly property string later: Displays.overridden(monitorRow.mon)
                        visible: page.wired && !!later
                        width: parent?.width ?? 0
                        kind: "warning"
                        text: later
                    }
                    Repeater {
                        model: Displays.controls(monitorRow.mon)

                        // Dropdowns: a monitor has any number of resolutions and rates.
                        delegate: DriftSelectRow {
                            required property var modelData
                            width: parent?.width ?? 0
                            enabled: page.ready
                            text: modelData.title
                            description: modelData.description ?? ""
                            options: modelData.options
                            value: modelData.options.find(o => o.current)?.value
                            onEdited: v => page.change(monitorRow.mon, modelData.key, v)
                        }
                    }
                    // Next to which monitor, on which side: one row per other monitor (dragging is above).
                    Repeater {
                        model: Displays.sides(monitorRow.mon, page.monitors)

                        // Segments like the rows above: below the name when the row is narrow.
                        delegate: DriftSegmentsRow {
                            required property var modelData
                            required property int index
                            width: parent?.width ?? 0
                            enabled: page.ready
                            text: index === 0 ? "Place next to " + modelData.title : modelData.title
                            description: index === 0 ? "Pick a side of the other monitor." : ""
                            model: modelData.options.map(o => o.label)
                            values: modelData.options.map(o => o.value)
                            value: modelData.options.find(o => o.current)?.value
                            onEdited: v => page.change(monitorRow.mon, "place", v)
                        }
                    }
                    // A dropdown: "Same as <monitor>" stays one line however many monitors there are.
                    DriftSelectRow {
                        readonly property var choices: Displays.pictures(monitorRow.mon, page.monitors)
                        visible: choices.length > 0 && !Displays.mirroredBy(monitorRow.mon, page.monitors).length
                        width: parent?.width ?? 0
                        enabled: page.ready
                        text: "Picture"
                        description: "Show its own picture or the same as another monitor"
                        options: choices.map(o => ({ label: o.label, value: o.value }))
                        value: choices.find(o => o.current)?.value
                        onEdited: v => page.change(monitorRow.mon, "mirror", v)
                    }
                    DriftRow {
                        id: power
                        readonly property string stays: Displays.staysOn(monitorRow.mon, page.monitors)
                        width: parent?.width ?? 0
                        iconName: monitorRow.mon.disabled ? "desktop_access_disabled" : "power_settings_new"
                        text: monitorRow.mon.disabled ? "Off" : "On"
                        description: monitorRow.mon.disabled ? "Its last mode, right of the others." : stays || (monitorRow.mon.id_description === page.focused ? "This window moves to another monitor; answer there." : "")

                        PillButton {
                            anchors.verticalCenter: parent.verticalCenter
                            text: monitorRow.mon.disabled ? "Turn on" : "Turn off"
                            enabled: page.ready && (!!monitorRow.mon.disabled || !power.stays)
                            onClicked: page.change(monitorRow.mon, "power", monitorRow.mon.disabled ? "on" : "off")
                        }
                    }
                }
            }
        }
    }

    DriftCard {
        visible: (page.profiles?.choices ?? []).length > 0
        title: "Profiles"
        description: "A set of monitors gets its arrangement back when it is connected"

        Repeater {
            model: Displays.profileRows(page.profiles)

            delegate: DriftRow {
                id: choice
                required property var modelData
                width: parent?.width ?? 0
                iconName: modelData.inUse ? "check_circle" : "radio_button_unchecked"
                text: modelData.label
                description: (modelData.inUse ? "In use. " : "") + modelData.subtitle

                PillButton {
                    anchors.verticalCenter: parent?.verticalCenter
                    visible: !choice.modelData.inUse
                    enabled: page.ready
                    text: "Use"
                    onClicked: page.useProfile(choice.modelData.name)
                }
                PillButton {
                    anchors.verticalCenter: parent?.verticalCenter
                    visible: choice.modelData.inUse && !choice.modelData.stored
                    enabled: page.ready
                    text: "Save"
                    onClicked: page.saveProfile("")
                }
                PillButton {
                    anchors.verticalCenter: parent?.verticalCenter
                    visible: choice.modelData.removable
                    enabled: page.ready
                    text: "Remove"
                    onClicked: page.forgetProfile(choice.modelData.name)
                }
            }
        }
        DriftFieldRow {
            width: parent?.width ?? 0
            enabled: page.ready
            text: "New profile"
            description: "Saves what the monitors show now under this name"
            placeholderText: "Name, e.g. Presenting"
            maximumLength: 40
            onAccepted: v => {
                const name = v.trim();
                if (name && name !== "Standard") {
                    page.saveProfile(name);
                    value = "";
                }
            }
        }
    }

    DriftCard {
        title: "More"
        description: page.arrangeBlock || "In nwg-displays, wait for its question; no apply during an HDR game"
        visible: page.arrangeBlock !== "" || page.wired

        DriftAction {
            visible: page.arrangeBlock === "" && page.wired
            iconName: "display_settings"
            text: "Arrange displays"
            description: "nwg-displays, beyond dragging here; a change goes back unless kept"
            command: L.command([page.tool], "page", "displays")
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftWorkspaces" }
    }
}
