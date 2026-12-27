import QtQuick
import Quickshell.Io
import "../../kit"
import "../../kit/qs"

// Settings → Bar → Advanced: a widget of your own from the template (`drift new drop-in <name>`,
// docs/WIDGETS.md). It lands under "Not on the bar" in the layout.
DriftRow {
    id: create
    property string error: ""

    width: parent?.width ?? 0
    text: "Make a widget of your own"
    description: error !== "" ? error : "A folder name like agenda; docs/WIDGETS.md says how to go on"

    DriftField {
        id: folder
        // Narrower in a narrow window, so the title keeps about 200 px beside it.
        width: Math.max(96, Math.min(180, create.width - 2 * Ui.rowPaddingH - makeIt.width - 2 * Ui.spaceS - 200))
        placeholderText: "agenda"
        anchors.verticalCenter: parent.verticalCenter
        onAccepted: makeIt.clicked()
    }
    DriftIconButton {
        id: makeIt
        iconName: "add"
        text: "Create it"
        enabled: /^[a-z][A-Za-z0-9]*$/.test(folder.text)
        anchors.verticalCenter: parent.verticalCenter
        onClicked: {
            create.error = "";
            run.command = [Paths.tool("drift"), "new", "drop-in", folder.text];
            run.running = true;
        }
    }

    Process {
        id: run
        stdout: StdioCollector {
            id: out
        }
        onExited: code => {
            if (code !== 0)
                create.error = out.text.split("\n").filter(l => l.startsWith("FAIL")).map(l => l.replace(/^FAIL\s+/, "")).join("; ") || "drift new drop-in failed";
            else
                folder.text = "";
        }
    }
}
