import QtQuick
import Quickshell.Io
import "store.js" as Store

// A file read now and again on every change: `onRead: text => …` with the whole text,
// `onGone` when it was removed. Each change is read by a fresh blocking reader, never by
// FileView.reload(): Quickshell's reload() starts a read and then replaces the file watcher, so a
// change that lands in between (two writes close together from another process) was lost and the
// reader stayed on the older text. The one watcher lives on; Quickshell adds the
// path again itself after a rename or a removal. `write(text)` replaces the file atomically.
// A file that is there but cannot be read sets `unreadable` and keeps the last text.
QtObject {
    id: live

    property string path
    // The text last read ("" before the first read and when the file is gone).
    property string text: ""
    property bool exists: false
    property bool unreadable: false
    signal read(string text)
    signal gone

    function take() {
        if (path === "")
            return;
        const now = Store.readNow(live, path);
        unreadable = now.failed;
        if (now.failed)
            return;
        exists = now.exists;
        if (!now.exists) {
            text = "";
            gone();
            return;
        }
        text = now.text;
        read(now.text);
    }

    // Read it again now (after a helper the page started wrote it, say).
    function reload() {
        take();
    }

    function write(t) {
        view.setText(t);
    }

    readonly property FileView view: FileView {
        id: view
        path: live.path
        blockLoading: true
        atomicWrites: true
        blockWrites: true
        watchChanges: true
        printErrors: false
        onFileChanged: live.take()
    }

    property bool started: false
    onPathChanged: if (started)
        take()
    Component.onCompleted: {
        started = true;
        take();
    }
}
