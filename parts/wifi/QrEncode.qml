import QtQuick
import Quickshell.Io

// A QR code's modules for `text` (true = dark, one array per row), from qrencode (deps.json).
// The text goes in on stdin, never on a command line (it holds a password). Without qrencode
// `matrix` stays empty and `available` false: the page shows the password without a code.
QtObject {
    id: root

    property string text: ""
    property var matrix: []
    property bool available: true
    // Medium error correction, no quiet zone (the picture draws its own), "##" per dark module.
    property var command: ["qrencode", "-t", "ASCII", "-m", "0", "-l", "M"]
    property var check: ["sh", "-c", "command -v qrencode"]
    property bool checked: false

    // qrencode -t ASCII: a row per line, two characters per module, "#" dark.
    function parse(out) {
        const rows = String(out || "").split("\n").filter(l => l.length > 0);
        return rows.map(l => {
            const row = [];
            for (let i = 0; i < l.length; i += 2)
                row.push(l[i] === "#");
            return row;
        }).filter(r => r.length === rows.length);
    }

    onTextChanged: encode()
    Component.onCompleted: encode()
    function encode() {
        matrix = [];
        proc.running = false;
        if (text === "")
            return;
        if (!checked) {
            probe.running = true;
            return;
        }
        if (!available)
            return;
        proc.input = text;
        proc.stdinEnabled = true;
        proc.exec(command);
    }

    readonly property Process probe: Process {
        command: root.check
        onExited: code => {
            root.checked = true;
            root.available = code === 0;
            if (root.available)
                root.encode();
        }
    }
    readonly property Process proc: Process {
        property string input: ""
        onStarted: {
            write(input);
            input = "";
            stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: root.matrix = root.text === "" ? [] : root.parse(text)
        }
        onExited: input = ""
    }
}
