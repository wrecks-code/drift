import QtQuick
import "kit"
import "kit/qs"
import "kit/motion"

// The settings app's last change and the way back: Ctrl+Z undoes the last change made in
// this window, across pages (a slider drag is one), Ctrl+Shift+Z makes it again; after either, and
// after every change, this line names it for a few seconds with a button for the other way. The
// change goes back through the store like any other (lock, version kept, `drift apply`).
Item {
    id: line

    required property var app
    // What the line says and its button: frozen while it leaves.
    property string said: ""
    property bool canRedo: false
    property bool shown: false

    readonly property int showMs: 5000

    // "Gaps on Windows": the row with that key on the page that was open, else the key.
    function labelOf(entry) {
        const key = entry.changes[0][1];
        const row = line.app.page ? find(line.app.page, c => c.key === key && typeof c.text === "string" && c.text !== "") : null;
        const page = line.app.entry?.name ?? "";
        const what = row ? row.text : key;
        return page !== "" ? what + " on " + page : what;
    }
    function find(item, pred) {
        for (const c of item.children ?? []) {
            if (pred(c))
                return c;
            const deeper = find(c, pred);
            if (deeper)
                return deeper;
        }
        return null;
    }
    function say(text, redo) {
        said = text;
        canRedo = redo;
        shown = true;
        hide.restart();
    }
    function undo() {
        const e = DriftSettings.undo();
        if (e)
            say("Undone: " + e.label, true);
        return e !== null;
    }
    function redo() {
        const e = DriftSettings.redo();
        if (e)
            say("Done again: " + e.label, false);
        return e !== null;
    }

    Connections {
        target: DriftSettings
        function onRecorded(entry) {
            entry.label = line.labelOf(entry);
            line.say("Changed " + entry.label, false);
        }
    }
    Timer {
        id: hide
        interval: line.showMs
        onTriggered: line.shown = false
    }

    width: box.width
    height: box.height
    visible: ap.present

    Appear {
        id: ap
        shown: line.shown
        cfg: Ui.motion
    }

    Rectangle {
        id: box
        objectName: "undoLine"
        width: row.implicitWidth + 2 * Ui.spaceM
        height: row.implicitHeight + 2 * Ui.spaceXS
        radius: Ui.pill(height)
        color: Ui.surfaceContainerHighest
        opacity: ap.o

        Row {
            id: row
            anchors.centerIn: parent
            spacing: Ui.spaceM

            DriftLabel {
                text: line.said
                anchors.verticalCenter: parent.verticalCenter
            }
            PillButton {
                objectName: "undoButton"
                text: line.canRedo ? "Redo" : "Undo"
                anchors.verticalCenter: parent.verticalCenter
                onClicked: line.canRedo ? line.redo() : line.undo()
            }
        }
    }
}
