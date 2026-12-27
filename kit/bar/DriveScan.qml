import Quickshell.Io
import "drives.js" as Drives

// The mounted drives (drives.js: parse). `running: true` reads once, refresh() reads again.
Process {
    id: scan

    property var found: []
    function refresh() {
        if (!scan.running)
            scan.running = true;
    }

    command: Drives.LSBLK
    stdout: StdioCollector {
        onStreamFinished: {
            const list = Drives.parse(text);
            if (list)
                scan.found = list;
        }
    }
}
