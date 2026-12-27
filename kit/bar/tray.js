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
