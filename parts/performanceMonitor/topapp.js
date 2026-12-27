.pragma library

// Which app's icon a group shows (Load.qml). A new app takes over only after the shown one was not
// on top for STAY samples in a row (6 s at one read every 2 s), so a spike, or two apps taking
// turns, does not make the icon jump. One call per sample with the top app of the moment
// ({ key, pid, raw, programs }, or null: none); the state is the shown one's { key, pid, raw, behind }.

const STAY = 3;

function step(shown, top) {
    // The same app, whichever of its programs is the biggest now.
    const same = !!shown && !!top && (top.key === shown.key || (top.programs ?? []).includes(shown.key));
    if (same && top.key === shown.key && top.pid === shown.pid && shown.behind === 0)
        return shown;
    if (!shown || same || shown.behind + 1 >= STAY)
        return top ? { key: top.key, pid: top.pid, raw: top.raw, behind: 0 } : null;
    return Object.assign({}, shown, { behind: shown.behind + 1 });
}
