.pragma library

// The read-modify-write of the two files every Drift process shares:
// ~/.config/drift/settings.json (DriftSettings) and ~/.local/state/drift/session.json (DriftSession).

// A file as it is right now, read by a fresh blocking reader (the watching one may still be
// loading): { text, exists, failed }. `failed` is a file that is there but could not be read
// (permissions, not a file), never a missing one: only "missing" may be taken for empty.
function readNow(parent, path) {
    const v = Qt.createQmlObject('import Quickshell.Io; FileView { property bool failed: false; blockLoading: true; printErrors: false; onLoadFailed: error => failed = error !== FileViewError.FileNotFound }', parent);
    v.path = path;
    const text = v.text();
    const out = { text: text, exists: v.loaded, failed: v.failed };
    v.destroy();
    return out;
}

// ~/.config/drift/.lock holds the pid of a Python writer (bin/drift_lib/settings.py `drift_lock`)
// while it reads and writes either file; empty when free. QML cannot take the flock itself, so it
// waits while that process is alive. The Python side waits a moment after writing its pid, so a
// read-modify-write here that started just before is done when it reads.
function lockHeld(parent, lockPath) {
    const pid = readNow(parent, lockPath).text.trim();
    return /^[0-9]+$/.test(pid) && readNow(parent, "/proc/" + pid + "/stat").exists;
}

// How long a write waits for the lock before it goes ahead anyway (a writer that hangs).
const lockWaitMs = 5000;
