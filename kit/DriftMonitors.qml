import QtQuick
import "qs"
import "qs/monitors.js" as Mon

// "Show on": the one row for choosing monitors (docs/STANDARDS.md → Settings). Focused monitor /
// All monitors / These monitors, then a switch per connected monitor and one per stored monitor
// that is not connected now. `page`, `key` (its default in defaults.js: "focused" or "all"),
// `modes`: the choices this page offers, in this order (the bar leaves out "focused"). The value
// and how a surface reads it: kit/qs/monitors.js. Its rows paint their own backgrounds in the
// card's colour, so in a card it takes a transparent slot, like DriftReorderList. The card's title
// says "Show on"; the row says what it picks, "Monitors".
// `single`: one monitor instead of a set (Games, Workspaces' "Monitor at login"): one row with
// Focused monitor and each monitor, stored as "" or that monitor's description; a stored one that
// is not connected now stays a choice of its own. `choices` ([{ desc, label }]) narrows the
// monitors offered (Workspaces: only the listed ones); `storedMissing` is for the page's text.
// `byKey` tells two identical monitors apart ("<desc>" and "<desc> #2", Wallpaper); `firstLabel`
// names the "" choice. `writes: false`: the page keeps the value itself (`value` is bound to it,
// `chosen(value)` hands the change, Wallpaper's picture target). `custom`: the page stores its
// own list of monitors (Workspaces' blocks): no mode row, a switch per connected monitor
// (`customChecked(monitor)`, `monitorToggled(monitor, on)`) and per stored one that is not
// connected (`customMissing`: { label, id }, `monitorForgotten(id)`).
Item {
    id: root

    required property var page
    property string key: "monitors"
    property var modes: Mon.MODES
    property string text: "Monitors"
    // The card's row colour (DriftCard.rowColor): the rows paint themselves.
    property color rowColor: Ui.rowColor
    property string description: ""
    property bool single: false
    property var choices: null
    property bool byKey: false
    property string firstLabel: "Focused monitor"
    property bool writes: true
    property bool custom: false
    property var customChecked: mon => false
    property var customMissing: []
    signal chosen(var value)
    signal monitorToggled(var monitor, bool on)
    signal monitorForgotten(string id)

    readonly property bool isSettingsRow: true
    readonly property bool transparentSlot: true
    readonly property bool firstInGroup: parent?.isSettingsGroupHost ? parent.isEdge(root, true) : true
    readonly property bool lastInGroup: parent?.isSettingsGroupHost ? parent.isEdge(root, false) : true

    // What Hyprland reports now (refreshed while the row shows), and what is stored.
    readonly property var monitors: live.monitors
    readonly property var conn: Mon.connected(monitors)
    readonly property string focused: (monitors.find(m => m.focused) ?? {}).name ?? ""
    property var value: page.v(key)
    readonly property string mode: Mon.mode(value)
    readonly property var missing: custom ? customMissing : !single && mode === "these" ? Mon.missing(value, conn) : []
    readonly property bool listShown: custom || (!single && mode === "these")
    readonly property var offered: choices ?? (byKey ? conn.map(c => ({ desc: c.key, label: c.label })) : Mon.singleChoices(conn))
    readonly property var pick: Mon.singlePick(value, offered)
    readonly property bool storedMissing: single && pick.missing
    readonly property bool noneReported: listShown && conn.length === 0
    readonly property int head: custom ? 0 : 1
    readonly property int count: head + (listShown ? conn.length + missing.length + (noneReported ? 1 : 0) : 0)

    readonly property var labels: ({ focused: "Focused monitor", all: "All monitors", these: "These monitors" })

    function radius(i, top) {
        const edge = top ? i === 0 && firstInGroup : i === count - 1 && lastInGroup;
        return edge ? Ui.groupOuterRadius : Ui.groupInnerRadius;
    }

    function choose(v) {
        if (writes)
            page.set(key, v);
        chosen(v);
    }
    function pickMode(m) {
        if (m === mode)
            return;
        page.set(key, m === "these" ? Mon.start(conn, focused) : m);
    }

    width: parent?.width ?? 0
    implicitHeight: rows.implicitHeight
    height: implicitHeight

    readonly property HyprMonitors live: HyprMonitors {
        running: root.visible
    }

    Column {
        id: rows
        width: parent.width
        spacing: Ui.groupGap

        DriftSegmentsRow {
            visible: !root.custom && !root.single
            text: root.text
            description: root.description
            model: root.modes.map(m => root.labels[m])
            values: root.modes
            value: root.mode
            fallbackValue: Mon.mode(root.page?.defaults[root.key])
            onEdited: v => root.pickMode(v)
            resets: root.writes ? root.page.resets : null
            resetKeys: root.writes ? [root.key] : []
            rowColor: root.rowColor
            topRadius: root.radius(0, true)
            bottomRadius: root.radius(0, false)
        }

        // One monitor by its name: a list as long as there are monitors, with long names.
        DriftSelectRow {
            visible: !root.custom && root.single
            text: root.text
            description: root.description
            options: [{ label: root.firstLabel, value: "" }].concat(root.offered.map(c => ({ label: c.label, value: c.desc }))).concat(root.pick.missing ? [{ label: root.pick.value + " (not connected)", value: root.pick.value }] : [])
            value: root.pick.value
            fallbackValue: ""
            onEdited: v => root.choose(v)
            resets: root.writes ? root.page.resets : null
            resetKeys: root.writes ? [root.key] : []
            rowColor: root.rowColor
            topRadius: root.radius(0, true)
            bottomRadius: root.radius(0, false)
        }

        Repeater {
            model: root.listShown ? root.conn : []

            delegate: DriftToggleRow {
                required property var modelData
                required property int index
                text: modelData.label
                description: modelData.desc
                checked: root.custom ? root.customChecked(modelData) : Mon.isPicked(root.value, root.conn, modelData)
                onEdited: on => root.custom ? root.monitorToggled(modelData, on) : root.page.set(root.key, Mon.toggle(root.value, root.conn, modelData, on))
                rowColor: root.rowColor
                topRadius: root.radius(root.head + index, true)
                bottomRadius: root.radius(root.head + index, false)
            }
        }

        Repeater {
            model: root.missing

            delegate: DriftToggleRow {
                required property var modelData
                required property int index
                text: root.custom ? modelData.label : modelData
                description: "Not connected"
                checked: true
                onEdited: root.custom ? root.monitorForgotten(modelData.id) : root.page.set(root.key, Mon.forget(root.value, modelData))
                rowColor: root.rowColor
                topRadius: root.radius(root.head + root.conn.length + index, true)
                bottomRadius: root.radius(root.head + root.conn.length + index, false)
            }
        }

        DriftEmpty {
            visible: root.noneReported
            iconName: "desktop_access_disabled"
            text: "No monitor reported (Hyprland is not running?)"
            rowColor: root.rowColor
            topRadius: root.radius(root.count - 1, true)
            bottomRadius: root.radius(root.count - 1, false)
        }
    }
}
