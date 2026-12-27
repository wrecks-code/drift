pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Window pid -> the program it runs (exe, argv[0], and for an AppImage the .AppImage file itself).
// An AppImage app runs from /tmp/.mount_*, is not a child of the runtime and Chromium overwrites
// its environ (no $APPIMAGE), so the mount's source name is looked up among running processes.
// Asked for windows whose class matches no desktop entry, and for those whose program several entries
// start with their own options (AppLookup.profileOf). Shared by dock and launcher (kit/qs).
// An entry is a process: its pid and start time. Every read also checks the pids it holds, and one
// that is gone or started again (a reused pid) goes, so the cache stays as small as the processes
// asked about, and a new program never gets an old one's name. A read runs when a new pid is asked
// for, and once a minute while anything is held.
Singleton {
    id: root

    // pid -> [paths]
    property var paths: ({})
    // pid -> its whole command line, one space between the arguments
    property var commands: ({})
    // pid -> its start time (field 22 of /proc/<pid>/stat), "" when it was gone when asked
    property var starts: ({})
    property var pending: []

    // Arguments: the pids to read, "--", the pids held. "=<pid>\t<start>" for every live pid,
    // "<pid>\t<path>" for the paths of the ones to read, "@<pid>\t<command line>" for theirs.
    readonly property string script: 'st() { s=$(cat /proc/$1/stat 2>/dev/null) || return; s=${s##*) }; set -- $s; printf "=%s\\t%s\\n" "$p" "${20}"; }; while [ $# -gt 0 ] && [ "$1" != -- ]; do p=$1; shift; st $p; e=$(readlink -f /proc/$p/exe); a=$(tr "\\0" "\\n" 2>/dev/null </proc/$p/cmdline | head -n1); printf "%s\\t%s\\n" "$p" "$e" "$p" "$a" "@$p" "$(tr "\\0\\n\\t" "   " 2>/dev/null </proc/$p/cmdline)"; case $e in /tmp/.mount_*) m=${e#/tmp/}; m=/tmp/${m%%/*}; b=$(awk -v m="$m" "\\$2==m{print \\$1; exit}" /proc/self/mounts); [ -n "$b" ] && for x in /proc/[0-9]*/exe; do y=$(readlink -f $x 2>/dev/null); case $y in */"$b") printf "%s\\t%s\\n" "$p" "$y"; break;; esac; done;; esac; done; [ "$1" = -- ] && shift; for p; do st $p; done'

    function request(pid) {
        if (!(pid > 0) || paths[pid] !== undefined || pending.includes(pid))
            return;
        pending.push(pid);
        Qt.callLater(run);
    }

    function run() {
        const held = Object.keys(paths);
        if (proc.running || (pending.length === 0 && held.length === 0))
            return;
        proc.asked = pending.map(String);
        proc.held = held;
        proc.command = ["sh", "-c", script, "sh"].concat(proc.asked, ["--"], held);
        pending = [];
        proc.running = true;
    }

    // What a read printed -> the new { paths, commands, starts }: held pids whose start time is the same
    // stay, the ones asked for come in (with [] and "" when they were gone).
    function merged(text, asked, held) {
        const seen = {};
        const found = {};
        const lines = {};
        for (const line of text.split("\n")) {
            const i = line.indexOf("\t");
            if (i <= 0 || line.length <= i + 1)
                continue;
            if (line[0] === "=")
                seen[line.slice(1, i)] = line.slice(i + 1);
            else if (line[0] === "@")
                lines[line.slice(1, i)] = line.slice(i + 1);
            else
                (found[line.slice(0, i)] = found[line.slice(0, i)] ?? []).push(line.slice(i + 1));
        }
        const p = {};
        const c = {};
        const s = {};
        for (const pid of held)
            if (starts[pid] && seen[pid] === starts[pid] && !asked.includes(pid)) {
                p[pid] = paths[pid];
                c[pid] = commands[pid] ?? "";
                s[pid] = starts[pid];
            }
        for (const pid of asked) {
            p[pid] = found[pid] ?? [];
            c[pid] = lines[pid] ?? "";
            s[pid] = seen[pid] ?? "";
        }
        return { paths: p, commands: c, starts: s };
    }

    Process {
        id: proc
        property var asked: []
        property var held: []
        stdout: StdioCollector {
            onStreamFinished: {
                const m = root.merged(text, proc.asked, proc.held);
                root.starts = m.starts;
                root.commands = m.commands;
                root.paths = m.paths;
            }
        }
        // Only for pids asked meanwhile: Quickshell clears the process before `exited`, so a run()
        // here for the held ones would start the next read at once, in a loop.
        onExited: if (root.pending.length > 0)
            root.run()
    }

    Timer {
        interval: 60000
        repeat: true
        running: Object.keys(root.paths).length > 0
        onTriggered: root.run()
    }
}
