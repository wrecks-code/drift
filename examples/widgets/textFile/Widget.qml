import QtQuick
import qs.kit.bar
import qs.kit.motion
import qs.kit.qs

// The pill comes and goes with the file's text: `shown: false` takes it off the bar.
DriftReveal {
    id: root

    // Handed in by the bar once the widget is loaded, so each has a value to start with.
    property var look: ({})
    property var conf: ({})
    property var bar: null
    property bool expanded: true

    TextSource {
        id: file
        name: root.conf.path ?? ""
    }
    readonly property string note: file.text.trim()

    // The pill's text stays as it was while the pill leaves, or stands over its open popout.
    Held {
        id: line
        value: root.note.split("\n")[0]
        when: root.shown
    }

    shown: note !== ""
    cfg: look.motion ?? ({})

    readonly property Component popout: Component {
        PopoutColumn {
            PopoutText {
                visible: root.note !== ""
                width: parent.width
                wrapMode: Text.Wrap
                text: root.note.length > 4000 ? root.note.slice(0, 4000) + "…" : root.note
            }
            EmptyState {
                visible: root.note === ""
                width: parent.width
                iconName: "description"
                text: file.exists ? "The file is empty" : "No such file"
            }
            PopoutFooter {
                PillButton {
                    visible: file.exists
                    text: "Open file"
                    // Closes the popout, then starts the program outside the bar's own service.
                    onClicked: root.bar?.launch(["xdg-open", file.path], "editor")
                }
            }
        }
    }

    Row {
        spacing: root.look.spaceXS ?? 4

        BarIcon {
            look: root.look
            name: "description"
        }

        // What folds away on a narrow bar and in the Compact form.
        BarDetail {
            look: root.look
            expanded: root.expanded

            BarText {
                look: root.look
                width: Math.min(implicitWidth, 240 * (root.look.pillScale ?? 1))
                wrapMode: Text.NoWrap
                text: line.kept
            }
        }
    }
}
