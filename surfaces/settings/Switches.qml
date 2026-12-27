import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"
import "kit/qs/settings.js" as DS
import "kit/bar/layout.js" as Layout
import "parts/bar/defaults.js" as BarD

// What is on and off on this machine, for the settings app's switches.
// - Desktop parts (part.json `optional`): off = listed in ~/.config/drift/off; switching runs
//   `drift parts on|off <id>`, which also enables or disables the part's service and units.
// - Bar widgets, built-in and drop-in: on = somewhere in the Drift bar's layout (drift · Bar's
//   left/center/right); switching on puts one back where the default layout has it.
Item {
    id: root

    readonly property string drift: Paths.tool("drift")
    readonly property string offPath: Paths.config + "/off"

    // ---- desktop parts
    property var off: []
    // The part being switched, and what went wrong last time ("" = nothing).
    property string busy: ""
    property string error: ""
    // The part switched last: whose error it is.
    property string last: ""

    function isOff(partId) {
        return off.includes(partId);
    }
    function setPart(partId, on) {
        if (busy !== "")
            return;
        busy = partId;
        last = partId;
        error = "";
        proc.command = [drift, "parts", on ? "on" : "off", partId];
        proc.running = true;
    }

    // What a part that can be off says beside its switch: that it is being switched, or that it is
    // off and what that means, with who uses it; "" while it is on.
    function words(entry) {
        if (!entry?.optional)
            return "";
        if (busy === entry.part)
            return "Switching…";
        if (!isOff(entry.part))
            return "";
        const users = entry.usedBy ?? [];
        const note = entry.offNote || "Off on this machine";
        return users.length === 0 ? note : note.replace(/[.!?]?$/, ".") + " Used by " + users.join(", ");
    }
    function failed(entry) {
        return !!entry?.optional && error !== "" && busy === "" && last === entry.part;
    }

    LiveFile {
        id: offFile
        path: root.offPath
        onRead: text => root.off = text.split("\n").map(l => l.split("#")[0].trim()).filter(l => l !== "")
        onGone: root.off = []
    }

    Process {
        id: proc
        stdout: StdioCollector {
            id: out
        }
        stderr: StdioCollector {
            id: err
        }
        onExited: code => {
            if (code !== 0)
                root.error = (out.text + err.text).split("\n").filter(l => l.startsWith("FAIL")).map(l => l.replace(/^FAIL\s+/, "")).join("; ") || "drift parts failed (exit " + code + ")";
            root.busy = "";
            offFile.reload();
        }
    }

    // ---- bar widgets
    readonly property var stored: DriftSettings.store("driftBar")
    readonly property var layout: Layout.read(DS.read(stored, BarD.defaults))
    readonly property var home: Layout.read(BarD.defaults)
    readonly property var zoneNames: ({ left: "Left", center: "Centre", right: "Right" })

    // Every bar widget: the built-in ones (the bar's own and the widget parts, kit/bar/layout.js)
    // and the drop-ins. { id, name, icon, page, dropIn }
    readonly property var widgets: Layout.widgets(Parts.list).map(w => Object.assign({ dropIn: false }, w)).concat(UserWidgets.list.map(w => ({
                id: w.id,
                name: w.name,
                icon: w.icon,
                page: w.storeId,
                dropIn: true,
                zone: w.zone
            })))

    function widgetFor(page) {
        return widgets.find(w => w.page === page && w.page !== "driftBar") ?? null;
    }
    function zoneOf(widgetId) {
        return Layout.zoneOf(layout, widgetId);
    }
    function where(widgetId) {
        const z = zoneOf(widgetId);
        return z === "" ? "Off" : "On the bar, " + zoneNames[z].toLowerCase();
    }
    function setWidget(widgetId, on) {
        const w = widgets.find(x => x.id === widgetId);
        const next = on ? Layout.turnOn(layout, widgetId, home, w?.zone ?? "right") : Layout.move(layout, widgetId, "unused", 0);
        const changed = Layout.changes(layout, next);
        DriftSettings.setMany(Object.keys(changed).map(k => ["driftBar", k, changed[k]]));
    }
}
