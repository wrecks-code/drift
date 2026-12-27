.pragma library

// drift · Update News: what the widget says about ~/.local/state/auto-updates/news.json.

// Waiting items: every attention item, plus the news newer than lastSeen (unless only
// attention counts).
function unread(news, lastSeen, attentionOnly) {
    const attention = news && news.attention ? news.attention.length : 0;
    return attention + (attentionOnly ? 0 : fresh(news, lastSeen).length);
}

// The news newer than `since`: what the popout lists.
function fresh(news, since) {
    return (news && news.items ? news.items : []).filter(it => new Date(it.time).getTime() > since);
}

// The pill's one sign, the most pressing thing first; "" with nothing to say. The popout lists the rest.
function sign(restart, attention, count) {
    return restart ? "restart" : attention > 0 ? "attention" : count > 0 ? "box" : "";
}

// Why a restart is due, as a line of its own: "a new kernel is installed (running 7.4.0-1)" ->
// "A new kernel is installed".
function reason(text) {
    const s = String(text || "").replace(/\s*\([^)]*\)\s*$/, "");
    return s.charAt(0).toUpperCase() + s.slice(1);
}

// A restart recommended after the last boot (bootTime in ms; 0 = not read yet).
function rebootPending(news, bootTime, hint) {
    if (!hint || !news || !news.rebootRecommendedAt || bootTime === 0)
        return false;
    return new Date(news.rebootRecommendedAt).getTime() > bootTime;
}

// System updates: what drift-sysupdates counted (~/.local/state/drift/updates/system.json), the
// second source next to the news file (and the only one on a machine without it).

// Pending updates to show: the total, 0 when switched off or not counted yet.
function systemPending(sys, show) {
    return show && sys && sys.total ? sys.total : 0;
}

// What the pill counts: the unread news and the pending system updates. "Only decisions"
// (attentionOnly) leaves the system updates to the popout, which lists them either way.
function pillCount(unreadNews, pending, attentionOnly) {
    return unreadNews + (attentionOnly ? 0 : pending);
}

// A restart pending from the last count, only when that count came after this boot (the state
// is not counted again the moment the machine starts).
function systemRestart(sys, bootTime, hint) {
    if (!hint || !sys || !sys.restart || !sys.restart.needed || bootTime === 0)
        return false;
    return sys.checked * 1000 > bootTime;
}

// "65 packages  ·  9 Flatpak  ·  1 firmware", the sources that have something.
function systemLine(sys) {
    if (!sys)
        return "";
    const parts = [];
    if (sys.packages && sys.packages.count)
        parts.push(sys.packages.count + (sys.packages.count === 1 ? " package" : " packages"));
    if (sys.flatpak && sys.flatpak.count)
        parts.push(sys.flatpak.count + " Flatpak");
    if (sys.firmware && sys.firmware.count)
        parts.push(sys.firmware.count + " firmware");
    return parts.length ? parts.join("  ·  ") : "no updates";
}

// The notice's heading: "75 updates waiting".
function systemTitle(n) {
    return n + (n === 1 ? " update waiting" : " updates waiting");
}
