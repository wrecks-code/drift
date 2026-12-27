pragma Singleton
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import "settings.js" as DS

// The built-in parts: every folder in parts/ (linked into each surface) with its part.json, the
// same registry `drift` reads (bin/drift_lib/registry.py). A part with a `store` has a settings
// page, parts/<id>/Settings.qml, and its defaults in defaults.js; a widget part draws in the
// Drift bar from parts/<id>/Widget.qml.
Singleton {
    id: root

    readonly property string dir: Quickshell.shellDir + "/parts"
    // [part.json + { id, page, widget, pageUrl, widgetUrl, defaults }], the core first, then by id.
    // page and widget are paths (to read the file); load them through pageUrl and widgetUrl. Those
    // are resolved from this file, so they keep the scheme the surface's own files have (qs:@/qs/):
    // a file loaded from a "file://" + path URL gets its own copy of every singleton it imports
    // (two Network services, two nmcli monitors in the bar). `drift lint` checks it.
    property var list: []

    // A key's declaration: part.json's `settings` block, the one place that names its label,
    // range (min, max, step, unit, limit), options ([{value, label}] or "computed") or pattern
    // (bin/drift_lib/declared.py reads the same). {} when the key declares nothing.
    function declared(store, key) {
        for (const p of list)
            if (p.store === store)
                return (p.settings && p.settings[key]) || {};
        return {};
    }

    // A surface's reading of a declared number: `v` inside the key's `limit` (its range
    // without one), `fallback` (the default) when it is no number; one clamp for page and surface.
    function clamp(store, key, v, fallback) {
        const d = declared(store, key);
        const n = typeof v === "number" ? v : (typeof v === "string" && v.trim() !== "" ? Number(v) : NaN);
        if (!Number.isFinite(n))
            return fallback;
        const lim = Array.isArray(d.limit) ? d.limit : [d.min, d.max];
        return Math.max(lim[0] ?? -Infinity, Math.min(lim[1] ?? Infinity, n));
    }

    // A surface's reading of a declared choice: `v` when it is one of the key's options,
    // else `fallback` (the default; the page shows a note, doctor warns, the file stays).
    function option(store, key, v, fallback) {
        const d = declared(store, key);
        if (!Array.isArray(d.options))
            return v;
        return d.options.some(o => o.value === v) ? v : fallback;
    }

    function collect() {
        const out = [];
        for (let i = 0; i < manifests.count; i++) {
            const f = manifests.objectAt(i);
            if (!f)
                continue;
            try {
                const p = JSON.parse(f.text());
                const base = root.dir + "/" + f.folderName + "/";
                out.push(Object.assign(p, {
                    id: f.folderName,
                    page: p.store ? base + "Settings.qml" : "",
                    widget: p.kind === "widget" ? base + "Widget.qml" : "",
                    pageUrl: p.store ? Qt.resolvedUrl("../../parts/" + f.folderName + "/Settings.qml") : "",
                    widgetUrl: p.kind === "widget" ? Qt.resolvedUrl("../../parts/" + f.folderName + "/Widget.qml") : "",
                    defaults: DS.parseDefaults(f.defaults.text()) ?? {}
                }));
            } catch (e) {}
        }
        out.sort((a, b) => (b.kind === "core") - (a.kind === "core") || a.id.localeCompare(b.id));
        list = out;
    }

    FolderListModel {
        id: folders
        folder: "file://" + root.dir
        showFiles: false
    }

    Instantiator {
        id: manifests
        model: folders
        delegate: FileView {
            required property string fileName
            readonly property string folderName: fileName
            path: root.dir + "/" + fileName + "/part.json"
            blockLoading: true
            printErrors: false
            onLoaded: Qt.callLater(root.collect)
            onLoadFailed: Qt.callLater(root.collect)
            readonly property FileView defaults: FileView {
                path: root.dir + "/" + fileName + "/defaults.js"
                blockLoading: true
                printErrors: false
            }
        }
        onObjectAdded: Qt.callLater(root.collect)
        onObjectRemoved: Qt.callLater(root.collect)
    }
}
