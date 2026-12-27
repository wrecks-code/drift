import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit/qs"
import "search.js" as Search
import "../../kit/bar/widget.js" as W

// What the settings search looks through (search.js `pageTexts`), for the settings app and the
// launcher: each page file, the option lists of
// its JS modules, the kit's Show on, Size and Widest title rows where a page has them, the
// Behaviour card the app puts above a widget that folds, and Settings → Keys's keys. `texts`:
// { page id: [index items] } for search.js `search`. The files are read while `active`.
Scope {
    id: index

    // The pages (search.js `pageEntry`, or the app's sidebar entries).
    required property var entries
    property bool active: true

    // { page id: [index items] }, built once the files are read: not a binding over every
    // file, which parsed every page again each time one more file came in (~1 s at the app's start).
    property var texts: ({})
    // The texts are there for the entries as they are now.
    property bool ready: false
    // The texts are built a few pages per turn of the event loop, so the window stays live
    // while they are (~300 ms for every page at once).
    readonly property int pagesPerTurn: 6
    property var building: null
    function startBuild() {
        const modules = {};
        for (let i = 0; i < moduleTexts.count; i++) {
            const m = moduleTexts.objectAt(i);
            if (m)
                (modules[m.modelData.entryId] = modules[m.modelData.entryId] ?? {})[m.modelData.alias] = m.text();
        }
        building = {
            next: 0,
            out: {},
            kit: { DriftMonitors: monitorsFile.text(), DriftSizeRow: sizeRowFile.text(), DriftTitleWidthRow: titleWidthFile.text() },
            display: displayFile.text(),
            consts: { "W.modes": W.modes },
            modules: modules
        };
        buildStep.restart();
    }
    Timer {
        id: buildStep
        interval: 0
        onTriggered: {
            const b = index.building;
            if (!b)
                return;
            const end = Math.min(pageTexts.count, b.next + index.pagesPerTurn);
            for (; b.next < end; b.next++) {
                const f = pageTexts.objectAt(b.next);
                if (!f)
                    continue;
                const part = Parts.list.find(p => p.store === f.entryId);
                b.out[f.entryId] = Search.pageTexts(f.text(), b.kit, part?.kind === "widget" && part.display ? b.display : null, b.consts, b.modules[f.entryId] ?? {}, part?.settings);
            }
            if (b.next < pageTexts.count) {
                buildStep.restart();
                return;
            }
            // Settings → Keys lists Drift's keys from parts/keys/drift-keys.json: search finds them
            // by what they do.
            if (b.out.driftKeys) {
                try {
                    b.out.driftKeys = b.out.driftKeys.concat(JSON.parse(keysFile.text() || "[]").filter(k => k.description && !k.description.startsWith("internal:")).map(k => ({ text: k.description, mark: "", card: "Keys", when: "" })));
                } catch (e) {}
            }
            index.building = null;
            index.texts = b.out;
            index.ready = index.active && index.pages.length > 0;
        }
    }
    FileView {
        id: keysFile
        path: (index.entries.find(e => e.id === "driftKeys")?.file ?? "").replace(/Settings\.qml$/, "drift-keys.json")
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: monitorsFile
        path: Quickshell.shellDir + "/kit/DriftMonitors.qml"
        blockLoading: true
        printErrors: false
    }
    // The kit rows whose own words (Size, Small …, Widest title) are on the pages that use them.
    FileView {
        id: sizeRowFile
        path: Quickshell.shellDir + "/kit/DriftSizeRow.qml"
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: titleWidthFile
        path: Quickshell.shellDir + "/kit/DriftTitleWidthRow.qml"
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: displayFile
        path: Quickshell.shellDir + "/kit/DriftDisplayCard.qml"
        blockLoading: true
        printErrors: false
    }

    // The pages to read: the entries that have a file, set once they have settled (the app's
    // entries change several times while the parts and drop-ins are read).
    property var pages: []
    onEntriesChanged: settle.restart()
    onActiveChanged: settle.restart()
    Component.onCompleted: settle.restart()
    Timer {
        id: settle
        interval: 20
        onTriggered: {
            const want = index.active ? index.entries : [];
            const key = list => JSON.stringify(list.map(e => [e.id, e.url ?? "", e.file ?? ""]));
            if (key(want) !== key(index.pages)) {
                index.ready = false;
                index.pages = want;
            }
            rebuild.restart();
        }
    }
    // After the files of a change are read: the JS modules the pages import, then the texts.
    Timer {
        id: rebuild
        interval: 0
        onTriggered: {
            const imports = index.readImports();
            if (JSON.stringify(imports) !== JSON.stringify(index.jsImports)) {
                index.jsImports = imports;
                rebuild.restart();
                return;
            }
            index.startBuild();
        }
    }

    Instantiator {
        id: pageTexts
        model: index.pages
        onObjectAdded: rebuild.restart()
        delegate: FileView {
            required property var modelData
            readonly property string entryId: modelData.id
            path: modelData.url ? String(modelData.url).replace(/^file:\/\//, "") : modelData.file
            blockLoading: true
            printErrors: false
        }
    }

    // The JS modules the pages import (search.js `jsImports`): their option lists are found too.
    property var jsImports: []
    function readImports() {
        const out = [];
        for (let i = 0; i < pageTexts.count; i++) {
            const f = pageTexts.objectAt(i);
            if (f && f.path)
                for (const m of Search.jsImports(f.text()))
                    out.push({ entryId: f.entryId, alias: m.alias, path: String(f.path).replace(/[^/]*$/, "") + m.file });
        }
        return out;
    }
    Instantiator {
        id: moduleTexts
        model: index.jsImports
        onObjectAdded: rebuild.restart()
        delegate: FileView {
            required property var modelData
            path: modelData.path
            blockLoading: true
            printErrors: false
        }
    }
}
