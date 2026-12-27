.pragma library

// Who a media player is, for the card of its volume, and when a volume card is only an echo.

// The app a player's D-Bus name points to: "org.mpris.MediaPlayer2.JellyfinDesktop.profile_ad4e…"
// gives "JellyfinDesktop", "org.mpris.MediaPlayer2.firefox.instance_1_84" gives "firefox".
function busApp(dbusName) {
    const m = /^org\.mpris\.MediaPlayer2\.([^.]+)/.exec(dbusName || "");
    return m ? m[1] : "";
}

// The desktop entry (of `entries`, each { id, name }) whose id is `name` or ends in "." + `name`,
// case ignored: "JellyfinDesktop" finds org.jellyfin.JellyfinDesktop.
function entryFor(name, entries) {
    const n = (name || "").toLowerCase();
    if (!n)
        return null;
    const id = e => (e.id || "").toLowerCase().replace(/\.desktop$/, "");
    return entries.find(e => id(e) === n) || entries.find(e => id(e).endsWith("." + n)) || null;
}

// { title, app } for a player: its own name and desktop entry when it gave them. A player that did
// not answer when it appeared has neither (Jellyfin's Flatpak: Quickshell asks once);
// its D-Bus name still says which app it is. Unknown: both empty, and the card says "Player volume".
function who(player, entries) {
    const identity = player?.identity || "";
    const own = player?.desktopEntry || "";
    const entry = entryFor(own, entries) || entryFor(busApp(player?.dbusName), entries) || (identity ? entries.find(e => e.name === identity) : null) || null;
    return {
        title: identity || entry?.name || "",
        app: entry?.id || own || ""
    };
}

// One change, one card: a player that also reports the system volume (a Bluetooth headset through
// mpris-proxy) or a system volume that follows a player both fire. Within `ms` of a card from the
// other source, the second is an echo and shows nothing. `last` is { source, at }.
function echo(last, source, now, ms) {
    return !!last && last.source !== source && now - last.at < ms;
}

// A track change: which track a player is on, and whether its change shows a card. Only
// while the switch is on, the player has been the followed one for a moment (not a new player's
// first track), it plays, the track has a title and is not the last one shown, and the focused
// monitor shows nothing fullscreen.
function trackKey(player) {
    return player ? [player.dbusName || "", player.trackTitle || "", player.trackArtist || ""].join("\n") : "";
}
function showsTrack(o) {
    const who = k => String(k || "").split("\n")[0];
    return !!o.enabled && !!o.armed && !!o.playing && !o.fullscreen && (o.title || "") !== "" && o.key !== o.last && who(o.key) === who(o.last);
}
