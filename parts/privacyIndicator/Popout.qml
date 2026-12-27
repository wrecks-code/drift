import QtQuick
import "../../kit/services"
import "../../kit/bar"
import "../../kit/qs"

// drift · Privacy Indicator's app list (the popout's content): each app recording, with what it
// uses, named by Procs, in the popouts' PopoutColumn. Host-free.
PopoutColumn {
    id: popout

    property var look: ({})
    property Recording recording: null

    // The list itself (the headless test reads its rows).
    readonly property alias list: procs

    ProcList {
        id: procs
        width: parent.width
        look: popout.look
        meters: false
        columns: [""]
        // Names that turn out to be the same app share a row.
        rows: {
            const by = new Map();
            for (const r of recording?.apps ?? []) {
                const a = Procs.app(0, r.name);
                const row = by.get(a.name.toLowerCase()) ?? { name: a.name, icon: a.icon, kinds: [] };
                for (const k of r.kinds)
                    if (!row.kinds.includes(k))
                        row.kinds.push(k);
                by.set(a.name.toLowerCase(), row);
            }
            return Array.from(by.values()).map(r => ({ name: r.name, icon: r.icon, values: [r.kinds.join(" · ")] }));
        }
        emptyText: "No app is recording"
        emptyIcon: "privacy_tip"
    }
}
