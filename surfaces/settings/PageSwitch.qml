import QtQuick
import "kit"
import "kit/qs"
import "kit/motion"

// The switch at the top of a page, for what can be on or off on this machine: a desktop part
// (part.json `optional`; off = stopped, not started at login, its keys do nothing) or a bar
// widget (on = on the Drift bar). It carries the part's name; a part that is on needs no more words,
// one that is off says so, what that means and who goes without it.
DriftCard {
    id: head

    required property var shell
    // The page it heads: the app's slot passes the entry it was opened for.
    property var entry: shell.entry
    readonly property var widget: entry?.parent === "driftBar" ? shell.switches.widgetFor(entry.id) : null
    readonly property bool isPart: !!entry?.optional
    readonly property bool busy: isPart && shell.switches.busy === entry.part
    readonly property bool on: isPart ? !shell.switches.isOff(entry.part) : !!widget && shell.switches.zoneOf(widget.id) !== ""

    visible: isPart || !!widget
    bottomPadding: 0

    DriftRow {
        width: parent?.width ?? 0
        toggle: pageSwitch
        iconName: head.entry?.icon ?? ""
        text: head.entry?.name ?? ""
        description: head.widget ? head.shell.switches.where(head.widget.id) : head.shell.switches.words(head.entry)

        DriftSwitch {
            id: pageSwitch
            checked: head.on
            enabled: !head.busy
            text: head.entry?.name ?? ""
            anchors.verticalCenter: parent.verticalCenter
            onToggled: on => head.isPart ? head.shell.switches.setPart(head.entry.part, on) : head.shell.switches.setWidget(head.widget.id, on)
        }
    }
    // A switch that failed says why; the note folds open.
    Fold {
        width: parent?.width ?? 0
        open: head.shell.switches.failed(head.entry)
        cfg: Ui.motion

        DriftNote {
            kind: "error"
            text: head.shell.switches.error
        }
    }
}
