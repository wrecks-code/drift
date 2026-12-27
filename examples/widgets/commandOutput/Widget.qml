import QtQuick
import Quickshell.Io
import qs.kit.bar
import qs.kit.motion
import qs.kit.qs

// The pill comes and goes with what the command prints: `shown: false` takes it off the bar.
DriftReveal {
    id: root

    // Handed in by the bar once the widget is loaded, so each has a value to start with.
    property var look: ({})
    property var conf: ({})
    property bool expanded: true

    readonly property string command: conf.command ?? ""
    property string output: ""
    property string problem: ""

    // The pill's text stays as it was while the pill leaves, or stands over its open popout.
    Held {
        id: line
        value: root.problem !== "" ? "Failed" : root.output.split("\n")[0]
        when: root.shown
    }

    shown: output !== "" || problem !== ""
    cfg: look.motion ?? ({})

    // A second start while one runs would change nothing; `asked` tells onExited what it ran.
    property string asked: ""
    function run() {
        if (process.running)
            return;
        asked = command;
        if (command !== "")
            process.running = true;
        else
            output = problem = "";
    }
    onCommandChanged: run()

    Timer {
        interval: (root.conf.everyMinutes ?? 5) * 60000
        running: true
        repeat: true
        onTriggered: root.run()
    }

    Process {
        id: process
        // The user's own line, handed to the shell whole, so pipes and quotes work as in a terminal.
        // Never glue other text (a file name, a title) into such a line: give it as an entry of its
        // own, ["sh", "-c", line, "sh", text], and the line reads it as "$1".
        command: ["timeout", "30", "sh", "-c", root.asked]
        stdout: StdioCollector {
            id: printed
        }
        stderr: StdioCollector {
            id: errors
        }
        onExited: code => {
            root.output = code === 0 ? printed.text.trim() : "";
            root.problem = code === 0 ? "" : code === 124 ? "No answer after 30 seconds" : errors.text.trim() || "Ended with exit code " + code;
            if (root.asked !== root.command)
                Qt.callLater(root.run);
        }
    }

    // The refresh button in the popout's heading, and the middle click.
    readonly property var popoutActions: [{ icon: "refresh", text: "Run again", run: () => root.run() }]
    function quickAction() {
        run();
    }

    readonly property Component popout: Component {
        PopoutColumn {
            PopoutText {
                visible: root.output !== ""
                width: parent.width
                wrapMode: Text.Wrap
                text: root.output
            }
            EmptyState {
                visible: root.output === ""
                width: parent.width
                iconName: root.problem !== "" ? "error" : "terminal"
                text: root.problem || "Nothing printed"
            }
        }
    }

    Row {
        spacing: root.look.spaceXS ?? 4

        BarIcon {
            look: root.look
            name: root.problem !== "" ? "error" : "terminal"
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
