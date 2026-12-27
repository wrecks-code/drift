.pragma library

// Which player the media controls follow. Modelled on DankMaterialShell (MIT)'s MprisController, cut down to what
// Drift shows. players: [{ key, identity, playing, stopped, canControl }], current: the key now active.
function pick(players, current, lastIdentity) {
    const list = (players || []).filter(p => p.identity !== "playerctld");
    const cur = list.find(p => p.key === current) || null;
    const playing = list.filter(p => p.playing);
    if (playing.length) {
        const controllable = playing.filter(p => p.canControl);
        if (cur && cur.playing && (cur.canControl || controllable.length === 0))
            return cur.key;
        return (controllable[0] || playing[0]).key;
    }
    // Nothing plays: stay with a paused one rather than jumping around.
    if (cur && !cur.stopped)
        return cur.key;
    const last = lastIdentity ? list.find(p => p.identity === lastIdentity && !p.stopped) : null;
    if (last)
        return last.key;
    const any = list.find(p => p.canControl && !p.stopped);
    return any ? any.key : "";
}
