.pragma library

// drift · Media: what the pill and the popout compute, host-free (tests/unit/media.test.mjs).

// A track position or length in seconds as "3:07" or "1:02:45"; "" when unknown.
function trackTime(seconds) {
    if (!(seconds >= 0) || !isFinite(seconds))
        return "";
    const s = Math.floor(seconds);
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), r = s % 60;
    const two = n => (n < 10 ? "0" : "") + n;
    return h > 0 ? h + ":" + two(m) + ":" + two(r) : m + ":" + two(r);
}

// Whether the pill shows: while a player plays, and after it paused for `holdMinutes` more
// (0: gone at once, -1: as long as the player is there). `pausedAt` is when it paused (ms).
function shown(hasPlayer, playing, pausedAt, now, holdMinutes) {
    if (!hasPlayer)
        return false;
    if (playing || holdMinutes < 0)
        return true;
    if (holdMinutes === 0 || !pausedAt)
        return false;
    return now - pausedAt < holdMinutes * 60000;
}

// The pill's line: the title, else the player's name.
function line(title, identity) {
    const t = (title || "").trim();
    return t !== "" ? t : (identity || "");
}

// The popout's player: the one picked there while it still runs, else the one Media follows.
function chosen(players, pickedKey, followedKey) {
    const list = players || [];
    for (let i = 0; i < list.length; i++)
        if (list[i].key === pickedKey)
            return pickedKey;
    return followedKey || (list.length ? list[0].key : "");
}

// Where a seek lands: a fraction of the track, kept inside it.
function seekTo(fraction, length) {
    if (!(length > 0))
        return 0;
    return Math.max(0, Math.min(length, fraction * length));
}
