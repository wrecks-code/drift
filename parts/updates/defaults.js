.pragma library

// drift · Updates (Settings → System): every setting and its default. The page shows and runs
// `drift update`, `drift deps` and `drift doctor`.
var defaults = {
    // When a Drift unit stops for good, also write the report for a coding agent to
    // ~/.local/state/drift/last-crash.md (drift heal --failed). Off: nothing is written.
    crashReport: false
};
