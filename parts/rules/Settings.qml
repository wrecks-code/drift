import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit"
import "../../kit/motion"
import "../../kit/qs"
import "../../kit/qs/monitors.js" as Mon
import "defaults.js" as D
import "rules.js" as R

// Window Rules: the user's own rules per app (float or tile, size, centre, workspace, monitor, pin,
// opaque) in the setting `rules`; every change runs `drift apply --reload`, which writes
// ~/.config/drift/rules-settings.lua for hypr/drift/rules.lua. Rules in the user's own Lua are listed
// read-only (yours.py), as Settings → Keys lists keys bound there.
DriftPage {
    id: page
    store: "driftRules"
    defaults: D.defaults

    readonly property DriftApply applier: DriftApply { page: page }

    readonly property var own: Array.isArray(page.v("rules")) ? page.v("rules") : []
    readonly property var broken: R.broken(own)
    readonly property var screens: Mon.connected(live.monitors)
    // The rules in the user's own Lua (yours.py) and the open windows (Hyprland's clients).
    property var yours: []
    property var clients: []
    property string search: ""
    readonly property var matches: R.appChoices(search, clients, DesktopEntries.applications.values.map(a => ({ id: a.id, name: a.name, startupClass: a.startupClass, noDisplay: a.noDisplay })))

    // The open editor: "" none, "new" the Add row's, else the index of the rule it changes (as text).
    property string editing: ""
    property int editIndex: -1
    property var form: R.fresh("")
    readonly property string formProblem: editing === "" ? "" : R.problem(form)
    readonly property var formScreens: R.screenChoices(screens, form.monitor || "")

    function setForm(patch) {
        form = Object.assign({}, form, patch);
    }

    function edit(index, app) {
        editIndex = index;
        form = index >= 0 ? R.form(own[index]) : R.fresh(app);
        editing = index >= 0 ? String(index) : "new";
    }

    function save() {
        if (formProblem !== "")
            return;
        const r = Object.assign({}, form, { app: form.app.trim(), title: form.title.trim(), workspace: form.workspace.trim() });
        page.set("rules", R.put(own, editIndex, r));
        editing = "";
        search = "";
        searchField.text = "";
    }

    function remove(index) {
        page.set("rules", R.removeAt(own, index));
        editing = "";
    }

    readonly property HyprMonitors live: HyprMonitors {
    }
    readonly property HyprQuery windows: HyprQuery {
        what: ["clients"]
        running: true
        onDone: r => {
            if (r)
                page.clients = r["clients"].filter(c => c.mapped !== false);
        }
    }
    readonly property Process query: Process {
        running: true
        command: ["python3", Qt.resolvedUrl("yours.py").toString().replace("file://", "")]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    page.yours = JSON.parse(text);
                } catch (e) {
                    page.yours = [];
                }
            }
        }
    }

    // The editor of one rule, under its row (or under the app picked in Add a rule).
    readonly property Component editor: Component {
        Column {
            spacing: Ui.spaceS

            DriftSegmentsRow {
                width: parent.width
                text: "Window"
                model: R.PLACES.map(p => p.label)
                values: R.PLACES.map(p => p.value)
                value: page.form.place
                onEdited: v => page.setForm({ place: v })
            }
            DriftSegmentsRow {
                width: parent.width
                visible: page.form.place === "float"
                text: "Size"
                model: R.SIZES.map(s => s.label)
                values: R.SIZES.map(s => s.value)
                value: page.form.size
                onEdited: v => page.setForm({ size: v })
            }
            DriftToggleRow {
                width: parent.width
                visible: page.form.place === "float"
                text: "Centre"
                checked: page.form.center === true
                onEdited: on => page.setForm({ center: on })
            }
            DriftToggleRow {
                width: parent.width
                visible: page.form.place === "float"
                text: "Pin on every workspace"
                checked: page.form.pin === true
                onEdited: on => page.setForm({ pin: on })
            }
            DriftField {
                width: parent.width
                label: "Workspace"
                description: "A number like 3, or a Workspaces page name; empty: where it opens"
                placeholderText: "3"
                text: page.form.workspace
                onTextEdited: page.setForm({ workspace: text })
            }
            DriftSelectRow {
                width: parent.width
                text: "Monitor"
                options: page.formScreens.map(c => ({ label: c.label, value: c.desc }))
                value: page.formScreens.some(c => c.desc === page.form.monitor) ? page.form.monitor : (page.formScreens.find(c => c.desc !== "" && c.desc.startsWith(page.form.monitor))?.desc ?? "")
                onEdited: v => page.setForm({ monitor: v })
            }
            DriftToggleRow {
                width: parent.width
                text: "Never see-through"
                description: "Ignores the app's own transparency"
                checked: page.form.opaque === true
                onEdited: on => page.setForm({ opaque: on })
            }
            DriftField {
                width: parent.width
                label: "Only when the title has"
                description: "Empty: every window of the app"
                text: page.form.title
                onTextEdited: page.setForm({ title: text })
            }
            DriftRow {
                width: parent.width
                iconName: page.formProblem === "" ? "check" : "info"
                text: page.formProblem === "" ? (page.editing === "new" ? "Add this rule" : "Save") : page.formProblem
                description: page.formProblem === "" ? "For windows that open from now on" : ""
                clickable: page.formProblem === ""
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
        title: "Rules"
        description: "Applied to an app's windows when they open; click one to change it"

        DriftNote {
            visible: page.broken.length > 0
            kind: "warning"
            text: "Not applied, the rules before stay: " + page.broken.join("; ")
        }
        DriftEmpty {
            visible: page.own.length === 0
            text: "No rules yet; add one below"
        }

        // Keyed by place and app: a rule added or removed leaves the other rows' folds.
        KeyedModel {
            id: ruleRows
            source: page.own.map((r, n) => ({ id: n + ":" + (r?.app ?? ""), index: n, rule: r }))
            key: e => e.id
            keepLeaving: false
        }
        Repeater {
            model: ruleRows

            delegate: DriftRow {
                id: ruleRow
                required property string key
                readonly property var modelData: ruleRows.values[key] ?? ({ index: -1, rule: {} })
                width: parent?.width ?? 0
                iconName: "select_window"
                text: ruleRow.modelData.rule?.app ?? ""
                description: R.subtitle(ruleRow.modelData.rule, page.screens)
                clickable: page.editing !== String(ruleRow.modelData.index)
                onClicked: page.edit(ruleRow.modelData.index, "")

                DriftRemoveButton {
                    anchors.verticalCenter: parent.verticalCenter
                    onConfirmed: page.remove(ruleRow.modelData.index)
                }

                below: Fold {
                    id: ruleFold
                    open: page.editing === String(ruleRow.modelData.index)
                    cfg: Ui.motion
                    width: parent.width

                    Loader {
                        width: parent.width
                        active: ruleFold.open || ruleFold.moving
                        sourceComponent: page.editor
                    }
                }
            }
        }
    }

    DriftCard {
        title: "Add a rule"
        description: "Search an open window or an installed app, then pick what happens"

        DriftRow {
            width: parent?.width ?? 0
            below: DriftField {
                id: searchField
                width: parent.width
                iconName: "search"
                placeholderText: "Search open windows and installed apps"
                onTextEdited: {
                    page.search = text;
                    page.windows.run();
                }
            }
        }
        Repeater {
            model: page.matches

            delegate: DriftRow {
                required property var modelData
                width: parent?.width ?? 0
                iconName: modelData.open ? "select_window" : "add"
                text: modelData.name
                description: modelData.app + (modelData.open ? "  ·  open now" : "")
                clickable: true
                onClicked: page.edit(-1, modelData.app)
            }
        }
        DriftRow {
            width: parent?.width ?? 0
            visible: page.editing === "new"
            iconName: "add"
            text: page.form.app
            below: Fold {
                id: newRuleFold
                open: page.editing === "new"
                cfg: Ui.motion
                width: parent.width

                Loader {
                    width: parent.width
                    active: newRuleFold.open || newRuleFold.moving
                    sourceComponent: page.editor
                }
            }
        }
    }

    DriftCard {
        title: "In your Lua"
        description: "Rules written in your own Hyprland files; change them there"
        visible: page.yours.length > 0

        Repeater {
            model: page.yours

            delegate: DriftRow {
                required property var modelData
                width: parent?.width ?? 0
                iconName: "lock"
                text: modelData.app || modelData.text
                description: modelData.file + ":" + modelData.line
            }
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftHypr"; description: "Gaps, border and where floating windows open" }
    }
}
