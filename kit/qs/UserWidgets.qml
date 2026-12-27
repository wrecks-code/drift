pragma Singleton
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io

// Drop-in bar widgets: every folder in ~/.config/drift/widgets with a widget.json and a
// Widget.qml (docs/WIDGETS.md). Machine-local, so nothing of them is in the repo; a new folder
// shows up in Settings → Bar → Layout by itself. Their settings live in the
// store under "widget:<folder>" (`storeId`), typed by widget.json's `defaults`. widget.json's keys:
// schemas/widget.schema.json (`drift doctor` checks the machine's drop-ins against it).
Singleton {
    id: root

    readonly property string dir: Paths.config + "/widgets"
    // [{ id, name, icon, description, zone, popoutWidth, display, defaults, storeId, url, settingsUrl }]
    property var list: []
    // Folders that are no widget yet: [{ id, text }] (Settings → Bar shows them).
    property var problems: []

    // Ids the bar resolves before a drop-in (BarStrip.widget): its own widgets and the layout's two
    // marks; a part's id is taken too (Parts.list). A folder named like one would never be drawn.
    readonly property var barIds: ["workspaces", "tray", "separator", "spacer"]
    function taken(id) {
        return barIds.includes(id) || Parts.list.some(p => p.id === id);
    }

    function find(id) {
        return list.find(w => w.id === id) ?? null;
    }
    function storeId(id) {
        return "widget:" + id;
    }

    function collect() {
        const out = [], bad = [];
        for (let i = 0; i < manifests.count; i++) {
            const f = manifests.objectAt(i);
            // Without the folder the model lists the working directory instead.
            if (!f || f.filePath !== root.dir + "/" + f.fileName)
                continue;
            const id = f.folderName;
            if (taken(id)) {
                bad.push({ id: id, text: "Named like one of Drift's own widgets, so the bar never draws it: rename the folder" });
                continue;
            }
            const text = f.manifest.text;
            if (text === "") {
                bad.push({ id: id, text: "No widget.json in it" });
                continue;
            }
            let m;
            try {
                m = JSON.parse(text);
            } catch (e) {
                bad.push({ id: id, text: "widget.json can't be read: " + e.message });
                continue;
            }
            if (f.widget.text() === "") {
                bad.push({ id: id, text: "No Widget.qml in it" });
                continue;
            }
            const base = "file://" + root.dir + "/" + id + "/";
            out.push({
                id: id,
                name: m.name || id,
                icon: m.icon || "extension",
                description: m.description || "",
                zone: ["left", "center", "right"].includes(m.zone) ? m.zone : "right",
                popoutWidth: m.popoutWidth || 340,
                display: m.display === true,
                defaults: m.defaults && typeof m.defaults === "object" ? m.defaults : {},
                storeId: storeId(id),
                url: base + "Widget.qml",
                settingsUrl: f.settings.text() !== "" ? base + "Settings.qml" : ""
            });
        }
        list = out;
        problems = bad;
    }

    // Parts come in after the folders when the shell starts: the check above needs them.
    Connections {
        target: Parts
        function onListChanged() {
            Qt.callLater(root.collect);
        }
    }

    FolderListModel {
        id: folders
        folder: "file://" + root.dir
        showFiles: false
    }

    // Each folder's files; widget.json is watched, so renaming a widget there shows everywhere.
    Instantiator {
        id: manifests
        model: folders
        delegate: QtObject {
            required property string fileName
            required property string filePath
            readonly property string folderName: fileName
            readonly property LiveFile manifest: LiveFile {
                path: root.dir + "/" + fileName + "/widget.json"
                onRead: Qt.callLater(root.collect)
                onGone: Qt.callLater(root.collect)
            }
            readonly property FileView widget: FileView {
                path: root.dir + "/" + fileName + "/Widget.qml"
                blockLoading: true
                printErrors: false
            }
            readonly property FileView settings: FileView {
                path: root.dir + "/" + fileName + "/Settings.qml"
                blockLoading: true
                printErrors: false
            }
        }
        onObjectAdded: Qt.callLater(root.collect)
        onObjectRemoved: Qt.callLater(root.collect)
    }
}
