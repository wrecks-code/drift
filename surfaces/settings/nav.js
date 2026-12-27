.pragma library

// The settings app's navigation: which pages there are, in which group and order. Pure functions
// (tests/unit/settingsnav.test.mjs); App.qml feeds them the parts (kit/qs/Parts:
// parts/<id>/part.json). The search is parts/settings/search.js.

// The side list's groups, top to bottom, each with what belongs in it (docs/STANDARDS.md →
// The side list): every part with a page names one in part.json `group` (lint), 3 to 7 pages each
// (tests/unit/settingsnav.test.mjs). Bar widgets have no entry of their own: they sit under
// the Bar (`parent`), whose picture opens them, so fifteen widget pages don't bury the rest.
var groupMeaning = {
    "Devices": "The computer's hardware and what connects to it",
    "Desktop": "How Drift looks and what it keeps on the screen",
    "Windows & Workspaces": "Arranging windows and moving between them",
    "Tools & Games": "What you call up with a key, the keys, and playing games",
    "System": "Region, calendar, apps at login, default apps, updates and what you changed"
};
var groups = Object.keys(groupMeaning);
// The order inside a group is the parts' own: a page comes right after the page its part.json
// `pageAfter` names (Wi-Fi first, the order of the target structure), a new one after the
// last page of its group, or where its author puts it. A page that names none comes last, by name.
// The page the app opens on:
var first = "driftWifi";

// Card titles on a page (docs/STANDARDS.md, Settings): the generic cards take these names and come
// in this order, the page's own topics (Networks, Lid, CPU …) after Look, then More for the
// external tools that go further (pavucontrol, nm-connection-editor …), the folded Advanced
// card for what is rarely changed, Related last. What the
// page does may lead under its topic's name instead (the bar's Layout). `banned`: the names the structure
// found for the same cards.
var cards = ["Behaviour", "Show on", "Look", "More", "Advanced", "Related"];
// Words a page never shows, each with the one every page uses for it: what the user reads
// in a label, a title or a description.
var bannedWords = { "Center": "Centre", "Medium": "Normal", "Maximum width": "Widest title", "When busy": "When above", "When full": "When above", "Appears from": "From", "Stay for": "Stays for", "Rate in": "Value as", "Wi-Fi settings": "Network settings", "Fetch the calendar again": "Refresh", "Count system updates again": "Refresh" };
// An option that turns the thing off is "Off", never these.
var bannedOptions = ["Nothing", "None"];
var banned = ["Popup", "Toast", "Picking", "In the bar", "Bell", "Text", "Hiding", "When", "Format", "Size", "Cards", "Starting apps", "When it appears", "Keep these settings?", "Set up in custom.lua"];

// Page ids that are gone and the page each one's settings are on now: `drift settings <id>`, a last
// page kept from before and a link still open it. Widgets went into the Bar.
var moved = { widgets: "driftBar" };
function pageId(id) {
    return moved.hasOwnProperty(id) ? moved[id] : id;
}

// The app's own page listing every setting that differs from its default, last in System.
// App.qml gives it its file (for search).
var changedEntry = { id: "changed", after: "driftUpdates", name: "Changed", title: "Changed", on: "", icon: "difference", group: "System", parent: "", file: "", what: "Every setting that differs from its default, with a reset each", keywords: ["changed", "modified", "default", "stock", "reset"] };

// The first login's page (Welcome.qml), opened by `drift settings welcome` alone: `hidden`, so no line
// in the side list, no search result, and never the page the app opens on again.
var welcomeEntry = { id: "welcome", after: "", name: "Welcome", title: "Welcome to Drift", on: "", icon: "waving_hand", group: "", parent: "", file: "", what: "", hidden: true };

// One sidebar entry from a part with a page (Parts.list: part.json + id, page): { id, part, name,
// title (the page's name, part.json `pageName`, where it holds more than the part), on (the page its
// settings are shown on, `pageOn`: it has no line in the list of its own), icon, group, parent, file, what, optional, offNote, usedBy }; the page id is the part's store id.
// Bar widgets (kind widget without a group of their own) get parent "driftBar" in Panels. `all`
// (Parts.list) gives `usedBy`: the names of the parts whose part.json `uses` lists it.
function entry(part, all) {
    var widget = part.kind === "widget" && !part.group;
    return {
        id: part.store,
        after: part.pageAfter || "",
        part: part.id,
        name: part.name,
        title: part.pageName || part.name,
        on: part.pageOn || "",
        icon: part.icon || "settings",
        group: part.group || "Panels",
        parent: widget ? "driftBar" : "",
        file: part.page,
        pageUrl: part.pageUrl || "",
        what: part.what || "",
        optional: !!part.optional,
        offNote: part.offNote || "",
        keywords: part.keywords || [],
        rowKeywords: part.rowKeywords || {},
        usedBy: (all || []).filter(function (q) { return (q.uses || []).indexOf(part.id) !== -1; }).map(function (q) { return q.name; })
    };
}

