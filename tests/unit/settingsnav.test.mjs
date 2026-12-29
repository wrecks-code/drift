import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";

// The side list (surfaces/settings/nav.js) and the search (parts/settings/search.js), as one.
const src = ["../../surfaces/settings/nav.js", "../../parts/settings/search.js"].map(f => readFileSync(new URL(f, import.meta.url), "utf8").replace(/^\.pragma library$/m, "")).join("\n");
const N = new Function(src + "; return { groups, groupMeaning, first, cards, banned, bannedWords, bannedOptions, moved, pageId, changedEntry, rowLabels, entry, dropInEntry, sort, strings, search, parse, index, pageTexts, fold, jsImports, moduleValue, rowsPerPage, pageEntry };")();
const dir = new URL("../../parts/", import.meta.url);
const all = readdirSync(dir).map(id => Object.assign(JSON.parse(readFileSync(new URL(id + "/part.json", dir), "utf8")), { id }));
const parts = all.filter(p => p.store).map(p => Object.assign(p, { page: "/parts/" + p.id + "/Settings.qml" }));
const entries = N.sort(parts.map(p => N.entry(p)).concat([N.changedEntry]));
const top = entries.filter(e => !e.parent && !e.on);

test("every group is in the order list, each group's pages together", () => {
    const seen = top.map(e => N.groups.indexOf(e.group));
    assert.ok(seen.every((g, i) => g >= 0 && (i === 0 || g >= seen[i - 1])), JSON.stringify(top.map(e => e.group)));
});
test("the network leads the list, updates and what you changed close it", () => {
    assert.deepEqual(top.slice(0, 2).map(e => e.id), ["driftWifi", "driftBluetooth"]);
    assert.deepEqual(top.slice(-2).map(e => e.name), ["Updates", "Changed"]);
});
test("the list follows the parts' pageAfter, top to bottom", () => {
    assert.equal(top[0].id, N.first);
    for (let i = 1; i < top.length; i++)
        assert.equal(top[i].after, top[i - 1].id, top[i].id);
});
test("a page lands after the one it names; one that names none, or a loop, after the rest of its group", () => {
    const page = (id, name, group, after) => ({ id, name, group, after, parent: "" });
    const list = [page("a", "A", "Desktop", ""), page("b", "B", "Desktop", "a"), page("c", "C", "Desktop", "b"),
                  page("new", "Zed", "Desktop", "a"), page("lone", "Aa", "Desktop", ""),
                  page("x", "X", "Desktop", "y"), page("y", "Y", "Desktop", "x"), page("s", "S", "System", "c")];
    assert.deepEqual(N.sort(list).map(e => e.id), ["a", "new", "b", "c", "lone", "x", "y", "s"]);
});
test("bar widgets have no sidebar entry of their own, they sit under the Bar", () => {
    for (const p of all.filter(p => p.kind === "widget" && !p.group))
        assert.equal(entries.find(e => e.id === p.store).parent, "driftBar", p.id);
    assert.ok(top.some(e => e.id === "driftBar" && e.group === "Desktop"));
});
test("a page that went into another still opens: its id leads to a page that is there", () => {
    for (const [id, to] of Object.entries(N.moved)) {
        assert.ok(!entries.some(e => e.id === id), id);
        assert.ok(entries.some(e => e.id === to), to);
        assert.equal(N.pageId(id), to);
    }
    assert.equal(N.pageId("widgets"), "driftBar");
    assert.equal(N.pageId("driftDock"), "driftDock");
    // By name too: "widgets" finds the bar.
    assert.equal(N.search(entries, {}, "widgets")[0].id, "driftBar");
});
// Every page there was once and where its settings are now: a page of its own, or a section
// of another's. `drift settings <id>`, a link, a kept last page and a search all go by the id.
test("every old page id still leads to its settings", () => {
    const before = ["driftWifi", "driftBluetooth", "driftDisplays", "driftSound", "driftInput", "driftIdle", "driftDrives", "driftStyle", "driftWallpaper", "driftNightLight", "driftHypr", "driftBar", "widgets", "driftDock", "driftNotifications", "driftOsd", "driftDesktop", "driftWorkspaces", "driftOverview", "driftSwitcher", "driftLanding", "driftRules", "driftKeys", "driftLauncher", "driftClipboard", "driftScreenshots", "driftPower", "driftGames", "driftStreaming", "driftRegion", "driftCalendar", "driftAutostart", "driftDefaultApps", "driftUpdates", "changed"];
    const on = { driftNightLight: "driftDisplays", driftOsd: "driftNotifications", driftHomeAssistant: "driftNotifications", driftDesktop: "driftWallpaper", driftSwitcher: "driftOverview", driftLanding: "driftWorkspaces", driftRules: "driftHypr", driftClipboard: "driftScreenshots", driftStreaming: "driftGames" };
    for (const id of before) {
        const e = entries.find(x => x.id === N.pageId(id));
        assert.ok(e, id);
        assert.equal(e.on, on[id] ?? "", id);
        if (e.on)
            assert.ok(top.some(x => x.id === e.on), `${id} on ${e.on}`);
    }
    assert.deepEqual(entries.filter(e => e.on).map(e => e.id).sort(), Object.keys(on).sort());
});
test("the old page names and their words find the settings", () => {
    const words = { "night light": "driftNightLight", "on-screen display": "driftOsd", "volume step": "driftOsd", "right-click menu": "driftDesktop", "desktop": "driftDesktop", "window switcher": "driftSwitcher", "alt+tab": "driftSwitcher", "empty workspace": "driftLanding", "recent picks": "driftLanding", "window rules": "driftRules", "clipboard": "driftClipboard", "leave out passwords": "driftClipboard", "screen recording": "driftScreenshots", "game streaming": "driftStreaming", "sunshine": "driftStreaming", "quiet hours": "driftNotifications", "do not disturb": "driftNotifications", "tray icons of wine apps": "driftGames", "vram": "driftPerformanceMonitor", "ram": "driftPerformanceMonitor", "tiles": "driftQuickSettings", "airplane mode": "driftQuickSettings", "auto-hide": "driftBar", "widgets": "driftBar" };
    for (const [q, id] of Object.entries(words))
        assert.ok(N.search(entries, texts, q).slice(0, 5).some(r => r.id === id), `"${q}" does not find ${id}: ` + JSON.stringify(N.search(entries, texts, q).slice(0, 5).map(r => r.id)));
});
// docs/STANDARDS-SETTINGS.md → The side list: few groups, each saying what is in it, 3 to 7 pages each.
test("every group has a meaning and 3 to 7 pages; every part with a page names one", () => {
    assert.deepEqual(N.groups, Object.keys(N.groupMeaning));
    assert.ok(N.groups.length <= 7, N.groups.join());
    for (const g of N.groups) {
        const n = top.filter(e => e.group === g).length;
        assert.ok(n >= 3 && n <= 7, `${g}: ${n} pages`);
        assert.ok(N.groupMeaning[g].length > 10, g);
    }
    for (const p of parts.filter(p => !(p.kind === "widget" && !p.group) && !p.pageOn))
        assert.ok(N.groups.includes(p.group), `${p.id}: group ${p.group}`);
});
test("every page but the first names one that exists", () => {
    for (const e of top)
        assert.ok(e.id === N.first ? !e.after : entries.some(x => x.id === e.after), e.id + " after " + e.after);
});
// The target structure: the groups, their pages in order, the page names.
test("the sidebar: groups, pages in order, page names", () => {
    const want = {
        Devices: ["Network", "Bluetooth", "Displays", "Sound", "Keyboard & Mouse", "Screen & Sleep", "Drives"],
        Desktop: ["Appearance", "Wallpaper", "Bar", "Dock", "Launcher", "Notifications"],
        "Windows & Workspaces": ["Windows", "Workspaces", "Overview & Switcher"],
        "Tools & Games": ["Keys", "Screenshots & Clipboard", "Power Menu", "Games"],
        System: ["Region & Location", "Calendar", "Autostart", "Default Apps", "Updates", "Changed"]
    };
    assert.deepEqual(N.groups, Object.keys(want));
    const got = {};
    for (const e of top)
        (got[e.group] = got[e.group] || []).push(e.title);
    assert.deepEqual(got, want);
});
test("page names are Title Case, without (Bar) or drift · ", () => {
    const small = new Set(["&", "and", "of", "on", "the"]);
    for (const e of entries)
        for (const w of e.name.split(/[\s-]+/))
            assert.ok(small.has(w) || /^[A-Z0-9]/.test(w), `${e.name}: ${w}`);
});

