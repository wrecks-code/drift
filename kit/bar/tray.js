.pragma library

// The name of a tray item a person reads. A bare number (as id or title) is a Windows program's
// icon passed on by xembedsniproxy: it has no name of its own.
function name(item) {
    const id = String(item?.id ?? "");
    const given = [item?.tooltipTitle, item?.title].find(s => s && !/^\d+$/.test(s));
    return given || (/^\d+$/.test(id) ? "Windows app" : id.replace(/_status_icon_\d+$/, ""));
}

// A tray item's picture. "name?path=dir" (a theme dir shipped by the app): the file itself.
function iconSource(raw) {
    const s = String(raw ?? "");
    if (!s.includes("?path="))
        return s;
    const [head, dir] = s.split("?path=");
    return "file://" + dir + "/" + head.substring(head.lastIndexOf("/") + 1);
}

// The window class an item's id stands for ("legcord_status_icon_1" is legcord's); "" for a Windows
// program's number.
function appId(item) {
    const id = String(item?.id ?? "");
    return /^\d+$/.test(id) ? "" : id.replace(/_status_icon_\d+$/, "").toLowerCase();
}

// What a left click on `app`'s item does, from Hyprland's `clients` and the workspaces on show. Many
// apps only ever open their window on it; a second click should put it away again. `lives`: the app is
// in the tray without a window now, so closing its window leaves it there. `close`: the addresses of
// its windows in view, for an app known to live in the tray (`known`); empty: the click is the app's own.
function click(app, clients, shown, known) {
    const wins = (clients ?? []).filter(c => app !== "" && c.mapped !== false && (c.class ?? "").toLowerCase() === app);
    return {
        lives: app !== "" && wins.length === 0,
        close: known.includes(app) ? wins.filter(c => !c.hidden && shown.includes(c.workspace?.id)).map(c => c.address) : []
    };
}
