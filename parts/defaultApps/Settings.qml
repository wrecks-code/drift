import QtQuick
import Quickshell
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D

// Default Apps: everything goes through drift-default-apps, which reads the system's files each
// time the page opens (~/.config/mimeapps.list and the rest in XDG order, xdg-terminals.list) and
// writes a choice there. Drift's settings file holds nothing of it.
DriftPage {
    id: page
    store: "driftDefaultApps"
    defaults: D.defaults

    readonly property string tool: Paths.tool("drift-default-apps")
    property var state: ({ kinds: [], terminalTool: true })
    // The kind whose apps are listed below its row ("" = none).
    property string open: ""

    // One row per kind, and under the open one a row per app that claims it.
    readonly property var rows: {
        const out = [];
        for (const k of state.kinds) {
            out.push({ kind: k, app: null });
            if (k.id === open) {
                const names = k.options.map(o => o.name);
                for (const o of k.options)
                    out.push({ kind: k, app: o, twin: names.filter(n => n === o.name).length > 1 });
            }
        }
        return out;
    }


    function subtitleOf(k) {
        if (k.id === "terminal" && !state.terminalTool)
            return "xdg-terminal-exec is not installed, so apps that run in a terminal do not follow this";
        if (k.current)
            return k.current.name + (k.others.length ? "  ·  some file types open in another app; pick it again for all" : "");
        if (k.fallback)
            return "Not chosen  ·  opens in " + k.fallback.name;
        return k.options.length ? "Not chosen" : "No installed app opens this";
    }

    function choose(kind, appId) {
        helper.change([tool, "set", kind, appId]);
    }

    readonly property DriftHelper helper: DriftHelper {
        command: [page.tool, "list"]
        onAnswered: data => page.state = data
        onChanged: code => {
            if (code === 0)
                page.open = "";
        }
    }

    DriftCard {
        description: "The app that opens each kind of link and file, in every app"

        Repeater {
            model: page.rows

            delegate: DriftRow {
                id: row
                required property var modelData
                readonly property var kind: modelData.kind
                readonly property var app: modelData.app
                readonly property bool isKind: app === null
                readonly property var shownApp: isKind ? (kind.current ?? kind.fallback) : app
                readonly property bool chosen: !isKind && kind.current?.id === app.id

                width: parent?.width ?? 0
                paddingH: isKind ? Ui.rowPaddingH : Ui.rowPaddingH + Ui.iconL + Ui.spaceL
                text: isKind ? kind.name : app.name
                description: isKind ? page.subtitleOf(kind) : chosen ? "In use" : modelData.twin ? app.id.replace(/\.desktop$/, "") : ""
                iconName: shownApp ? "" : kind.icon
                clickable: isKind ? kind.options.length > 0 : !chosen
                onClicked: {
                    if (isKind)
                        page.open = page.open === kind.id ? "" : kind.id;
                    else
                        page.choose(kind.id, app.id);
                }

                // The kit's app icon: without a picture, the app's first letter.
                leading: AppIcon {
                    visible: row.shownApp !== null
                    size: Ui.iconL
                    source: row.shownApp ? IconFiles.entrySource(row.shownApp.icon) : ""
                    name: row.shownApp?.name ?? ""
                }

                DriftIcon {
                    visible: row.isKind ? row.kind.options.length > 0 : row.chosen
                    name: row.isKind ? (page.open === row.kind.id ? "expand_less" : "expand_more") : "check"
                    color: row.isKind ? Ui.surfaceVariantText : Ui.primary
                }
            }
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftHypr"; description: "The keys that open the terminal and the file manager" }
        DriftLink { to: "driftCalendar"; description: "A command the Calendar button runs instead of the calendar app" }
    }
}