// A drop-in widget (UserWidgets) as an entry under the Bar: page id "widget:<folder>".
function dropInEntry(w) {
    return { id: w.storeId, part: "", name: w.name, title: w.name, on: "", icon: w.icon, group: "Panels", parent: "driftBar", file: "", url: w.settingsUrl, what: w.description || "Your own widget (" + w.id + ")", optional: false, offNote: "", dropIn: w.id };
}

// {page id: its place} from `after`: a page follows the one it names, depth first; of two that name
// the same page, the one no page follows comes first (a new page lands right where it said), then by
// name. Pages that name none (or one that isn't there) and that no page follows are left out.
function places(entries) {
    var byName = function (a, b) { return a.name.localeCompare(b.name); };
    var ids = {};
    entries.forEach(function (e) { ids[e.id] = true; });
    var next = {};
    entries.forEach(function (e) {
        if (e.after && ids[e.after] && e.after !== e.id)
            (next[e.after] = next[e.after] || []).push(e);
    });
    var rank = {};
    var n = 0;
    var visit = function (e) {
        if (rank[e.id] !== undefined)
            return;
        rank[e.id] = n++;
        (next[e.id] || []).slice().sort(function (a, b) {
            return (next[a.id] ? 1 : 0) - (next[b.id] ? 1 : 0) || byName(a, b);
        }).forEach(visit);
    };
    entries.filter(function (e) { return !(e.after && ids[e.after]) && next[e.id]; }).sort(byName).forEach(visit);
    return rank;
}

// Sidebar order: groups as above, then `places`, then by name. Entries under a parent keep the
// order they came in (the bar widgets' list).
function sort(entries) {
    var top = entries.filter(function (e) { return !e.parent && !e.on; });
    var place = places(top);
    var rank = function (e) {
        return place[e.id] === undefined ? top.length : place[e.id];
    };
    var out = [];
    groups.forEach(function (g) {
        out = out.concat(top.filter(function (e) { return e.group === g; }).map(function (e, n) { return [e, n]; }).sort(function (a, b) {
            return rank(a[0]) - rank(b[0]) || a[0].name.localeCompare(b[0].name) || a[1] - b[1];
        }).map(function (x) { return x[0]; }));
    });
    return out.concat(entries.filter(function (e) { return !!e.parent || !!e.on; }));
}

// A page's sections in the side list: its own topics, for a page with this many or more,
// then the parts shown on it (`guests`), which are always there.
// The cards every page may end with say nothing about the page.
var sectionsFrom = 2;
var notSections = ["More", "Advanced", "Related"];
function sections(cards, guests) {
    var own = (cards || []).filter(function (c) { return notSections.indexOf(c.title) < 0; });
    var more = guests || [];
    return more.length > 0 || own.length >= sectionsFrom ? own.concat(more) : [];
}

// The section in view: the last whose top (`tops`, page coordinates, top to bottom) has reached
// `y`, the line just under the top of the view; -1 above the first. Once the page can't scroll
// further (`atEnd`) the sections below can no longer reach the line: then the one under the
// pointer (`pointer`, page coordinates; -1 while the pointer is not over the page) is in view, and
// without the pointer the mark stays where the scroll left it.
function sectionAt(tops, y, atEnd, pointer) {
    var under = function (line) {
        var at = -1;
        for (var i = 0; i < tops.length; i++)
            if (tops[i] <= line)
                at = i;
        return at;
    };
    var at = under(y);
    return atEnd && pointer >= 0 ? Math.max(at, under(pointer)) : at;
}

// Up or Down (`by`) through the side list with the open page's sections in it: from page `page`
// (index in `count` pages) at section `section` (-1: the page's top) of its `sections`. Returns
// { page, section }: the same page and another section (-1: back to its top), or another page at
// its top; null at either end.
function walk(page, count, section, sections, by) {
    var s = section + by;
    if (s >= -1 && s < sections)
        return { page: page, section: s };
    var p = page + by;
    if (p < 0 || p >= count)
        return null;
    return { page: p, section: -1 };
}
