.pragma library

// Bar widgets that react to load or traffic (STANDARDS: Motion): a value must stay above its line
// `after` samples in a row before it shows, and keeps showing `holdMs` after the last sample above
// it, so short spikes don't make the bar jump and dips don't make it blink. One call per sample;
// the state is { streak, gap, hotAt } (null to start). `tolerate` (default 0) is how many samples
// in a row may dip below the line without ending the streak: a load alternating around the line
// (89, 91, 89, 91) then shows once instead of never reaching `after` in a row.

function shown(state, nowMs, holdMs) {
    const at = state ? state.hotAt : 0;
    return at > 0 && nowMs - at < holdMs;
}

function step(state, above, after, nowMs, holdMs, tolerate) {
    const tol = tolerate || 0;
    const gap = above ? 0 : (state ? state.gap : 0) + 1;
    let streak = state ? state.streak : 0;
    if (above)
        streak += 1;
    else if (gap > tol)
        streak = 0;
    let hotAt = state ? state.hotAt : 0;
    if (streak >= after || (above && shown(state, nowMs, holdMs)))
        hotAt = nowMs;
    return { streak: streak, gap: gap, hotAt: hotAt };
}
