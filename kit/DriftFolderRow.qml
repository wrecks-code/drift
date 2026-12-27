import QtQuick
import QtQuick.Dialogs
import "qs"

// A folder (or with `files: true` a file) for one setting: the path stays editable, and
// "Choose…" opens the file chooser (the desktop portal's where Qt uses it) at the current value.
// A path is stored with ~ for the home folder, as typed ones are.
DriftText {
    id: row
    property bool files: false

    // The path as a file:// URL for the chooser, "~" undone.
    function urlOf(path) {
        const p = String(path || "").replace(/^~(?=\/|$)/, Paths.home);
        return p === "" ? "file://" + Paths.home : "file://" + p;
    }
    // A picked URL as a path, the home folder as ~.
    function pathOf(url) {
        const p = decodeURIComponent(String(url).replace(/^file:\/\//, ""));
        return p === Paths.home ? "~" : p.startsWith(Paths.home + "/") ? "~" + p.slice(Paths.home.length) : p;
    }
    pickIcon: "folder_open"
    pickTip: files ? "Choose a file" : "Choose a folder"
    onPickRequested: choose()
    function choose() {
        row.error = "";
        chooser.currentFolder = row.urlOf(row.page.v(row.key));
        chooser.open();
    }

    // The chooser it opens.
    readonly property var chooser: files ? fileDialog : folderDialog
    readonly property FolderDialog folderDialog: FolderDialog {
        title: row.text
        onAccepted: row.page.set(row.key, row.pathOf(selectedFolder))
    }
    readonly property FileDialog fileDialog: FileDialog {
        title: row.text
        onAccepted: row.page.set(row.key, row.pathOf(selectedFile))
    }
}
