.pragma library

// drift · Running Tasks: what the task file says (drift-task writes it), without a window or a clock
// of its own. Tested in tests/unit/runningtasks.test.mjs.

const ORDER = ["waiting", "running", "failed", "done"];
const WORDS = { waiting: "Waiting for you", running: "Running", failed: "Failed", done: "Finished" };

// The tasks of the file's text; [] when it is empty or broken.
function parse(text) {
    try {
        const tasks = JSON.parse(text).tasks;
        return Array.isArray(tasks) ? tasks.filter(t => t && t.id && WORDS[t.state]) : [];
    } catch (e) {
        return [];
    }
}

function finished(task) {
    return task.state === "done" || task.state === "failed";
}

// What is listed at `now`: waiting first (the one waiting longest on top), then running (the oldest
// on top), then finished (the latest on top) for `keepMinutes`, 0 until it is clicked.
function listed(tasks, now, keepMinutes) {
    const rank = t => finished(t) ? 2 : ORDER.indexOf(t.state);
    return (tasks ?? []).filter(t => !finished(t) || !keepMinutes || now - t.changed < keepMinutes * 60000).sort((a, b) => rank(a) - rank(b) || (finished(a) ? b.changed - a.changed : a.state === "waiting" ? a.changed - b.changed : a.since - b.since));
}

// What the pill says, or null with nothing to show: how many wait, how many are finished (`failed`:
// one of them failed) and how many run.
function sign(list, showRunning) {
    const of = kind => list.filter(t => t.state === kind).length;
    const failed = of("failed"), done = of("done") + failed, waiting = of("waiting"), running = showRunning ? of("running") : 0;
    return waiting + done + running > 0 ? { waiting, done, running, failed: failed > 0 } : null;
}

// The tasks of drift-task and the sessions a reader found, without the ones clicked away
// (`dismissed`: id to the change that was seen). A session in both counts once, as the reader has it.
function merged(tasks, sessions, dismissed) {
    const left = sessions.filter(s => !(finished(s) && dismissed[s.id] === s.changed));
    return tasks.filter(t => !sessions.some(s => s.id === t.id)).concat(left);
}

// The second line of a row: its state, and the profile where the listed tasks come from several.
function line(task, list) {
    const several = new Set((list ?? []).filter(t => t.profile !== undefined).map(t => t.profile)).size > 1;
    return WORDS[task.state] + (several && task.profile ? " \u00b7 " + task.profile : "");
}

// Since when the row's time counts: the start of a running task, else the change to what it is.
function since(task) {
    return task.state === "running" ? task.since : task.changed;
}

// The window of `task` among Hyprland's `clients`: the one it was started in while that is open and
// still its program's, else a window of the nearest ancestor that has one, the last focused first.
function windowOf(task, clients) {
    const open = (clients ?? []).filter(c => c.mapped !== false && c.hidden !== true);
    const chain = task?.chain ?? [];
    const own = open.find(c => c.address === task?.window && chain.includes(c.pid));
    if (own)
        return own;
    for (const pid of chain) {
        const some = open.filter(c => c.pid === pid);
        if (some.length > 0)
            return some.sort((a, b) => a.focusHistoryID - b.focusHistoryID)[0];
    }
    return null;
}
