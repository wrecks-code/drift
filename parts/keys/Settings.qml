import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit"
import "../../kit/motion"
import "../../kit/qs"
import "defaults.js" as D
import "keys.js" as K

// Keys: every function a key has, by category, with its keys as caps beside it, searchable,
// with where it comes from (`drift keys --json`, bin/drift_lib/keys.py). Keys added here are this page's setting `binds`; Hyprland can't
// read the settings store, so every change runs `drift apply --reload`: it writes
// ~/.config/drift/keys-settings.lua, which hypr/drift/keys.lua binds after Drift's own keys. Keys in
// the user's own Lua are listed with their file and line, never written.
DriftPage {
    id: page
    store: "driftKeys"
    defaults: D.defaults

    readonly property DriftApply applier: DriftApply {
        page: page
        onFinished: page.query.refresh()
    }
    readonly property string drift: Paths.tool("drift")

    // `drift keys --json`.
    property var listing: ({ live: true, binds: [], conflicts: [], problems: [] })
    readonly property bool loaded: query.loaded
    property string search: ""
    readonly property var own: page.v("binds") || []
    readonly property var shown: K.filter(listing.binds, search)
    readonly property var rows: K.rows(shown)
    readonly property var groups: K.sections(rows)

    // The open editor: "" none, "new" the Add row's, else the id of the row it is under (keys.js rows).
    property string editing: ""
    // What it holds: the page entry it changes (-1: a new one), the key, the action and its argument.
    property int editIndex: -1
    property var editKey: ({ key: "", mods: [] })
    property string editAction: "app"
    property string editArg: ""
    property string editAppName: ""
    property string editDescription: ""
    readonly property var editBind: ({ key: K.spec(editKey), action: editAction, arg: editArg })
    readonly property string editProblem: K.problem(editBind)
    readonly property var editClashes: K.clashes(listing.binds, K.spec(editKey), editIndex)

    // The shortcuts apps registered through the portal, asked when the editor picks "App
    // shortcut": an app registers its own when it starts, so the list is read each time.
    property var appShortcuts: []
    readonly property Process shortcutQuery: Process {
        command: ["hyprctl", "globalshortcuts", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    page.appShortcuts = K.appShortcuts(JSON.parse(this.text));
                } catch (e) {
                    page.appShortcuts = [];
                }
            }
        }
    }
    onEditActionChanged: {
        if (editAction === "appShortcut")
            shortcutQuery.running = true;
    }
    function shortcutText(id) {
        const s = appShortcuts.find(x => x.id === id);
        return s ? (s.description || s.name) : "";
    }

    // Opens the editor: on the page entry `index`, on a key to take over (a Drift key, `spec`), or
    // empty (row "new").
    function edit(row, index, spec) {
        const b = index >= 0 ? own[index] : null;
        editing = row;
        editIndex = index;
        editKey = K.parse(b ? b.key : spec || "");
        editAction = b ? b.action : "app";
        editArg = b ? b.arg || "" : "";
        const app = b && b.action === "app" ? DesktopEntries.byId(b.arg) : null;
        editAppName = app ? app.name : b && b.action === "appShortcut" ? shortcutText(b.arg) : "";
        editDescription = b ? K.typed(b, editAppName) : "";
        editStarted();
    }

    function save() {
        if (editProblem !== "")
            return;
        const b = { key: K.spec(editKey), action: editAction, arg: K.action(editAction).arg === "" ? "" : editArg.trim(),
            description: editDescription.trim() };
        page.set("binds", K.put(own, editIndex, b));
        editing = "";
    }

    function remove(index) {
        page.set("binds", K.removeAt(own, index));
        editing = "";
    }

    readonly property DriftHelper query: DriftHelper {
        command: [page.drift, "keys", "--json"]
        onAnswered: data => page.listing = data
    }

    // The editor of one key, under the row it changes (or under Add a key).
    // A new edit: the editor's app search starts empty.
    signal editStarted

    readonly property Component editor: Component {
        Column {
            spacing: Ui.spaceS

            DriftRow {
                width: parent.width
                text: "Key"
                description: "Click the box and press the key"
                below: Column {
                    width: parent.width
                    spacing: Ui.spaceS

                    Rectangle {
                        id: capture
                        width: parent.width
                        height: Ui.rowMinHeight
                        radius: Ui.radiusS
                        color: Ui.surfaceContainerHighest
                        border.width: 1
                        border.color: Ui.outlineVariant
                        activeFocusOnTab: true
                        Accessible.role: Accessible.EditableText
                        Accessible.name: "Key"

                        FocusRing {
                            radius: capture.radius
                        }

                        KeyCaps {
                            visible: page.editKey.key !== "" || page.editKey.mods.length > 0
                            anchors.verticalCenter: parent.verticalCenter
                            x: Ui.spaceL
                            combos: [K.caps(K.shown(page.editKey)).concat(page.editKey.key ? [] : ["…"])]
                        }
                        DriftLabel {
                            visible: page.editKey.key === "" && page.editKey.mods.length === 0
                            anchors.fill: parent
                            anchors.leftMargin: Ui.spaceL
                            text: capture.activeFocus ? "Press a key" : "Click here, then press a key"
                            color: Ui.surfaceVariantText
                        }
                        TapHandler {
                            onTapped: capture.forceActiveFocus()
                        }
                        Keys.onPressed: e => {
                            const k = K.fromEvent(e.key, e.nativeScanCode, e.modifiers);
                            page.editKey = k.key ? k : { key: page.editKey.key, mods: k.mods };
                            e.accepted = true;
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: Ui.spaceL

                        Repeater {
                            model: ["SUPER", "CTRL", "ALT", "SHIFT"]

                            delegate: DriftRow {
                                id: modRow
                                required property string modelData
                                width: 150
                                text: K.SHOWN[modelData]
                                toggle: modSwitch

                                DriftSwitch {
                                    id: modSwitch
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: K.SHOWN[modRow.modelData]
                                    checked: page.editKey.mods.indexOf(modRow.modelData) >= 0
                                    onToggled: on => {
                                        const m = page.editKey.mods.filter(x => x !== modRow.modelData);
                                        page.editKey = { key: page.editKey.key, mods: on ? m.concat([modRow.modelData]) : m };
                                    }
                                }
                            }
                        }
                    }
                }
            }
            DriftNote {
                width: parent.width
                visible: page.editClashes.length > 0
                kind: "warning"
                text: page.editClashes.map(c => (c.source === "drift" ? "Drift's key now (" + (c.description || "no description") + "): yours takes its place."
                    : c.source === "config" ? "Also bound in " + c.where + (c.description ? " (" + c.description + ")" : "") + ": Hyprland runs both; change it there."
                    : c.source === "page" ? "Already added here (" + c.description + "): saving replaces it."
                    : "Also bound by your config (" + (c.description || "no description") + "): Hyprland runs both.")).join("  ")
            }
            DriftSelectRow {
                width: parent.width
                text: "Does"
                options: K.kinds.map(k => ({ label: k, value: k }))
                value: K.action(page.editAction)?.kind ?? "App"
                onEdited: v => {
                    page.editAction = K.ofKind(v)[0].id;
                    page.editArg = "";
                }
            }
            DriftSelectRow {
                width: parent.width
                visible: K.ofKind(K.action(page.editAction)?.kind ?? "").length > 1
                text: K.action(page.editAction)?.kind ?? ""
                options: K.ofKind(K.action(page.editAction)?.kind ?? "").map(a => ({ label: a.name, value: a.id }))
                value: page.editAction
                onEdited: v => page.editAction = v
            }
            DriftAppSearch {
                id: appPicker
                width: parent.width
                visible: page.editAction === "app"
                text: page.editArg ? "App: " + (page.editAppName || page.editArg) : "App"
                description: "Search the installed apps and pick one"
                current: page.editArg
                Connections {
                    target: page
                    function onEditStarted() {
                        appPicker.clear();
                    }
                }
                onPicked: entry => {
                    page.editArg = entry.id;
                    page.editAppName = entry.name;
                }
            }
            // App shortcut: what the running apps registered; the key presses and lets go of it.
            DriftEmpty {
                width: parent.width
                visible: page.editAction === "appShortcut" && page.appShortcuts.length === 0
                text: "No app has registered a shortcut. Start the app, then pick it here"
            }
            Repeater {
                model: page.editAction === "appShortcut" ? page.appShortcuts : []

                delegate: DriftRow {
                    required property var modelData
                    width: parent?.width ?? 0
                    iconName: page.editArg === modelData.id ? "check" : "add"
                    text: modelData.description || modelData.name
                    description: modelData.app + ": held keys work too (push-to-talk)"
                    clickable: true
                    onClicked: {
                        page.editArg = modelData.id;
                        page.editAppName = modelData.description || modelData.name;
                    }
                }
            }
            DriftField {
                width: parent.width
                visible: page.editAction === "command" || page.editAction === "workspace" || page.editAction === "moveToWorkspace"
                label: page.editAction === "command" ? "Command" : "Workspace"
                description: page.editAction === "command" ? "Runs through the shell, like a line in a terminal" : "A number like 3, or a name from the Workspaces page like web"
                placeholderText: page.editAction === "command" ? "foot -e htop" : "3"
                text: page.editArg
                onTextEdited: page.editArg = text
            }
            DriftField {
                width: parent.width
                label: "Description"
                description: "Shown in this list and in Hyprland's; empty: what it does"
                placeholderText: K.describe(page.editBind, page.editAppName)
                text: page.editDescription
                onTextEdited: page.editDescription = text
            }
            DriftRow {
                width: parent.width
                iconName: page.editProblem === "" ? "check" : "info"
                text: page.editProblem === "" ? (page.editIndex >= 0 ? "Save" : "Add this key") : page.editProblem
                description: page.editProblem === "" ? "Works at once" : ""
                clickable: page.editProblem === ""
                onClicked: page.save()

                DriftIconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "close"
                    text: "Cancel"
                    onClicked: page.editing = ""
                }
            }
        }
    }

    DriftCard {
        description: "Every key Hyprland has now; click one to put something else on it"

        DriftNote {
            visible: page.listing.problems.length > 0
            kind: "warning"
            text: page.listing.problems.join("  ")
        }
        DriftRow {
            width: parent?.width ?? 0
            below: DriftField {
                width: parent.width
                iconName: "search"
                placeholderText: "Search functions and keys"
                onTextEdited: page.search = text
            }
        }
        DriftEmpty {
            visible: page.loaded && page.search !== "" && page.shown.length === 0
            text: "No matches"
        }
        DriftRow {
            width: parent?.width ?? 0
            iconName: "add"
            text: "Add a key"
            description: "An app, a command, a Drift panel, a window or workspace action"
            clickable: page.editing !== "new"
            onClicked: page.edit("new", -1, "")
            below: Fold {
                id: editorFold1
                open: page.editing === "new"
                cfg: Ui.motion
                width: parent.width

                Loader {
                    width: parent.width
                    active: editorFold1.open || editorFold1.moving
                    sourceComponent: page.editor
                }
            }
        }
    }

    // One card per category, one row per function: its name, where it comes from, its keys as caps.
    Repeater {
        model: page.groups

        delegate: DriftCard {
            id: group
            required property string modelData
            title: modelData

            // Keyed by function: a key added or changed leaves the other rows' folds.
            KeyedModel {
                id: groupRows
                source: page.rows.filter(r => r.section === group.modelData)
                key: r => r.id
                keepLeaving: false
            }
            Repeater {
                model: groupRows

                delegate: DriftRow {
                    id: row
                    required property string key
                    readonly property var modelData: groupRows.values[key] ?? ({ id: "", section: "", name: "", binds: [] })
                    readonly property var target: K.editable(modelData)
                    readonly property var added: modelData.binds.filter(b => b.source === "page")[0] ?? null
                    readonly property bool twice: modelData.binds.some(b => page.listing.conflicts.indexOf(b.id) >= 0)
                    width: parent?.width ?? 0
                    text: modelData.name
                    description: [K.rowSubtitle(modelData), twice ? "Bound more than once" : ""].filter(s => s !== "").join("  ·  ")
                    // A click edits the key: one added here, or Drift's (yours to take over).
                    clickable: target !== null && page.editing !== modelData.id
                    onClicked: page.edit(modelData.id, target.source === "page" ? target.page : -1, target.source === "page" ? "" : target.spec)
                    Accessible.name: modelData.name + ": " + modelData.binds.map(b => K.caps(b).join(" + ")).join(" or ")

                    // The keys take at most a bit under half the row; the name keeps the rest.
                    KeyCaps {
                        id: caps
                        anchors.verticalCenter: parent.verticalCenter
                        // A bit under half the row; up to 65% where a key would break otherwise.
                        maxWidth: Math.max(120, Math.max(row.width * 0.45, Math.min(caps.widestLine, row.width * 0.65)) - (row.added !== null ? Ui.iconButtonSize + Ui.spaceS : 0))
                        combos: row.modelData.binds.map(b => K.caps(b))
                    }
                    DriftRemoveButton {
                        visible: row.added !== null
                        anchors.verticalCenter: parent.verticalCenter
                        onConfirmed: page.remove(row.added.page)
                    }

                    below: Fold {
                        id: editorFold2
                        open: page.editing === row.modelData.id
                        cfg: Ui.motion
                        width: parent.width

                        Loader {
                            width: parent.width
                            active: editorFold2.open || editorFold2.moving
                            sourceComponent: page.editor
                        }
                    }
                }
            }
            DriftNote {
                readonly property int twice: page.rows.filter(r => r.section === group.modelData && r.binds.some(b => page.listing.conflicts.indexOf(b.id) >= 0)).length
                kind: "warning"
                visible: twice > 0
                text: twice === 1 ? "One key here is bound more than once" : twice + " keys here are bound more than once"
            }
        }
    }

    DriftCard {
        title: "Related"

        DriftLink { to: "driftHypr"; description: "Basic and more window keys: on or off" }
        DriftLink { to: "driftWorkspaces"; description: "The workspace keys and scrolling" }
        DriftLink { to: "driftInput"; description: "Keyboard layouts and the key that switches them" }
    }
}
