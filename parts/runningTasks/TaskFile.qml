pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland
import "../../kit/qs"
import "../../kit/qs/settings.js" as DS
import "../../kit/services"
import "defaults.js" as D
import "tasks.js" as T

// drift · Running Tasks: the task file of drift-task, read once for every bar, and what a click does
// with a task. `drift-task watch` runs only while a task is open: it forgets one whose program ended.
// With its setting on, drift-claude-tasks adds Claude Code's sessions from a file of its own.
Singleton {
    id: root

    readonly property var conf: DS.read(DriftSettings.store("driftRunningTasks"), D.defaults)
    readonly property string tool: Paths.tool("drift-task")
    property var own: []
    property var sessions: []
    // Sessions clicked away: the reader's file is not the bar's to change.
    property var dismissed: ({})
    readonly property var tasks: T.merged(own, conf.claudeSessions ? sessions : [], dismissed)

    function dismiss(list) {
        const all = Object.assign({}, dismissed);
        for (const s of list)
            all[s.id] = s.changed;
        dismissed = all;
    }
    // Focuses the task's window, on whatever workspace it is; a finished task is gone after that.
    function show(task) {
        query.task = task;
        query.run();
        if (!T.finished(task))
            return;
        if (sessions.some(s => s.id === task.id))
            dismiss([task]);
        else
            Quickshell.execDetached([tool, "clear", task.id]);
    }
    function clearFinished() {
        dismiss(sessions.filter(T.finished));
        if (own.some(T.finished))
            Quickshell.execDetached([tool, "clear", "--finished"]);
    }

    RuntimeDir {
        id: folder
        name: "task"
    }
    LiveFile {
        path: folder.file("tasks.json")
        onRead: text => root.own = T.parse(text)
        onGone: root.own = []
    }
    LiveFile {
        path: reader.running ? folder.file("claude.json") : ""
        onRead: text => root.sessions = T.parse(text)
        onGone: root.sessions = []
    }
    Watch {
        wanted: root.own.some(t => !T.finished(t))
        command: [root.tool, "watch"]
    }
    Watch {
        id: reader
        wanted: root.conf.claudeSessions
        command: [Paths.tool("drift-claude-tasks"), "watch", String(root.conf.keepMinutes)]
    }
    HyprQuery {
        id: query
        property var task: null
        what: ["clients"]
        onDone: r => {
            const w = T.windowOf(task, r?.clients);
            if (w)
                Hyprland.dispatch(`hl.dsp.focus({ window = "address:0x${AppLookup.bare(w.address)}" })`);
        }
    }
}
