import QtQuick
import "../../kit"
import "../../kit/qs"
import "defaults.js" as D
import "../input/defaults.js" as InputD
import "../../kit/qs/settings.js" as DS
import "workspaces.js" as W

// Workspaces: which monitors get a block of workspace ids, in which order, and the keys that go
// with them. Hyprland can't read the settings store, so every change runs `drift apply --reload`:
// it writes ~/.config/drift/workspaces-settings.lua (loaded by hypr/drift/workspaces.lua).
DriftPage {
    id: page
    store: "driftWorkspaces"
    defaults: D.defaults

    readonly property DriftApply applier: DriftApply { page: page }

    // What Hyprland reports now, and what is stored.
    readonly property var monitors: live.monitors
    readonly property var conn: W.connected(monitors)
    readonly property var list: W.entries(page.v("monitors"))
    readonly property var problems: W.problems(list)
    readonly property bool focusFollowsMouse: DS.read(DriftSettings.store("driftInput"), InputD.defaults).followMouse !== 0

    // Entries without a usable description are not shown, but a save keeps them.
    readonly property var leftover: W.leftover(page.v("monitors"))

    function save(next) {
        page.set("monitors", next.concat(page.leftover));
    }

    readonly property HyprMonitors live: HyprMonitors {
    }

    DriftCard {
        title: "Workspace keys"
        description: "On a monitor listed below they stay in its own block"

        DriftToggle {
            page: page
            key: "scroll"
            description: "Super + Ctrl + wheel takes the window along"
        }
        DriftNote {
            visible: page.v("scroll") && !page.focusFollowsMouse
            kind: "warning"
            text: "The wheel acts on the focused monitor: focus does not follow the mouse"
        }
        DriftLink {
            visible: page.v("scroll") && !page.focusFollowsMouse
            to: "driftInput"
            description: "Focus follows the mouse is set there"
        }
        DriftToggle {
            page: page
            key: "keys"
            description: "Super + Page Up / Page Down and Super + 1…9"
        }
        DriftToggle {
            page: page
            key: "swapKeys"
            description: {
                const pairs = W.swapPairs(page.list, page.conn);
                return pairs.length === 0 ? "Needs two listed monitors" : pairs.map(p => `${p.key}: ${p.text}`).join("\n");
            }
        }
    }

    DriftCard {
        title: "Monitors"
        description: "A listed monitor keeps its own block of workspaces"

        DriftMonitors {
            page: page
            custom: true
            customChecked: mon => page.list.some(e => W.matches(e, mon))
            customMissing: page.list.filter(e => !page.conn.some(m => W.matches(e, m))).map(e => ({ label: W.modelOf(e.desc), id: e.desc }))
            onMonitorToggled: (mon, on) => page.save(on ? W.add(page.list, mon) : W.remove(page.list, mon))
            onMonitorForgotten: id => page.save(page.list.filter(e => e.desc !== id))
        }
    }

    DriftCard {
        id: blocks
        title: "Workspace blocks"
        description: "Drag to change the order; the order sets the workspace ids"

        DriftEmpty {
            visible: page.list.length === 0
            text: "No monitor listed: the keys use Hyprland's own workspaces"
        }
        DriftNote {
            visible: page.leftover.length > 0
            kind: "warning"
            text: page.leftover.length + " stored entr" + (page.leftover.length === 1 ? "y has" : "ies have") + " no usable description: not shown and ignored by drift apply, kept in settings.json."
        }
        DriftNote {
            visible: page.problems.length > 0
            kind: "warning"
            text: page.problems.map(p => `"${p.name}" on ${W.title(page.list[p.index], page.conn)} ${p.why}: it is left out.`).join("  ")
        }

        DriftReorderList {
            id: blockList
            width: parent.width
            model: page.list
            resets: page.resets
            resetKeys: ["monitors"]
            onReordered: indices => page.save(W.reorder(page.list, indices))

            delegate: DriftReorderRow {
                id: row
                required property var modelData
                readonly property var e: modelData
                readonly property bool here: W.monitorOf(e, page.conn) !== null

                reorderList: blockList
                rowColor: blocks.rowColor
                text: W.title(e, page.conn)
                description: W.range(index, e) + (here ? "" : "  ·  not connected right now")
                textColor: here ? Ui.surfaceText : Ui.surfaceVariantText

                DriftRemoveButton {
                    anchors.verticalCenter: parent.verticalCenter
                    onConfirmed: page.save(W.removeAt(page.list, row.index))
                }

                below: Flow {
                    width: parent.width
                    spacing: Ui.spaceM

                    DriftList {
                        width: 280
                        text: "Names before the default"
                        description: "Left to right, the last one right before the default"
                        value: row.e.namesBefore
                        onEdited: v => page.save(W.update(page.list, row.index, { namesBefore: v }))
                    }
                    DriftList {
                        width: 280
                        text: "Workspace names"
                        description: "From the default on, like web, ide; Enter adds it"
                        value: row.e.names
                        onEdited: v => page.save(W.update(page.list, row.index, { names: v }))
                    }
                    DriftList {
                        width: 280
                        text: "Keep when empty"
                        description: "Names from above, like notes"
                        value: row.e.keep
                        onEdited: v => page.save(W.update(page.list, row.index, { keep: v }))
                    }
                    DriftField {
                        width: 120
                        // The real workspace id, stored as its place in the block.
                        label: "Default"
                        description: W.firstId(row.index) + "–" + (W.firstId(row.index) + W.BLOCK - 1)
                        text: String(W.defaultId(row.index, row.e))
                        validator: IntValidator { bottom: W.firstId(row.index); top: W.firstId(row.index) + W.BLOCK - 1 }
                        onEditingFinished: {
                            const n = W.positionOf(row.index, parseInt(text));
                            if (!isNaN(n) && n >= 1 && n <= W.BLOCK && n !== row.e.default)
                                page.save(W.update(page.list, row.index, { default: n }));
                            else
                                text = String(W.defaultId(row.index, row.e));
                        }
                    }
                    DriftToggleRow {
                        width: 280
                        text: "Keep the default workspace"
                        checked: row.e.persistent
                        onEdited: on => page.save(W.update(page.list, row.index, { persistent: on }))
                    }
                }
            }
        }
    }

    DriftCard {
        title: "After the last window"
        description: "When a listed monitor's workspace has no windows left"

        DriftToggle {
            page: page
            key: "toWindows"
            description: "Off: the monitor stays, or goes to its default workspace (next row)"
        }
        DriftToggle {
            page: page
            key: "backToDefault"
            description: "The empty one goes away; the default and kept ones stay"
        }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false

        DriftMonitors {
            page: page
            key: "startMonitor"
            single: true
            choices: page.list.map(e => ({ desc: e.desc, label: W.title(e, page.conn) }))
            visible: page.list.length > 0
            text: "Monitor at login"
        }
        DriftText {
            page: page
            key: "startWorkspace"
            description: "A name from the blocks or an id; empty: where Hyprland puts it"
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftInput"; description: "Focus follows the mouse, layouts, pointer and touchpad" }
        DriftLink { to: "driftDisplays" }
        DriftLink { to: "driftHypr"; description: "The basic window keys" }
        DriftLink { to: "driftGames" }
        DriftLink { to: "driftKeys"; description: "Every key, and keys of your own" }
    }
}
