import QtQuick
import Quickshell.Io

// A settings page's helper program: runs `command`, reads what it prints (JSON, or with
// `json: false` the text) into `data` and says `answered(data)`; `loaded` once it answered. When it
// is missing, fails or prints no JSON, `failure` says so in one sentence, the same on every page:
// "<name> did not answer; is it installed?". DriftPage shows a helper's `failure` at the top of the
// page: declare it as a `readonly property DriftHelper <name>` of the page. `quiet: true` for a
// helper whose answer the page can do without (it keeps `data` as it was and shows nothing);
// `answersOnFailure: true` for one that prints its JSON answer with a failing code too.
// `change(argv)` runs a command that changes something: when it fails, what it wrote (stderr, else
// stdout, else "<program> failed") is the failure; then the query runs again.
QtObject {
    id: h

    property var command: []
    // What the failure calls it: the program's file name, or for `drift <word>` both.
    property string name: {
        const base = String(command[0] ?? "").split("/").pop();
        return base === "drift" && command[1] ? "drift " + command[1] : base;
    }
    property bool json: true
    property bool runAtStart: true
    property bool quiet: false
    // A program that ends with a code above 0 and still prints its answer (`drift update --check`).
    property bool answersOnFailure: false
    property var data: null
    property bool loaded: false
    property string failure: ""
    readonly property bool running: query.running || changer.running
    readonly property bool changing: changer.running
    readonly property bool isDriftHelper: true
    signal answered(var data)
    // After change(): its exit code, before the query runs again.
    signal changed(int code)

    // Runs the query (again; with `argv` that command from now on). A run asked for while one
    // runs follows it.
    function refresh(argv) {
        if (argv)
            command = argv;
        if (query.running)
            query.again = true;
        else
            query.running = true;
    }
    function change(argv) {
        if (changer.running)
            return false;
        changer.command = argv;
        changer.running = true;
        return true;
    }

    Component.onCompleted: if (runAtStart && command.length > 0)
        refresh()

    // Quickshell says nothing but `running` going false for a program that does not start (missing,
    // not executable), and says it after `exited` too: `began` and `ended` tell those apart; a
    // program that did not start counts as code -1.
    function answer(code) {
        let value = null, ok = code === 0 || (answersOnFailure && json && code > 0);
        if (ok && json) {
            try {
                value = JSON.parse(out.text);
            } catch (e) {
                ok = false;
            }
        } else if (ok) {
            value = out.text;
        }
        if (ok) {
            data = value;
            loaded = true;
            failure = "";
            answered(value);
        } else if (!quiet) {
            failure = name + " did not answer; is it installed?";
        }
        if (query.again) {
            query.again = false;
            query.ended = false;
            query.running = true;
        }
    }
    function changeDone(code) {
        if (code !== 0)
            failure = err.text.trim() || said.text.trim() || String(changer.command[0] ?? "").split("/").pop() + " failed";
        changed(code);
        if (code === 0)
            failure = "";
        refresh();
    }

    readonly property Process query: Process {
        property bool again: false
        property bool began: false
        property bool ended: false
        command: h.command
        stdout: StdioCollector {
            id: out
        }
        onStarted: began = true
        onRunningChanged: if (!running) {
            if (!began && !ended)
                h.answer(-1);
            began = false;
            ended = false;
        }
        onExited: code => {
            began = false;
            ended = true;
            h.answer(code);
        }
    }
    readonly property Process changer: Process {
        property bool began: false
        property bool ended: false
        stdout: StdioCollector {
            id: said
        }
        stderr: StdioCollector {
            id: err
        }
        onStarted: began = true
        onRunningChanged: if (!running) {
            if (!began && !ended)
                h.changeDone(-1);
            began = false;
            ended = false;
        }
        onExited: code => {
            began = false;
            ended = true;
            h.changeDone(code);
        }
    }
}