// The cards of each page (Settings.qml, top-level DriftCard titles; a computed title counts as "").
const pageOf = p => readFileSync(new URL(p.id + "/Settings.qml", dir), "utf8");
const cardTitles = qml => [...qml.matchAll(/^    DriftCard \{\n((?:        .*\n|\n)*?)    \}$/gm)].map(m => (m[1].match(/^        title: "([^"]*)"$/m) || [null, ""])[1]);
const nameOf = id => entries.find(e => e.id === id)?.name;
test("no page\'s first card heading only repeats the page title", () => {
    for (const p of parts) {
        const first = cardTitles(pageOf(p))[0];
        assert.notEqual(first, nameOf(p.store), `${p.id}: first card "${first}" repeats the page title`);
    }
});
test("card titles: the fixed set for the generic cards, in its order, Related last", () => {
    for (const p of parts) {
        const titles = cardTitles(pageOf(p)).filter(t => t !== "");
        for (const t of titles)
            assert.ok(!N.banned.includes(t), `${p.id}: "${t}" is one of ${N.cards.join(", ")}`);
        assert.equal(new Set(titles).size, titles.length, `${p.id}: two cards with one title: ${titles}`);
        const fixed = titles.filter(t => N.cards.includes(t));
        assert.deepEqual(fixed, N.cards.filter(c => fixed.includes(c)), `${p.id}: ${titles}`);
        if (titles.includes("Related"))
            assert.equal(titles[titles.length - 1], "Related", `${p.id}: ${titles}`);
        // Advanced: after the page's own topics, right before Related, folded at first.
        if (titles.includes("Advanced")) {
            assert.equal(titles.filter(t => t !== "Related").pop(), "Advanced", `${p.id}: ${titles}`);
            assert.match(pageOf(p), /title: "Advanced"\n        collapsible: true\n        expanded: false\n/, `${p.id}: Advanced is folded`);
        }
        // The page's own topics come after Behaviour, Show on and Look (what the page does may lead).
        const lastGeneric = Math.max(...["Behaviour", "Show on", "Look"].map(c => titles.indexOf(c)));
        const topics = titles.map((t, i) => [t, i]).filter(([t]) => !N.cards.includes(t));
        assert.ok(topics.filter(([, i]) => i < lastGeneric).length <= 1, `${p.id}: ${titles}`);
        // A widget that folds gets "Behaviour" from the app (kit/DriftDisplayCard.qml): not twice.
        if (p.display)
            assert.ok(!titles.includes("Behaviour"), `${p.id}: has its own Behaviour card above which the app puts another`);
    }
    const display = readFileSync(new URL("../../kit/DriftDisplayCard.qml", import.meta.url), "utf8");
    assert.deepEqual(cardTitles(display), ["Behaviour"]);
});
// Pages that read at a glance: every description is one line of at most 70
// characters and none lists what each option does, on every page. A description built with `? :` or
// `+` is held to the same: each piece of text in it is one such line.
const settingsDir = new URL("../../surfaces/settings/", import.meta.url);
const extra = ["App.qml", "kit/DriftDisplayCard.qml"].map(f => [f, readFileSync(new URL(f, settingsDir), "utf8")]);
test("readable pages: one-line descriptions, no option spelled out", () => {
    const pages = parts.map(p => [p.id, pageOf(p)]).concat(extra);
    const follows = [];
    for (const [id, qml] of pages) {
        for (const [, t] of qml.matchAll(/\bdescription: "([^"]*)"/g))
            assert.ok(t.length <= 70 && !t.includes("\n"), `${id}: too long (${t.length}): ${t}`);
        for (const [, expr] of qml.matchAll(/\bdescription: ([^"\n][^\n]*)/g))
            for (const [, t] of expr.matchAll(/"((?:[^"\\]|\\.)*)"/g))
                assert.ok(t.length <= 70, `${id}: a piece too long (${t.length}): ${t}`);
        // The pieces of a plain `+` read as one line, so the joined text is held to the same.
        for (const [, expr] of qml.matchAll(/\bdescription: ([^"\n][^\n]*)/g)) {
            if (/[?]/.test(expr)) continue;
            const joined = [...expr.matchAll(/"((?:[^"\\]|\\.)*)"/g)].map(m => m[1]).join("");
            assert.ok(joined.length <= 70, `${id}: the joined pieces are too long (${joined.length}): ${joined}`);
        }
        assert.ok(!/description: \(\{/.test(qml), `${id}: a description per option`);
        // A description does not follow the value either: no `? :` on a page value.
        for (const [, expr] of qml.matchAll(/\bdescription: ([^"\n][^\n]*)/g))
            if (/(page\.v\(|page\.on\b|\.mode\b)[^?\n]*\?/.test(expr.replace(/"(?:[^"\\]|\\.)*"/g, '""')))
                follows.push(`${id}: ${expr}`);
    }
    // Left: Game Streaming's line is a live status, not a description of the value; the Launcher's
    // is still to be reworded.
    assert.deepEqual(follows.filter(f => !/^(streaming: page\.on \? page\.statusText|launcher: page\.v\("favoritesStyle"\))/.test(f)), []);
});
// Card rules, on every page, the app's own too, whatever the indent: a card has a title, holds
// at most 6 rows, folds only as "Advanced", has no note in Related or More, and its rows are hidden,
// never greyed out (`enabled:`). The cards are read as a tree: a card is the braces after `DriftCard`,
// its rows the items right inside them.
function block(q, open) {
    let depth = 0, str = false;
    for (let i = open; i < q.length; i++) {
        const c = q[i];
        if (str) { if (c === "\\") i++; else if (c === '"') str = false; continue; }
        if (c === '"') { str = true; continue; }
        if (c === "/" && q[i + 1] === "/") { while (i < q.length && q[i] !== "\n") i++; continue; }
        if (c === "{" && ++depth === 1) continue;
        if (c === "}" && --depth === 0) return [q.slice(open + 1, i), i];
    }
    throw new Error("braces do not close");
}
function items(body) {
    const out = [];
    for (let i = 0; i < body.length; i++) {
        const c = body[i];
        if (c === '"') { for (i++; i < body.length && body[i] !== '"'; i++) if (body[i] === "\\") i++; continue; }
        if (c === "/" && body[i + 1] === "/") { while (i < body.length && body[i] !== "\n") i++; continue; }
        if (c !== "{") continue;
        const [inner, end] = block(body, i);
        const type = body.slice(0, i).match(/(?:^|[\s;])([A-Za-z_][\w.]*)\s*$/)?.[1] ?? "";
        if (/^[A-Z]/.test(type))
            out.push({ type, inner });
        i = end;
    }
    return out;
}
const cardsOf = qml => {
    const out = [];
    for (const m of qml.matchAll(/\bDriftCard\s*\{/g)) {
        const [inner] = block(qml, m.index + m[0].length - 1);
        out.push({ inner, line: qml.slice(0, m.index).split("\n").length });
    }
    return out;
};
const notRows = /^(DriftNote|DriftLink|DriftEmpty|DriftApply|Connections|Timer|Component|FileView|LiveFile|HyprQuery|Process|Instantiator)$/;
const propOf = (inner, name) => {
    let depth = 0, res = null;
    for (const line of inner.split("\n")) {
        const m = depth === 0 && line.match(new RegExp("^\\s*" + name + ":\\s*(.*)$"));
        if (m && res === null) res = m[1];
        for (const c of line.replace(/"(?:[^"\\]|\\.)*"/g, "")) depth += c === "{" ? 1 : c === "}" ? -1 : 0;
    }
    return res;
};
// The pages and the app's own cards; App.qml's are not pages: its untitled cards carry a banner
// (settings.json does not parse, session.json is broken), shown only while that is so.
const everyPage = () => parts.map(p => [p.id, pageOf(p)]).concat(extra);
// A row is hidden, not greyed out, when it does not apply. What may stay greyed: a row while its own
// change is applied (`page.ready`), and the master switch of hardware that is missing or blocked,
// whose description says why.
const mayGreyOut = ["page.ready", "!!page.adapter && Bluetooth.adapterState !== \"blocked\"", "Network.available && Network.wifiHardwareEnabled"];
test("cards: a title (not the first), at most 6 rows, folded only as Advanced, no note in Related or More, no `enabled:` on a row", () => {
    const bad = [];
    for (const [id, qml] of everyPage())
        for (const [n, c] of cardsOf(qml).entries()) {
            const at = `${id}:${c.line}`;
            const title = propOf(c.inner, "title");
            // The first card may have none: it would only repeat the page title.
            if (id !== "App.qml" && n > 0 && (title === null || title === '""'))
                bad.push(`${at}: a card without a title`);
            const kids = items(c.inner);
            const rows = kids.filter(k => !notRows.test(k.type) && /^(Drift|Item$|Column$|Row$)/.test(k.type));
            if (rows.length > 6)
                bad.push(`${at}: ${title} has ${rows.length} rows, at most 6`);
            if (propOf(c.inner, "collapsible") === "true" && title !== '"Advanced"')
                bad.push(`${at}: a folded card is Advanced, not ${title}`);
            if (/^"(Related|More)"$/.test(title) && kids.some(k => k.type === "DriftNote"))
                bad.push(`${at}: a note inside ${title}`);
            for (const r of kids)
                if (propOf(r.inner, "enabled") !== null && !mayGreyOut.includes(propOf(r.inner, "enabled")))
                    bad.push(`${at}: ${r.type} is greyed out with enabled:, hide it`);
        }
    assert.deepEqual(bad, []);
});
// A row's title is not its card's title again ("Source / Source", a card "Style" for one row
// "Style"): the card names the topic, the row says what it does there. Case and punctuation aside.
const same = t => t.toLowerCase().replace(/[^a-z0-9]+/g, " ").trim();
const echoes = qml => {
    const out = [];
    const walk = (n, card) => {
        if (n.type === "DriftCard")
            card = /^"([^"]*)"$/.exec(n.props.title || "")?.[1] ?? "";
        else if (card && /^Drift/.test(n.type))
            for (const p of ["text", "title", "label"]) {
                const t = /^"([^"]*)"$/.exec(n.props[p] || "")?.[1];
                if (t && same(t) === same(card))
                    out.push(`${card} / ${t}`);
            }
        n.children.forEach(c => walk(c, card));
    };
    walk(N.parse(qml), "");
    return out;
};
test("a row's title never repeats its card's title", () => {
    assert.deepEqual(echoes('DriftPage {\n    DriftCard {\n        title: "Style"\n        DriftSelect { text: "style" }\n        DriftToggle { text: "Style of the bar" }\n    }\n}'), ["Style / style"]);
    // App.qml is the app, not a page: its cards are banners without a title.
    assert.deepEqual(everyPage().filter(([id]) => id !== "App.qml").flatMap(([id, qml]) => echoes(qml).map(e => `${id}: ${e}`)), []);
});
// An empty list is a DriftEmpty, not an info note: a DriftNote whose `visible` is a list
// having no entries fails.
test("an empty list is a DriftEmpty, not a DriftNote", () => {
    const pages = parts.map(p => [p.id, pageOf(p)]).concat(extra);
    for (const [id, qml] of pages)
        for (const [, body] of qml.matchAll(/\bDriftNote \{([^}]*)\}/g))
            assert.ok(!/\bvisible:\s*(?:[\w.?]+\s*&&\s*)?[\w.?]+\.length === 0\s*(?:\n|$)/.test(body), `${id}: a note stands in for an empty list: ${body.trim().slice(0, 80)}`);
});
// A link takes its name, icon and line from the page it opens (kit/DriftLink.qml, part.json
// `name`, `icon`, `hint` or `what`); a page sets only `hint`, where the link means less there.
const linksOf = p => [...pageOf(p).matchAll(/DriftLink \{([^}]*)\}/g)].map(m => ({ body: m[1], to: (m[1].match(/\bto: "([^"]+)"/) || [])[1] }));
test("a list the user orders has a reset row, and removing asks twice", () => {
    for (const p of parts) {
        const q = pageOf(p);
        for (const m of q.matchAll(/(?:DriftReorderList\s*\{|component \w+: DriftReorderList\s*\{)([\s\S]*?)\n {4,8}delegate:/g))
            assert.ok(/resets: page\.resets/.test(m[1]) && /resetKeys: \[/.test(m[1]), p.id + ": a DriftReorderList without resets and resetKeys");
        assert.ok(!/\bconfirming\b|page\.removing/.test(q), p.id + ": its own remove-twice state, use DriftRemoveButton");
        assert.ok(!/iconName: "delete(_forever)?"/.test(q), p.id + ": a bin of its own, use DriftRemoveButton");
    }
});

test("a link names no title or icon of its own, and opens a page that exists", () => {
    for (const p of parts)
        for (const l of linksOf(p)) {
            assert.ok(!/\b(title|iconName):/.test(l.body), `${p.id}: the link to ${l.to} sets its own ${l.body.trim()}`);
            assert.ok(parts.some(q => q.store === l.to), `${p.id}: no page ${l.to}`);
        }
});
test("links lead both ways: when A links to B, B links back to A or its part.json says why not", () => {
    const one = [];
    for (const a of parts)
        for (const l of linksOf(a)) {
            const b = parts.find(q => q.store === l.to);
            if (!b || b === a)
                continue;
            const why = typeof b.oneWay === "string" ? b.oneWay : (b.oneWay || {})[a.store];
            if (!why && !linksOf(b).some(x => x.to === a.store))
                one.push(`${a.store} -> ${b.store}`);
        }
    assert.deepEqual(one, []);
});
test("the battery warnings sit on the Power Menu, whose store holds them", () => {
    const idle = pageOf(parts.find(p => p.id === "idle")), power = pageOf(parts.find(p => p.id === "power"));
    assert.ok(cardTitles(power).includes("Battery"));
    assert.ok(!cardTitles(idle).includes("Battery"));
    assert.match(idle, /DriftLink \{ to: "driftPower"/);
});

// Which store's keys a page writes: its own store, plus any other DriftPage it holds
// (`readonly property DriftPage x: DriftPage { store: … }`) whose rows say `page: page.x`.
const writes = p => {
    const qml = pageOf(p);
    const own = (qml.match(/^    store: "(\w+)"$/m) || [])[1];
    const others = Object.fromEntries([...qml.matchAll(/property DriftPage (\w+): DriftPage \{\s*store: "(\w+)"/g)].map(m => [m[1], m[2]]));
    const out = [];
    for (const m of qml.matchAll(/\bpage: page(?:\.(\w+))?;[^\n}]*?\bkey: "(\w+)"|\bkey: "(\w+)"[^\n}]*?\bpage: page(?:\.(\w+))?\b/g)) {
        const via = m[1] || m[4], key = m[2] || m[3];
        out.push((via ? others[via] : own) + "." + key);
    }
    return out;
};
test("no setting is written by two pages", () => {
    const by = {};
    for (const p of parts)
        for (const k of new Set(writes(p)))
            (by[k] = by[k] || []).push(p.id);
    const twice = Object.entries(by).filter(([, ps]) => ps.length > 1);
    assert.deepEqual(twice, []);
    assert.ok(writes(parts.find(p => p.id === "power")).includes("driftPower.batteryAlerts"));
});
test("the same thing has the same word on every page", () => {
    for (const p of parts)
        for (const m of pageOf(p).matchAll(/"((?:[^"\\\n]|\\.)*)"/g))
            for (const [w, use] of Object.entries(N.bannedWords))
                assert.ok(!new RegExp("\\b" + w + "\\b").test(m[1]), `${p.id}: "${m[1]}" says "${w}"; every page says "${use}"`);
});
// The popouts and widgets say the same words: their heading's tooltips, their rows, their pages.
const popoutFiles = all.flatMap(p => readdirSync(new URL(p.id + "/", dir)).filter(f => /^(Widget|\w*Popout|\w*Page)\.qml$/.test(f)).map(f => p.id + "/" + f));
test("popouts and widgets use the same words as the pages", () => {
    assert.ok(popoutFiles.includes("quickSettings/WifiPage.qml") && popoutFiles.includes("updateNews/Widget.qml"), popoutFiles.join());
    for (const f of popoutFiles)
        for (const m of readFileSync(new URL(f, dir), "utf8").matchAll(/"((?:[^"\\\n]|\\.)*)"/g))
            for (const [w, use] of Object.entries(N.bannedWords))
                assert.ok(!new RegExp("\\b" + w + "\\b").test(m[1]), `${f}: "${m[1]}" says "${w}"; every place says "${use}"`);
});
test("an option that turns the thing off is \"Off\"", () => {
    for (const p of parts)
        // A number is a measure (a distance of 0 is "None"), not something turned off.
        for (const m of pageOf(p).matchAll(/\{\s*(?:label: "([^"]*)",\s*value: ([^,}]+)|value: ([^,}]+),\s*label: "([^"]*)")\s*\}/g)) {
            const label = m[1] ?? m[4], value = (m[2] ?? m[3]).trim();
            assert.ok(/^-?[\d.]+$/.test(value) || !N.bannedOptions.includes(label), `${p.id}: option "${label}"; say "Off"`);
        }
});
test("every page has its own icon", () => {
    const seen = {};
    for (const e of entries) {
        assert.ok(!seen[e.icon], `${e.name} and ${seen[e.icon]} share the icon ${e.icon}`);
        seen[e.icon] = e.name;
    }
});
test("the Changed page is last in System, found by \"changed\", and names each key by its row", () => {
    const system = top.filter(e => e.group === "System");
    assert.equal(system[system.length - 1].id, "changed");
    assert.ok(N.search(entries, {}, "modified").some(h => h.id === "changed"));
    assert.deepEqual(N.rowLabels('DriftPage {\nDriftCard { title: "Look"\nDriftSlider { page: page; key: "gapsIn"; text: "Gaps between windows" }\nDriftToggle { page: page; key: "blurPopups" } } }'),
        { gapsIn: "Gaps between windows", blurPopups: "Look" });
});
// A row that leaves its label and options to part.json `settings` is found by them, and the
// Changed page names it by its declared label.
test("a declared label and its options are searched and named like the page's own", () => {
    const qml = 'DriftPage {\nDriftCard { title: "Look"\nDriftSegments { page: page; key: "layout" }\nDriftToggle { page: page; key: "on"; text: "Own" } } }';
    const declared = { layout: { label: "Layout", options: [{ value: "dwindle", label: "Split" }, { value: "master", label: "Main" }] }, on: { label: "Declared" } };
    assert.deepEqual(N.strings(qml, { declared }), ["Look", "Layout", "Split", "Main", "Own"]);
    assert.deepEqual(N.rowLabels(qml, declared), { layout: "Layout", on: "Own" });
    assert.ok(firsts("slide sideways").some(r => r.id === "driftHypr"), "an option label of hypr's part.json");
    assert.ok(firsts("gaps between windows").some(r => r.id === "driftHypr"));
});
// The app's only switch is at the top of a page, so an optional part without one can only be
// switched with `drift parts off`.
test("every optional part has a page, so its switch is in the app", () => {
    for (const p of all.filter(p => p.optional))
        assert.ok(p.store && entries.find(e => e.id === p.store)?.optional, p.id);
});
test("optional parts carry their off note", () => {
    const dock = entries.find(e => e.id === "driftDock");
    assert.ok(dock.optional && dock.offNote.length > 0);
    assert.ok(!entries.find(e => e.id === "driftBar").optional);
});
test("a drop-in widget is an entry under the Bar with its store id as page id", () => {
    const e = N.dropInEntry({ id: "agenda", storeId: "widget:agenda", name: "Agenda", icon: "event", description: "", settingsUrl: "file:///x/Settings.qml" });
    assert.equal(e.id, "widget:agenda");
    assert.equal(e.parent, "driftBar");
    assert.equal(e.url, "file:///x/Settings.qml");
});
test("page strings: titles, texts and hints, escapes undone, no duplicates", () => {
    const qml = 'DriftPage {\nDriftCard { title: "Tray"; description: "Icons \\"hidden\\" here" }\nDriftToggle { text: "Blur what is behind it" }\nDriftToggle { text: "Blur what is behind it" }\nid: "x" }';
    assert.deepEqual(N.strings(qml), ["Tray", 'Icons "hidden" here', "Blur what is behind it"]);
});

// The search index as the app builds it (App.qml `texts`): each page, the kit's Show on row, and the
// Behaviour card above a widget that folds.
const kitDir = new URL("../../kit/", import.meta.url);
const W = new Function(readFileSync(new URL("bar/widget.js", kitDir), "utf8").replace(/^\.pragma library$/m, "") + "; return { modes };")();
const kit = { DriftMonitors: readFileSync(new URL("DriftMonitors.qml", kitDir), "utf8") };
const displayQml = readFileSync(new URL("DriftDisplayCard.qml", kitDir), "utf8");
const folds = p => p.kind === "widget" && !!p.display;
// The page's JS modules, as App.qml reads them (`jsImports`).
const modulesOf = p => Object.fromEntries(N.jsImports(pageOf(p)).map(m => [m.alias, readFileSync(new URL(p.id + "/" + m.file, dir), "utf8")]));
const texts = Object.fromEntries(parts.map(p => [p.store, N.pageTexts(pageOf(p), kit, folds(p) ? displayQml : null, { "W.modes": W.modes }, modulesOf(p), p.settings)]));
const hits = q => N.search(entries, texts, q).filter(r => r.hit !== "");
// The first row of each page a search lists.
const firsts = q => hits(q).filter(r => !r.more);

test("every page file is read as a tree, none falls back to nothing", () => {
    for (const p of parts)
        assert.doesNotThrow(() => N.parse(pageOf(p)), p.id);
    assert.doesNotThrow(() => N.parse(kit.DriftMonitors));
    assert.doesNotThrow(() => N.parse(displayQml));
});
test("every hit names a row or a card that reveal() can mark", () => {
    const literal = (qml, s) => qml.includes(JSON.stringify(s)) || qml.includes('"' + s.replace(/"/g, '\\"') + '"');
    const cardsOf = qml => {
        const out = [];
        (function walk(n) {
            if (n.type === "DriftCard" && /^"/.test(n.props.title || ""))
                out.push(JSON.parse(n.props.title));
            n.children.forEach(walk);
        })(N.parse(qml));
        return out;
    };
    for (const p of parts) {
        const qml = pageOf(p);
        for (const x of texts[p.store]) {
            const src = x.where === "display" ? displayQml : qml;
            assert.ok(x.mark !== "" || x.card !== "", `${p.id}: "${x.text}" has neither row nor card`);
            if (x.card !== "")
                assert.ok(cardsOf(src).includes(x.card), `${p.id}: "${x.text}": no card "${x.card}"`);
            if (x.mark !== "")
                // A declared label (part.json `settings`) is the row's text at run time.
                assert.ok(literal(src, x.mark) || literal(kit.DriftMonitors, x.mark) || Object.values(p.settings || {}).some(d => d.label === x.mark), `${p.id}: "${x.text}": no row "${x.mark}"`);
        }
    }
});
test("compact finds every widget with a Display card, on that card", () => {
    const want = parts.filter(folds).map(p => p.store).sort();
    assert.ok(want.length > 3);
    const got = firsts("compact").filter(r => r.where === "display");
    assert.deepEqual(got.map(r => r.id).sort(), want);
    assert.ok(got.every(r => r.card === "Behaviour"));
    for (const id of want)
        assert.ok(texts[id].some(x => x.text === "Expand on hover" && x.where === "display"), id);
});
test("the kit's Show on row is found on every page that has it", () => {
    // Games and Workspaces pick one monitor (`single: true`): Focused monitor and the monitors, no modes.
    const want = parts.filter(p => /\bDriftMonitors \{/.test(pageOf(p)) && !/single: true|custom: true/.test(pageOf(p))).map(p => p.store).sort();
    assert.ok(want.length > 3);
    const got = firsts("these monitors");
    assert.deepEqual(got.map(r => r.id).sort(), want);
    // The bar's first is "Hide on", in the card above.
    assert.ok(got.every(r => r.mark === "Monitors" || r.id === "driftBar"), JSON.stringify(got));
    const one = hits("focused monitor").filter(r => r.mark === "Monitor").map(r => r.id).sort();
    assert.deepEqual(one, ["driftGames"]);
    // Workspaces' picker sits in its folded Advanced card; "focused monitor" finds a note there first.
    assert.deepEqual(hits("monitor at login").map(r => [r.id, r.mark]), [["driftWorkspaces", "Monitor at login"]]);
});
test("the stand-in texts of previews are no hits", () => {
    const stand = ["Aa 18:06", "48°", "APPS", "brave", "Pull requests · GitHub"];
    for (const [id, list] of Object.entries(texts))
        for (const x of list)
            assert.ok(!stand.includes(x.text) || x.card === x.text, `${id}: "${x.text}" is a preview's stand-in`);
    for (const q of ["Aa 18:06", "48°", "Pull requests · GitHub"])
        assert.deepEqual(hits(q), [], q);
    // An app's name as an example: no page's line has one.
    assert.deepEqual(hits("brave"), []);
    const qml = 'DriftPage {\nDriftCard { title: "Look"\nDriftTiles { key: "x"; text: "Style"; preview: Component { DriftLabel { text: "Sample text" } } }\nItem { Text { text: "Stand-in" } } } }';
    assert.deepEqual(N.strings(qml), ["Look", "Style"]);
});
test("a runtime text: both branches are found, the keys and compared values are not", () => {
    const qml = 'DriftPage {\nDriftCard { title: "Look"\nDriftSegments { key: "style"; text: "Cards"; description: page.v("style") === "preview" ? "A still of the window" : "Only the icon"; options: [{ label: "Preview", value: "preview" }] } } }';
    const x = N.index(qml);
    assert.deepEqual(x.map(i => i.text), ["Look", "Cards", "A still of the window", "Only the icon", "Preview"]);
    assert.ok(x.slice(1).every(i => i.mark === "Cards" && i.card === "Look"));
});
test("a hit on a hidden row says what shows it and rings its card", () => {
    const one = (q, id) => hits(q).find(r => r.id === id);
    const date = one("your own format", "driftDate");
    assert.equal(date.hit, "Your own format");
    assert.equal(date.when, "shown when Format is Your own");
    assert.equal(date.mark, "Your own format");
    assert.equal(date.card, "Look");
    assert.equal(one("low at", "driftPower").when, "shown when this is a laptop and Warn when the battery is low is on");
    assert.equal(one("closed with an external monitor", "driftIdle").when, "shown when this is a laptop");
    assert.equal(hits("low at")[0].id, "driftPower");
    assert.equal(one("how often", "driftWallpaper").when, "shown when Change the picture by itself is on and When is At intervals");
    // A condition it cannot put in words still says the row is not always there.
    assert.match(N.index('DriftPage {\nDriftCard { title: "Look"\nDriftToggle { visible: page.ready || x; text: "Thing" } } }')[1].when, /^shown only in some cases$/);
    // What is always there says nothing more.
    assert.equal(hits("height, text and icons").find(r => r.id === "driftBar")?.when, "");
});
test("search: name first, then description, then page text; every word must match", () => {
    const texts = { driftBar: ["Blur what is behind it"], driftDock: ["Blur what lies behind the dock"] };
    const r = N.search(entries, texts, "blur behind");
    assert.deepEqual(r.map(x => x.id).slice(0, 2), ["driftBar", "driftDock"]);
    assert.equal(r[0].hit, "Blur what is behind it");
    assert.equal(N.search(entries, texts, "dock")[0].id, "driftDock");
    assert.equal(N.search(entries, texts, "dock")[0].hit, "");
    assert.deepEqual(N.search(entries, texts, "blur dock").map(x => x.id), ["driftDock"]);
    assert.deepEqual(N.search(entries, texts, "   "), []);
    // The words as typed, in a row, go before the same words apart.
    assert.deepEqual(N.search(entries, { driftBar: ["Blur what is behind it"], driftDock: ["Blur behind the dock"] }, "blur behind").map(x => x.id).slice(0, 2), ["driftDock", "driftBar"]);
});
test("a part others use names them under its switch", () => {
    const of = id => N.entry(parts.find(p => p.id === id), all);
    assert.deepEqual(of("dock").usedBy.slice().sort(), ["Launcher", "Notifications", "On-Screen Display"]);
    assert.deepEqual(of("calendar").usedBy.slice().sort(), ["All-Day Events", "Next Meeting"]);
    assert.deepEqual(of("clipboard").usedBy, []);
    assert.deepEqual(N.entry(parts.find(p => p.id === "dock")).usedBy, []);
});
// Everyday words: what people type for a setting, and the page it is on. Without
// the pages' own words each of these found nothing, or not this page.
const everyday = {
    wifi: "driftWifi", ethernet: "driftWifi", color: "driftStyle", theme: "driftStyle", transparency: "driftStyle", transparent: "driftStyle",
    rounded: "driftStyle", "font size": "driftStyle", shortcut: "driftKeys", hotkey: "driftKeys", keybind: "driftKeys",
    sensitivity: "driftInput", startup: "driftAutostart", dnd: "driftNotifications", speaker: "driftSound", clock: "driftTime",
    hibernate: "driftIdle", "screen timeout": "driftIdle", "default browser": "driftDefaultApps", timezone: "driftRegion",
    tiling: "driftHypr", "blue light": "driftNightLight"
};
test("everyday words find their page", () => {
    for (const [q, id] of Object.entries(everyday))
        assert.ok(N.search(entries, texts, q).slice(0, 3).some(r => r.id === id), `"${q}" does not find ${id}: ` + JSON.stringify(N.search(entries, texts, q).slice(0, 3).map(r => r.id)));
    // "transparency" lands on the row it means.
    assert.equal(N.search(entries, texts, "transparency")[0].mark, "Panel opacity");
});
test("case, hyphens and colour/color are folded", () => {
    assert.equal(N.fold("Wi-Fi Colour Centre"), "wifi color center");
    const t = { driftBar: ["Panel colour"] };
    assert.deepEqual(N.search(entries, t, "COLOR").filter(r => r.hit).map(r => r.hit), ["Panel colour"]);
    assert.deepEqual(N.search(entries, { driftBar: ["Wi-Fi name"] }, "wifi").filter(r => r.hit).map(r => r.id), ["driftBar"]);
});
test("a page lists every row that matches, up to three, together", () => {
    const r = N.search(entries, texts, "opacity");
    const rows = r.filter(x => x.hit).map(x => x.id + ": " + x.hit);
    assert.deepEqual(rows, ["driftStyle: Panel opacity", "driftBar: Opacity", "driftBar: Opacity when it slides in"]);
    assert.deepEqual(r.map(x => x.more), [false, false, true]);
    const t = { driftBar: ["Size one", "Size two", "Size three", "Size four"] };
    const bar = N.search(entries, t, "size").filter(x => x.id === "driftBar");
    assert.equal(bar.length, N.rowsPerPage);
    // The same row found by two of its lines is listed once.
    const one = N.search(entries, { driftBar: [{ text: "Blur", mark: "Blur", card: "Look" }, { text: "Blur strength", mark: "Blur", card: "Look" }] }, "blur").filter(x => x.id === "driftBar");
    assert.equal(one.length, 1);
});
test("option lists in a page's JS module are found", () => {
    assert.ok(hits("screen off").some(r => r.id === "driftIdle" && r.mark === "Lid closed with an external monitor"), JSON.stringify(hits("screen off")));
    assert.equal(N.moduleValue("var A = [1, 2];\nvar B = [{ label: \"x;y\" }];\n", "B"), '[{ label: "x;y" }]');
    assert.deepEqual(N.jsImports('import "defaults.js" as D\nimport "idle.js" as Idle\nimport "../../kit/a.js" as A'), [{ alias: "Idle", file: "idle.js" }, { alias: "A", file: "../../kit/a.js" }]);
});
test("rowKeywords name a row or card of the page", () => {
    for (const p of parts)
        for (const row of Object.keys(p.rowKeywords || {}))
            assert.ok(texts[p.store].some(x => x.mark === row || x.card === row), `${p.id}: rowKeywords "${row}" is no row or card of its page`);
});

// The open page's sections in the side list.
const S = new Function(readFileSync(new URL("../../surfaces/settings/nav.js", import.meta.url), "utf8").replace(/^\.pragma library$/m, "") + "; return { sectionAt, walk, sectionsFrom, sections };")();
test("the section in view: the last whose top reached the line; at the end the one under the pointer", () => {
    assert.equal(S.sectionAt([100, 400, 900], 50, false, -1), -1);
    assert.equal(S.sectionAt([100, 400, 900], 450, false, -1), 1);
    // Before the end the pointer changes nothing.
    assert.equal(S.sectionAt([100, 400, 900], 450, false, 950), 1);
    // On-Screen Display at its end: Behaviour, Show on, Look, Keys, Related; the line is in
    // Show on, Look, Keys and Related all show.
    const osd = [0, 300, 700, 900, 1100];
    assert.equal(S.sectionAt(osd, 450, true, 750), 2, "pointer over Look: Look");
    assert.equal(S.sectionAt(osd, 450, true, 950), 3, "pointer over Keys: Keys");
    assert.equal(S.sectionAt(osd, 450, true, -1), 1, "pointer outside: the last scrolled section, no jump to Related");
    assert.equal(S.sectionAt(osd, 450, true, 460), 1, "pointer over Show on's last rows: Show on");
    assert.equal(S.sectionAt([], 450, true, 500), -1);
});
test("Up and Down walk into the open page's sections, then on to the next page", () => {
    assert.deepEqual(S.walk(2, 5, -1, 3, 1), { page: 2, section: 0 });
    assert.deepEqual(S.walk(2, 5, 2, 3, 1), { page: 3, section: -1 });
    assert.deepEqual(S.walk(2, 5, 0, 3, -1), { page: 2, section: -1 });
    assert.deepEqual(S.walk(2, 5, -1, 3, -1), { page: 1, section: -1 });
    assert.deepEqual(S.walk(2, 5, -1, 0, 1), { page: 3, section: -1 });
    assert.equal(S.walk(4, 5, -1, 0, 1), null);
    assert.equal(S.walk(0, 5, -1, 0, -1), null);
    assert.ok(S.sectionsFrom === 2);
});
test("sections: a page's own cards from two on, never More, Advanced or Related", () => {
    const of = (...titles) => S.sections(titles.map(title => ({ title }))).map(c => c.title);
    assert.deepEqual(of("Behaviour", "Look", "More", "Advanced", "Related"), ["Behaviour", "Look"]);
    assert.deepEqual(of("Behaviour", "Advanced", "Related"), []);
    assert.deepEqual(S.sections(undefined), []);
});

// One wording for a search with no hit, and no full stop after a line that is no sentence: a row's
// or card's description, an empty list's line.
test("\"No matches\" is the one form; descriptions and empty lines end without a full stop", () => {
    const pages = parts.map(p => [p.id, pageOf(p)]).concat(extra, [["kit/DriftMonitors", kit.DriftMonitors]]);
    const bad = [];
    for (const [id, qml] of pages) {
        for (const [t] of qml.matchAll(/"No [\w ]*match(?:es)?"/g))
            if (t !== '"No matches"')
                bad.push(`${id}: ${t}, not "No matches"`);
        for (const [, t] of qml.matchAll(/\bdescription: "((?:[^"\\]|\\.)*)"/g))
            if (/[^.]\.$/.test(t))
                bad.push(`${id}: description ends with a full stop: ${t}`);
        for (const [, body] of qml.matchAll(/\bDriftEmpty \{([^}]*)\}/g))
            for (const [, t] of body.matchAll(/\btext: "((?:[^"\\]|\\.)*)"/g))
                if (/[^.]\.$/.test(t))
                    bad.push(`${id}: empty line ends with a full stop: ${t}`);
    }
    assert.deepEqual(bad, []);
});
test("no page hides the kit's own `sections` behind a property of that name: the side list reads it", () => {
    for (const p of parts)
        assert.doesNotMatch(pageOf(p), /^    (?:readonly )?property \w+ sections\b/m, p.id);
});
