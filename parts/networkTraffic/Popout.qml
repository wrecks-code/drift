import QtQuick
import "../../kit/services"
import "../../kit/bar"
import "../../kit/qs"
import "net.js" as N

// drift · Network Traffic's app list (the popout's content): which apps move the traffic, from
// the Traffic service's per-app rates, named by Procs. Host-free; the host sets `active` while
// its popout shows. The list sits in the popouts' PopoutColumn.
PopoutColumn {
    id: popout

    property var look: ({})
    property Net net: null
    property bool active: false
    readonly property string unit: net?.unitText ?? ""

    function rate(kb) {
        return net.fmt(N.kbToMbit(kb));
    }

    // The list itself (the headless test reads its rows).
    readonly property alias list: procs

    ProcList {
        id: procs
        width: parent.width
        look: popout.look
        settleMs: 5000
        measuring: Traffic.appBlocks < 2 && error === ""
        // Down and up count the same: neither is the quiet one.
        equalColumns: true
        // Unit on every value, as in the Performance popout.
        columns: ["↓ 00.0 " + popout.unit, "↑ 00.0 " + popout.unit]
        rows: {
            if (!popout.active || !popout.net)
                return [];
            const groups = Procs.group(Traffic.apps.filter(p => p.pid > 0), ["down", "up"], g => g.down + g.up, 6).map(g => Object.assign(g, { sum: g.down + g.up })).filter(g => popout.rate(g.sum) !== "0.0");
            const top = groups.length ? groups[0].sum : 1;
            return groups.map(g => ({
                        name: g.name,
                        icon: g.icon,
                        values: ["↓ " + popout.rate(g.down) + " " + popout.unit, "↑ " + popout.rate(g.up) + " " + popout.unit],
                        fraction: g.sum / top
                    }));
        }
        error: Traffic.appsError
        emptyText: Traffic.appBlocks < 2 ? "Measuring…" : "No app is sending or receiving"
        emptyIcon: Traffic.appBlocks < 2 ? "hourglass_empty" : "swap_vert"
    }

    // Parents and programs of the listed processes, for their app names and icons.
    ServiceRef {
        service: Procs
        active: popout.active
    }
}
