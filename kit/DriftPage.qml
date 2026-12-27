import QtQuick
import "qs"
import "qs/settings.js" as DS

// A settings page: its rows in a column, typed reads, saving, and `resets`, what the rows' reset
// buttons use. `store` = where the values live in ~/.config/drift/settings.json, `defaults` =
// the part's defaults.js. Values come from DriftSettings, the same singleton every widget and
// surface reads; saving writes ~/.config/drift/settings.json. Keys listed in `sessionKeys` live in
// Drift's session.json (DriftSession) instead.
Item {
    id: page

    property string store: ""
    property var defaults: ({})
    property int revision: 0
    readonly property var stored: DriftSettings.store(store)
    property var sessionKeys: []
    // Keys "Reset this page" leaves as they are (a value that must never come back by one click).
    property var keepOnReset: []
    default property list<QtObject> content
    readonly property alias column: column
    // The page's sections: its titled cards that show, top to bottom, for the side list.
    readonly property var sections: Array.from(column.children).filter(c => c.visible && c.collapsible !== undefined && typeof c.title === "string" && c.title !== "")

    // A page whose settings Drift writes as Hyprland options: a row whose option a later
    // file of the user's Hyprland config sets again says so, with the value Hyprland runs.
    property bool hyprOptions: false
    property var overrides: []
    readonly property DriftHelper overridesQuery: DriftHelper {
        command: [Paths.tool("drift"), "settings", "overrides", "--json"]
        runAtStart: page.hyprOptions
        quiet: true
        onAnswered: data => page.overrides = Array.isArray(data) ? data : []
    }
    // Asked again after each apply: Hyprland has reloaded, a line taken out of the config is gone.
    Connections {
        target: page.hyprOptions ? page["applier"] ?? null : null
        function onFinished() {
            page.overridesQuery.refresh();
        }
    }

    readonly property QtObject resets: QtObject {
        // The note of the first of `keys` a later file of the Hyprland config sets again, or "".
        function overridden(keys) {
            const o = page.overrides.find(x => x.store === page.store && keys.includes(x.key));
            return o ? `Your Hyprland config sets this to ${o.value} (${o.option}, in a file read after Drift's): it wins over this row` : "";
        }
        function isDefault(keys) {
            page.revision;
            return keys.every(k => same(page.raw(k), page.defaults[k]));
        }
        // By value (qs/settings.js `same`).
        function same(a, b) {
            return DS.same(a, b);
        }
        function resetToDefault(keys) {
            const changes = {};
            for (const k of keys)
                changes[k] = page.defaults[k];
            page.setMany(changes);
        }
    }

    // "Reset this page": the page's keys in settings.json that differ from their default,
    // put back by the app in one write (the version before is kept, `drift settings restore`).
    readonly property var changedKeys: {
        revision;
        return Object.keys(defaults).filter(k => !keepOnReset.includes(k) && !sessionKeys.includes(k) && stored[k] !== undefined && String(raw(k)) !== String(defaults[k]));
    }

    function raw(key) {
        const v = sessionKeys.includes(key) ? DriftSession.values[key] : stored[key];
        return (v === undefined || v === null || v === "") ? defaults[key] : v;
    }

    // Typed like the widget and the surface read it (qs/settings.js).
    function v(key) {
        revision;
        return DS.value({ [key]: raw(key) }, defaults, key);
    }

    function set(key, value) {
        setMany({ [key]: value });
    }

    // Several keys of this page in one write ({ key: value, … }): a reset, a layout edit.
    function setMany(changes) {
        const keys = Object.keys(changes);
        const session = keys.filter(k => sessionKeys.includes(k));
        const own = keys.filter(k => !sessionKeys.includes(k));
        if (session.length > 0) {
            const values = {};
            for (const k of session)
                values[k] = changes[k];
            DriftSession.setMany(values);
        }
        if (own.length > 0)
            DriftSettings.setMany(own.map(k => [store, k, changes[k]]));
        revision++;
    }

    // A value row's drag starts and ends (DriftSlider): its steps show live, the file is written
    // a few times a second and once at the end.
    function beginEditing() {
        DriftSettings.beginEditing();
    }
    function endEditing() {
        DriftSettings.endEditing();
    }

    // The page's DriftHelpers, found among its properties once it is built.
    property var helpers: []
    Component.onCompleted: {
        const found = [];
        for (const k in page) {
            const x = k === "helpers" || k === "content" ? null : page[k];
            if (x && typeof x === "object" && x.isDriftHelper === true && !found.includes(x))
                found.push(x);
        }
        helpers = found;
        trimRelated();
    }

    // "Related": a link to a page every part points at (part.json `oneWay` as a string:
    // Appearance, the bar) that says no more than that page's own line only repeats the side list,
    // the same link on page after page. It is left out. A link that says what it means here (its own
    // `description`) stays. The card shows as one line of links, the first three that are left.
    readonly property int relatedMost: 3
    // The links left, for a page that holds more than one part (`together`, set by the app):
    // it draws one line of links for all of them.
    property bool together: false
    property var relatedLinks: []
    function onlyRepeats(link) {
        const t = link.target;
        return !!t && typeof t.oneWay === "string" && link.description === (t.hint ?? t.what ?? "");
    }
    function trimRelated() {
        for (const card of Array.from(column.children)) {
            if (card.title !== "Related" || card.content === undefined)
                continue;
            const links = Array.from(card.content).filter(x => x.to !== undefined && x.target !== undefined);
            relatedLinks = Qt.binding(() => links.filter(link => link.applies && !page.onlyRepeats(link)));
            card.links = Qt.binding(() => page.relatedLinks.slice(0, page.relatedMost));
            card.visible = Qt.binding(() => !page.together && card.links.length > 0);
        }
    }

    implicitHeight: column.implicitHeight
    onContentChanged: {
        for (let i = 0; i < content.length; i++)
            if (content[i] instanceof Item)
                content[i].parent = column;
        if (column.children.length > 1 && column.children[0] !== applyFailed)
            applyFailed.stackBefore(column.children[0]);
    }

    Column {
        id: column
        width: parent.width
        spacing: Ui.spaceM

        // A page with a DriftApply (`readonly property DriftApply applier`): what the last
        // `drift apply` said when it failed, at the top of the page; no page shows it itself.
        // The same for its helpers (`readonly property DriftHelper …`): the first that failed.
        DriftCard {
            id: applyFailed
            readonly property string failure: page["applier"]?.failure || page.helpers.map(x => x.failure).find(f => f !== "") || ""
            visible: failure !== ""

            DriftNote {
                objectName: "applyFailed"
                kind: "error"
                text: applyFailed.failure
            }
        }
    }
}
