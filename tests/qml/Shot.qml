import QtQuick
import Quickshell

// A picture of an item under test, to look at: with DRIFT_SHOT=<folder> in the environment,
// take(item, name) moves the item into a window of its own on a dark backdrop for a moment, saves
// <folder>/<name>.png and puts the item back. Without DRIFT_SHOT it does nothing, so a suite is the
// same with or without it. `drift test` links this file next to the suites that take one.
FloatingWindow {
    id: w

    readonly property string folder: Quickshell.env("DRIFT_SHOT") ?? ""
    property Item item: null
    property Item home: null
    property real homeX: 0
    property real homeY: 0
    property string name: ""
    // What a step after take() waits for: the picture is saved and the item back in place
    // (at once without DRIFT_SHOT).
    function idle() {
        return item === null;
    }

    visible: false
    color: "transparent"
    implicitWidth: 1400
    implicitHeight: 1000

    function take(it, shotName) {
        if (folder === "" || item)
            return;
        item = it;
        name = shotName;
        home = it.parent;
        homeX = it.x;
        homeY = it.y;
        // Its width is kept: one bound to its old parent's would follow the stage.
        const wide = it.width;
        it.parent = stage;
        it.width = wide;
        it.x = 24;
        it.y = 24;
        visible = true;
        later.restart();
    }

    // A plain item to hold it: the window's own content item can't be grabbed.
    Rectangle {
        id: stage
        width: (w.item?.width ?? 0) + 48
        height: (w.item?.height ?? 0) + 48
        color: "#1b1b1f"
    }

    Timer {
        id: later
        interval: 400
        onTriggered: {
            const it = w.item;
            stage.grabToImage(r => {
                r.saveToFile(w.folder + "/" + w.name + ".png");
                it.parent = w.home;
                it.x = w.homeX;
                it.y = w.homeY;
                w.item = null;
                w.visible = false;
            });
        }
    }
}
