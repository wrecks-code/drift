import QtQuick
import Quickshell
import "../../kit"
import "../../kit/motion"
import "../../kit/qs"
import "defaults.js" as D
import "autostart.js" as A
import "../../kit/qs/monitors.js" as Mon

// Autostart: one list of what opens at login. An app the user added is a line of
// ~/.config/drift/autostart and opens to its details (AppDetails.qml); an installed app's own
// autostart entry only has its switch (this page's settings `installedOn` and `installedOff`, what
// differs from the entry's default), and the ones that were off when the page opened sit behind
// "Show more". Everything goes through drift-autostart, which also lists what custom.lua starts and
// the user's own systemd units (Advanced). Nothing is started or stopped now: a change counts from
// the next login. The logic is autostart.js. "Bring back open apps" is pickup.py and
// hypr/drift/pickup.lua, which reads it from what `drift apply` writes.
DriftPage {
    id: page
    store: "driftAutostart"
    defaults: D.defaults

    readonly property string tool: Paths.tool("drift-autostart")
    property var state: ({ exists: false, wired: true, entries: [], errors: [], fixed: [], units: [], installed: [] })
    readonly property bool loaded: helper.loaded
    readonly property var units: state.units.filter(u => !u.drift)

    readonly property var apps: DesktopEntries.applications.values.filter(a => !a.noDisplay)
    readonly property var items: A.items(state.entries, state.installed)
    // Installed entries that were off when the page opened: one switched off now stays where it is.
    property var folded: null
    property bool showFolded: false
    readonly property var shownItems: items.filter(i => !(folded ?? []).includes(i.key))
    readonly property var foldedItems: items.filter(i => (folded ?? []).includes(i.key))
    // The app whose details are open (an item's key), and whether "Add app" shows its list.
    property string opened: ""
    property bool adding: false
    readonly property var choices: Mon.singleChoices(Mon.connected(live.monitors))

    readonly property DriftApply applier: DriftApply { page: page }
    readonly property HyprMonitors live: HyprMonitors {
        running: page.visible
    }

    // drift-autostart's changes, one at a time and in order: one given while another runs waits for
    // it (a slow machine took the second of two quick clicks for nothing).
    property var queue: []
    function run(args) {
        queue = queue.concat([[tool].concat(args)]);
        next();
    }
    function next() {
        if (helper.changing || queue.length === 0)
            return;
        if (helper.change(queue[0]))
            queue = queue.slice(1);
    }
    readonly property DriftHelper helper: DriftHelper {
        command: [page.tool, "list"]
        onAnswered: data => {
            page.folded = page.folded ?? A.items([], data.installed).filter(i => !i.on).map(i => i.key);
            page.state = data;
        }
        // Not `onChanged`: the program that just ended still counts as running there.
        onChangingChanged: Qt.callLater(page.next)
    }

    // Changes an entry's `waits`, `place`, `name` or `command`; the rest of its line stays.
    function change(entry, what) {
        const args = ["edit", entry.name];
        if (what.name !== undefined) {
            args.push("--name", what.name);
            opened = "own:" + what.name;
        }
        if (what.waits !== undefined || what.place !== undefined)
            args.push("--waits", A.column(what.waits ?? entry.waits, what.place !== undefined ? what.place : entry.place));
        if (what.command !== undefined)
            args.push("--command", what.command);
        run(args);
    }

    // An installed app's entry switched: stored only when it differs from the entry's default.
    function switchEntry(entry, on) {
        for (const key of ["installedOn", "installedOff"]) {
            const ids = (v(key) || []).filter(id => id !== entry.id);
            if (on !== entry.default && key === (on ? "installedOn" : "installedOff"))
                ids.push(entry.id);
            set(key, ids);
        }
        state = Object.assign({}, state, { installed: state.installed.map(e => e.id === entry.id ? Object.assign({}, e, { on: on }) : e) });
    }

    // One click on an app adds it, ready to go; one that brings its own entry has that switched on.
    function add(app) {
        const own = A.ownStart(app, state.installed);
        if (own) {
            folded = folded.filter(k => k !== "app:" + own.id);
            switchEntry(own, true);
        } else {
            run(["add", app.name, "gtk-launch " + app.id, "--waits", A.waitsFor(app).join(", ")]);
        }
        adding = false;
    }

    component AppRow: DriftRow {
        id: row
        required property string key
        // AppDetails has a `page` of its own, which would hide the page's id there.
        readonly property var settingsPage: page
        property var item: null
        readonly property var entry: item?.entry ?? null
        readonly property var app: entry ? A.appOf(entry, page.apps) : null
        readonly property bool script: !!entry && !app && A.classOf(entry, app) === ""

        width: parent?.width ?? 0
        text: item?.name ?? ""
        description: entry ? A.whereLine(entry.place, page.choices, Mon.singlePick(entry.place?.screen, page.choices)) : item?.installed?.why ?? ""
        toggle: entry ? null : rowSwitch
        clickable: true
        iconName: script ? "terminal" : ""
        iconColor: Ui.surfaceVariantText
        leading: AppIcon {
            visible: !row.script
            size: Ui.iconL
            source: IconFiles.entrySource(row.app?.icon ?? row.item?.installed?.icon ?? "")
            name: row.text
        }
        onClicked: {
            if (entry)
                page.opened = page.opened === key ? "" : key;
        }

        DriftIcon {
            visible: !!row.entry
            anchors.verticalCenter: parent.verticalCenter
            name: page.opened === row.key ? "expand_less" : "expand_more"
            size: Ui.iconL
            color: Ui.surfaceVariantText
        }
        DriftSwitch {
            id: rowSwitch
            anchors.verticalCenter: parent.verticalCenter
            text: row.text
            checked: row.item?.on ?? false
            onToggled: on => row.entry ? page.run(["set", row.entry.name, on ? "on" : "off"]) : page.switchEntry(row.item.installed, on)
        }

        below: Fold {
            id: details
            width: parent.width
            open: !!row.entry && page.opened === row.key
            cfg: Ui.motion

            Loader {
                width: parent.width
                active: details.open || details.moving
                sourceComponent: AppDetails {
                    page: row.settingsPage
                    entry: row.entry
                    app: row.app
                }
            }
        }
    }

    DriftCard {
        title: "Apps"
        description: "They open when you log in; a change counts from the next login"

        DriftModuleNote {
            visible: page.loaded && !page.state.wired
        }
        DriftNote {
            visible: page.state.errors.length > 0
            kind: "warning"
            text: "Left out, not understood: " + page.state.errors.join("; ")
        }
        DriftSegments {
            objectName: "pickUp"
            page: page
            key: "pickUp"
            description: "What was open before a restart, each app where it was"
        }
        DriftRow {
            objectName: "addApp"
            iconName: page.adding ? "expand_less" : "add"
            text: "Add app"
            clickable: true
            onClicked: page.adding = !page.adding
            below: Fold {
                id: adder
                width: parent.width
                open: page.adding
                cfg: Ui.motion

                Loader {
                    width: parent.width
                    active: adder.open || adder.moving
                    onLoaded: item.focusField()
                    sourceComponent: DriftAppSearch {
                        browse: true
                        without: A.taken(page.state.entries, page.state.installed, page.apps)
                        // Not the second click of a double click: the list still shows while it folds away.
                        onPicked: app => {
                            if (page.adding)
                                page.add(app);
                        }
                    }
                }
            }
        }
        DriftEmpty {
            visible: page.loaded && page.shownItems.length === 0
            iconName: "rocket_launch"
            text: "Nothing opens at login yet"
        }

        // Keyed: an app switched or added leaves the other rows' details open.
        KeyedModel {
            id: shownRows
            source: page.shownItems
            key: i => i.key
            keepLeaving: false
        }
        Repeater {
            model: shownRows
            delegate: AppRow {
                item: shownRows.values[key] ?? null
            }
        }
        DriftRow {
            objectName: "showMore"
            visible: page.foldedItems.length > 0
            iconName: page.showFolded ? "expand_less" : "expand_more"
            iconColor: Ui.surfaceVariantText
            text: page.showFolded ? "Show less" : "Show " + page.foldedItems.length + " more that " + (page.foldedItems.length === 1 ? "is" : "are") + " off"
            clickable: true
            onClicked: page.showFolded = !page.showFolded
        }
        KeyedModel {
            id: foldedRows
            source: page.showFolded ? page.foldedItems : []
            key: i => i.key
            keepLeaving: false
        }
        Repeater {
            model: foldedRows
            delegate: AppRow {
                item: foldedRows.values[key] ?? null
            }
        }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false
        description: "Your own background services, and what custom.lua starts"
        visible: page.units.length + page.state.fixed.length > 0

        Repeater {
            model: page.units

            delegate: DriftToggleRow {
                required property var modelData
                text: modelData.unit.replace(/\.service$/, "")
                description: modelData.what
                checked: modelData.on
                onEdited: on => page.run(["unit", modelData.unit, on ? "on" : "off"])
            }
        }
        Repeater {
            model: page.state.fixed

            delegate: DriftRow {
                required property var modelData
                iconName: "lock"
                iconColor: Ui.surfaceVariantText
                text: modelData.name
                description: "In custom.lua: " + modelData.what
            }
        }
    }
}
