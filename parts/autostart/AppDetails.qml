import QtQuick
import "../../kit"
import "../../kit/motion"
import "../../kit/qs"
import "../../kit/qs/fields.js" as Fields
import "autostart.js" as A

// What an app of Autostart opens to: which monitor, then the rest of its line under Advanced. Every
// change is written at once (`page.change`, one `drift-autostart edit`).
Column {
    id: root

    required property var page
    required property var entry
    // The installed app it starts, or null.
    property var app: null
    readonly property string windowClass: A.classOf(entry, app)
    readonly property var waits: entry.waits ?? []
    readonly property var others: A.otherWaits(waits)
    property bool more: false

    function setWaits(list) {
        page.change(entry, { waits: list });
    }

    DriftMonitors {
        visible: root.windowClass !== ""
        page: root.page
        key: ""
        single: true
        writes: false
        text: "Opens on"
        description: value !== "" ? "On a workspace of its own there" : ""
        value: root.entry.place?.screen ?? ""
        onChosen: v => root.page.change(root.entry, { place: v ? { "class": root.windowClass, screen: v } : null })
    }
    DriftNote {
        visible: !!root.entry.place?.workspace
        text: "Its line in the file sends it to workspace " + (root.entry.place?.workspace ?? "") + "; picking a monitor replaces that."
    }
    DriftRow {
        text: "Remove from Autostart"

        DriftRemoveButton {
            anchors.verticalCenter: parent.verticalCenter
            onConfirmed: root.page.run(["remove", root.entry.name])
        }
    }
    DriftRow {
        objectName: "appAdvanced"
        text: "Advanced"
        clickable: true
        onClicked: root.more = !root.more

        DriftIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: root.more ? "expand_less" : "expand_more"
            size: Ui.iconL
            color: Ui.surfaceVariantText
        }
    }
    Fold {
        id: advanced
        width: parent.width
        open: root.more
        cfg: Ui.motion

        DriftToggleRow {
            text: "Wait for notifications"
            description: "Browsers and chat apps look for them only when they start"
            checked: root.waits.includes("notifications")
            onEdited: on => root.setWaits(A.withWait(root.waits, "notifications", on))
        }
        DriftToggleRow {
            text: "Wait for the network"
            checked: root.waits.includes("network")
            onEdited: on => root.setWaits(A.withWait(root.waits, "network", on))
        }
        DriftToggleRow {
            text: "Wait for the tray"
            description: "For an app that starts hidden, with only a tray icon"
            checked: root.waits.includes("tray")
            onEdited: on => root.setWaits(A.withWait(root.waits, "tray", on))
        }
        DriftFieldRow {
            text: "Delay in seconds"
            placeholderText: "0"
            value: A.delayOf(root.waits)
            onEdited: v => {
                error = Fields.number(v, { min: 0, max: 600, decimals: 1 });
                if (error === "" && v.trim() !== A.delayOf(root.waits))
                    root.setWaits(A.withDelay(root.waits, v));
            }
        }
        DriftNote {
            visible: root.others.length > 0
            text: "Its line in the file also waits for: " + root.others.join(", ")
        }
        DriftFieldRow {
            text: "Name"
            value: root.entry.name
            onEdited: v => {
                error = A.nameProblem(v, root.entry.name, root.page.state.entries);
                if (error === "" && A.cleanName(v) !== root.entry.name)
                    root.page.change(root.entry, { name: A.cleanName(v) });
            }
        }
        DriftFieldRow {
            visible: !!root.entry.place
            text: "Window class"
            description: "Which window goes to the monitor, when Drift guessed wrong"
            value: root.windowClass
            onEdited: v => {
                error = /^\S+$/.test(v.trim()) ? "" : "One word";
                if (error === "" && v.trim() !== root.windowClass)
                    root.page.change(root.entry, { place: Object.assign({}, root.entry.place, { "class": v.trim() }) });
            }
        }
        DriftFieldRow {
            text: "Command"
            description: "A shell line, run after the waits"
            value: root.entry.command
            onEdited: v => {
                error = v.trim() === "" ? "A command is needed" : "";
                if (error === "" && v.trim() !== root.entry.command)
                    root.page.change(root.entry, { command: v.trim() });
            }
        }
    }
}
