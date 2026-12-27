import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "kit/qs"
import "kit/qs/power.js" as P
import "kit/launch"
import "kit/launch/paste.js" as Paste
import "kit/qs/hypr.js" as Hypr
import "calc.js" as Calc
import "emoji.js" as Emoji
import "files.js" as Files
import "symbols.js" as Symbols
import "web.js" as Web
import "parts/settings"
import "parts/settings/search.js" as SettingsSearch

// What the query finds: apps, open windows, Drift's settings pages,
// system actions, files, web searches, the calculator, emoji and symbols, and the most-used row. Reads the query from the launcher (`l`), counts from its store.
Scope {
    id: search

    required property var l
    readonly property string q: l.q
    readonly property string ql: l.ql

    // "<key> <term>" searches that site; anything else goes to the engine picked in Settings →
    // Launcher (web.js). A recent web pick stores its key, "" for that engine.
    readonly property var defaultEngine: Web.engine(Config.conf.webEngine, Config.conf.webEngineUrl)
    readonly property var engines: ({
            g: {
                name: "Google",
                url: "https://www.google.com/search?q=",
                icon: "google"
            },
            yt: {
                name: "YouTube",
                url: "https://www.youtube.com/results?search_query=",
                icon: "youtube"
            },
            w: {
                name: "Wikipedia",
                url: "https://en.wikipedia.org/w/index.php?search=",
                icon: "wikipedia"
            },
            aur: {
                name: "AUR",
                url: "https://aur.archlinux.org/packages?K=",
                icon: "distributor-logo-archlinux"
            },
            aw: {
                name: "ArchWiki",
                url: "https://wiki.archlinux.org/index.php?search=",
                icon: "distributor-logo-archlinux"
            },
            gh: {
                name: "GitHub",
                url: "https://github.com/search?q=",
                icon: "github"
            },
            pdb: {
                name: "ProtonDB",
                url: "https://www.protondb.com/search?q=",
                icon: "steam"
            }
        })

    // The power menu's actions (kit/qs/power.js), in its words and order; Lock only with a locker.
    PowerActions {
        id: power
    }
    readonly property var systemActions: power.actions.map(a => ({
                id: a.id,
                title: a.name,
                words: P.names(a),
                icon: a.themeIcon,
                action: a
            }))

    // File hits outside these folders (game exports, engine sources, ...) are noise.
    readonly property string home: Paths.home
    // The folders are the user's own (Dokumente, Bilder, ...): ~/.config/user-dirs.dirs.
    property string userDirsText: ""
    readonly property var fileRoots: Files.roots(userDirsText, home)

    FileView {
        path: Paths.configHome + "/user-dirs.dirs"
        printErrors: false
        onLoaded: search.userDirsText = text()
    }

    // Drift's settings pages (parts/<id>/part.json: `drift settings <store>`).
    readonly property var settingsIndex: Parts.list.filter(p => p.store).map(p => ({
                label: p.name,
                description: "Drift settings · " + p.what,
                keywords: [p.id.toLowerCase(), "drift"],
                page: p.store,
                drift: true
            }))
    // Reading DesktopEntries here makes Quickshell scan the .desktop files at startup; otherwise the
    // scan happened on the first keystroke and the first 2-3 letters lagged.
    readonly property int appCount: DesktopEntries.applications.values.length
    property var fileHits: []

    // Recent use counts more than old use: every launch from here halves its weight every
    // 14 days; the seed counts (imported, no per-launch times) fade by their last use, halving every 30 days.
    readonly property var favorites: {
        if (Config.conf.favoritesStyle === "off")
            return [];
        // A .desktop rescan (games install/remove entries all the time) deletes the old entry
        // objects; without this dependency the row kept them and Qt 6.12 segfaulted building
        // the Repeater from a dead QObject on the next open.
        DesktopEntries.applications.values;
        const day = 86400000;
        const score = {};
        for (const id in l.store.seedUsage) {
            const u = l.store.seedUsage[id];
            score[id] = Math.log2(1 + (u.usageCount ?? 0)) * Math.pow(0.5, (l.openedAt - (u.lastUsed ?? 0)) / (30 * day));
        }
        for (const id in l.store.launches)
            for (const t of l.store.launches[id])
                score[id] = (score[id] ?? 0) + 2 * Math.pow(0.5, (l.openedAt - t) / (14 * day));
        const max = Config.conf.favoritesStyle === "inside" ? Math.min(5, Config.conf.favoriteCount) : Config.conf.favoriteCount;
        const out = [];
        for (const id of Object.keys(score).sort((a, b) => score[b] - score[a])) {
            const e = DesktopEntries.byId(id);
            if (!e || e.noDisplay || out.includes(e))
                continue;
            out.push(e);
            if (out.length >= max)
                break;
        }
        return out;
    }
    readonly property bool favShown: favorites.length > 0 && ql === "" && !(l.browsing && Config.conf.favoritesStyle === "below")

    function nameScore(name, q) {
        const n = (name ?? "").toLowerCase();
        if (n === q)
            return 1000;
        if (n.startsWith(q))
            return 800;
        if (n.split(/[\s\-_.]+/).some(w => w.startsWith(q)))
            return 650;
        return 0;
    }

    function match(e, q) {
        const s = nameScore(e.name, q);
        if (s)
            return s;
        const kw = (e.keywords ?? []).map(k => k.toLowerCase());
        if (kw.includes(q))
            return 700;
        if (q.length >= 3 && kw.some(k => k.startsWith(q)))
            return 400;
        return 0;
    }

    readonly property var bang: {
        const m = q.match(/^(\S+)\s+(.+)$/);
        if (!m)
            return null;
        const e = engines[m[1].toLowerCase()];
        return e ? {
            engine: e,
            term: m[2]
        } : null;
    }

    readonly property var apps: {
        if (bang || ql === "")
            return [];
        const out = [];
        for (const e of DesktopEntries.applications.values) {
            if (e.noDisplay)
                continue;
            let s = match(e, ql);
            if (s <= 0)
                continue;
            s += Math.min(150, 25 * Math.log2(1 + l.store.usageOf(e.id)));
            out.push({
                entry: e,
                score: s
            });
        }
        out.sort((a, b) => b.score - a.score || a.entry.name.localeCompare(b.entry.name));
        return out.slice(0, Config.appResults).map(x => x.entry);
    }

    // An app's own actions whose name the query starts a word of ("private" finds "New Private
    // Window"), from 3 letters on.
    readonly property var actionHits: {
        if (bang || ql.length < 3)
            return [];
        const out = [];
        for (const e of DesktopEntries.applications.values) {
            if (e.noDisplay)
                continue;
            for (const a of e.actions ?? []) {
                const s = nameScore(a.name, ql);
                if (s > 0)
                    out.push({
                        e: e,
                        a: a,
                        score: s + Math.min(150, 25 * Math.log2(1 + l.store.usageOf(e.id)))
                    });
            }
        }
        out.sort((x, y) => y.score - x.score || x.a.name.localeCompare(y.a.name));
        return out.slice(0, 3);
    }

    // Open windows, so "ghostty" offers the running one as well as a new instance.
    readonly property var windowHits: {
        if (bang || ql === "" || Config.windowResults <= 0)
            return [];
        DesktopEntries.applications.values.length;
        const out = [];
        for (const t of Hyprland.toplevels.values) {
            if (!Hypr.isRealWindow(t.lastIpcObject ?? {}))
                continue;
            const appId = t.wayland?.appId || t.lastIpcObject?.class || "";
            const e = AppLookup.resolveEntry(appId, t.title, t.lastIpcObject?.pid);
            const s = Math.max(e ? match(e, ql) : nameScore(appId, ql), nameScore(t.title, ql));
            if (s <= 0)
                continue;
            out.push({
                t: t,
                e: e,
                appId: appId,
                score: s,
                recent: t.lastIpcObject?.focusHistoryID ?? 999
            });
        }
        out.sort((a, b) => b.score - a.score || a.recent - b.recent);
        return out.slice(0, Config.windowResults);
    }

    function settingScore(it) {
        const s = nameScore(it.label, ql);
        if (s)
            return s;
        if (ql.length < 3)
            return 0;
        if ((it.keywords ?? []).includes(ql))
            return 500;
        return 0;
    }

    // The settings app's own search (parts/settings: search.js, SearchIndex.qml): its pages and the rows on
    // them, the same index and words as its side list. Read the first time a query could find a row.
    readonly property var settingsEntries: Parts.list.filter(p => p.page).map(p => SettingsSearch.pageEntry(p))
    SearchIndex {
        id: rowIndex
        entries: search.settingsEntries
        active: false
    }
    // What the settings search finds beyond page names: a page by its keywords ({ label, page }) or a
    // row on it ({ label, sub, page, words }: `drift settings <page> <words>` opens it there).
    readonly property var settingsRows: {
        if (bang || ql.length < 3 || Config.settingsResults <= 0 || !rowIndex.active)
            return [];
        return SettingsSearch.search(settingsEntries, rowIndex.texts, ql).map(r => r.hit === "" ? {
                label: r.name,
                description: "Drift settings · " + (settingsEntries.find(e => e.id === r.id)?.what ?? ""),
                page: r.id,
                drift: true
            } : {
                label: r.name,
                sub: r.hit,
                page: r.id,
                words: r.hit,
                drift: true
            });
    }

    readonly property var settingsHits: {
        if (bang || ql.length < 2 || Config.settingsResults <= 0)
            return [];
        const out = [];
        const seen = {};
        for (const it of settingsIndex) {
            if (!it.page)
                continue;
            const s = settingScore(it);
            if (s <= 0)
                continue;
            const key = it.page + "|" + it.label;
            if (seen[key])
                continue;
            seen[key] = true;
            out.push({
                it: it,
                s: s
            });
        }
        out.sort((a, b) => b.s - a.s || a.it.label.localeCompare(b.it.label));
        // Then what the settings app's search finds, in its order: pages by their keywords, rows.
        for (const it of settingsRows) {
            const key = it.page + "|" + it.label + "|" + (it.words ?? "");
            if (seen[key] || (!it.words && seen[it.page + "|" + it.label]))
                continue;
            seen[key] = true;
            out.push({
                it: it,
                s: 0
            });
        }
        return out.slice(0, Config.settingsResults).map(x => x.it);
    }

    readonly property var systemHits: {
        if (bang || ql.length < 3)
            return [];
        return systemActions.filter(a => a.title.toLowerCase().startsWith(ql) || a.words.some(w => w.startsWith(ql)));
    }

    // ":name" searches emoji and symbols instead of everything else.
    property var emojiList: []
    readonly property var characters: emojiList.concat(Emoji.parseSymbols(Symbols.text))
    readonly property var emojiHits: Config.conf.emojiSearch && q.startsWith(":") ? Emoji.search(characters, q.slice(1), 8) : []

    FileView {
        path: Config.conf.emojiSearch ? "/usr/share/unicode/emoji/emoji-test.txt" : ""
        printErrors: false
        onLoaded: search.emojiList = Emoji.parse(text())
    }

    // Plain arithmetic is known at once; the rest waits for qalc's answer to this very query.
    readonly property var calc: Config.conf.calculator ? Calc.detect(q) : null
    property bool hasQalc: false
    property var qalcAnswer: null
    readonly property string calcResult: !calc ? "" : calc.value || (qalcAnswer?.query === q ? qalcAnswer.text : "")

    Process {
        running: true
        command: ["sh", "-c", "command -v qalc"]
        onExited: code => search.hasQalc = code === 0
    }
    Timer {
        id: calcTimer
        interval: 80
        onTriggered: {
            calcProc.running = false;
            calcProc.query = search.q;
            calcProc.ask = search.calc.ask;
            calcProc.explicit = search.calc.explicit;
            calcProc.command = ["qalc", "-t", "-m", "1000", "-s", "upxrates 7", "--", calcProc.ask];
            calcProc.running = true;
        }
    }
    Process {
        id: calcProc
        property string query: ""
        property string ask: ""
        property bool explicit: false
        stdout: StdioCollector {
            onStreamFinished: search.qalcAnswer = {
                query: calcProc.query,
                text: Calc.fromQalc(text, calcProc.ask, calcProc.explicit)
            }
        }
    }
    onCalcChanged: {
        if (calc?.ask && hasQalc)
            calcTimer.restart();
        else
            calcTimer.stop();
    }

    function calcItem(result) {
        return {
            title: result,
            sub: calc.expr + "  ·  Enter copies",
            glyph: "=",
            run: () => Launch.app(Paste.textCommand(result, false, false), "clipboard")
        };
    }
    function emojiItem(e) {
        return {
            title: e.n.charAt(0).toUpperCase() + e.n.slice(1),
            sub: l.mode === "landing" ? "Enter copies" : "Enter pastes",
            glyph: e.c,
            run: () => l.pasteLater(e.c)
        };
    }

    function fileIcon(path) {
        const ext = (path.match(/\.([^./]+)$/)?.[1] ?? "").toLowerCase();
        if (ext === "pdf")
            return "application-pdf";
        if (["png", "jpg", "jpeg", "webp", "gif", "svg", "avif", "heic"].includes(ext))
            return "image-x-generic";
        if (["mp4", "mkv", "webm", "mov", "avi"].includes(ext))
            return "video-x-generic";
        if (["mp3", "flac", "ogg", "wav", "m4a", "opus"].includes(ext))
            return "audio-x-generic";
        if (ext === "")
            return "folder";
        return "text-x-generic";
    }

    // A history entry turned back into a row; null when it can't be run any more (app removed).
    function fromRec(r) {
        if (r.kind === "app") {
            const e = DesktopEntries.byId(r.id);
            return e ? appItem(e, false) : null;
        }
        if (r.kind === "action") {
            const e = DesktopEntries.byId(r.id);
            const a = (e?.actions ?? []).find(x => x.id === r.action);
            return a ? actionItem(e, a) : null;
        }
        if (r.kind === "system") {
            const a = systemActions.find(x => x.id === r.id);
            return a ? systemItem(a) : null;
        }
        // Older recents can name pages of the previous shell (drift: false); those can't open.
        if (r.kind === "setting")
            return r.drift ? settingItem(r) : null;
        if (r.kind === "file")
            return fileItem(r.path);
        if (r.kind === "web")
            return webItem(r.engine, r.term);
        return null;
    }

    function appItem(e, hasWindow) {
        return {
            title: e.name,
            sub: hasWindow ? "Open a new window" : (e.genericName || e.comment || ""),
            icon: e.icon,
            // Its own actions open with Right (the row shows a chevron).
            entry: e,
            more: (e.actions?.length ?? 0) > 0,
            rec: {
                kind: "app",
                id: e.id
            },
            run: toEmpty => l.launch(e, toEmpty)
        };
    }
    function actionItem(e, a) {
        return {
            title: a.name,
            sub: e.name,
            icon: a.icon || e.icon,
            rec: {
                kind: "action",
                id: e.id,
                action: a.id
            },
            run: toEmpty => l.launchAction(e, a, toEmpty)
        };
    }
    function systemItem(a) {
        return {
            title: a.title,
            sub: "",
            icon: a.icon,
            rec: {
                kind: "system",
                id: a.id
            },
            // Reboot, Power off and Log out open the power menu on it: the hold confirms there. Lock and
            // Suspend run at once; a refusal is a notification.
            run: () => P.launcherRoute(a.action) === "menu" ? l.openPowerMenu(a.action) : power.run(a.action)
        };
    }
    function settingItem(it) {
        const sub = it.sub ?? (it.description || (it.category !== it.label ? it.category : ""));
        return {
            title: it.label,
            sub: sub,
            icon: "preferences-system",
            rec: {
                kind: "setting",
                page: it.page,
                label: it.label,
                sub: sub,
                words: it.words ?? "",
                drift: !!it.drift
            },
            run: () => l.spawn([Paths.tool("drift"), "settings", it.page].concat(it.words ? [it.words] : []))
        };
    }
    function fileItem(p) {
        return {
            title: p.split("/").pop(),
            sub: p.replace(home, "~"),
            icon: fileIcon(p),
            rec: {
                kind: "file",
                path: p
            },
            run: () => l.spawn(["xdg-open", p])
        };
    }
    function webItem(key, term) {
        const e = engines[key] ?? defaultEngine;
        return {
            title: "Search " + e.name + " for “" + term + "”",
            sub: "",
            icon: e.icon,
            rec: {
                kind: "web",
                engine: key,
                term: term
            },
            run: () => l.spawn(["xdg-open", Web.searchUrl(e.url, term)])
        };
    }

    readonly property var items: {
        const out = [];
        const add = (section, item) => {
            item.header = out.length === 0 || out[out.length - 1].section !== section ? section : "";
            item.section = section;
            out.push(item);
        };
        // The second level: the app's own actions, under its name.
        if (l.sub) {
            for (const a of l.sub.actions ?? [])
                add(l.sub.name, actionItem(l.sub, a));
            return out;
        }
        if (ql === "") {
            DesktopEntries.applications.values;
            // Landing: at most 5, and no app the most-used row above already shows (they were
            // mostly the same apps twice).
            const max = l.mode === "landing" ? Math.min(5, Config.recentResults) : Config.recentResults;
            const favIds = l.mode === "landing" && favShown ? favorites.map(f => f.id) : [];
            if (l.browsing)
                for (const r of l.store.recent) {
                    if (out.length >= max)
                        break;
                    if (r.kind === "app" && favIds.includes(r.id))
                        continue;
                    const it = fromRec(r);
                    if (it)
                        add("Recent", it);
                }
            return out;
        }
        if (emojiHits.length > 0) {
            for (const e of emojiHits)
                add("Emoji and symbols", emojiItem(e));
            return out;
        }
        if (calcResult !== "")
            add("Calculator", calcItem(calcResult));
        // "=" asks for the calculator alone.
        if (calc?.explicit)
            return out;
        for (const w of windowHits)
            add("Windows", {
                title: w.t.title || w.e?.name || w.appId,
                sub: (w.e?.name ?? w.appId) + "  ·  workspace " + (w.t.lastIpcObject?.workspace?.name ?? "?") + (l.monitors[w.t.lastIpcObject?.monitor] ? "  ·  " + l.monitors[w.t.lastIpcObject.monitor].name : ""),
                icon: w.e?.icon ?? w.appId,
                run: () => l.focusLater(w.t)
            });
        const openIds = windowHits.map(w => w.e?.id);
        for (const e of apps)
            add("Apps", appItem(e, openIds.includes(e.id)));
        for (const h of actionHits)
            add("Apps", actionItem(h.e, h.a));
        for (const a of systemHits)
            add("System", systemItem(a));
        for (const it of settingsHits)
            add("Settings", settingItem(it));
        if (!bang && ql.length >= 3 && Config.fileResults > 0)
            for (const p of fileHits)
                add("Files", fileItem(p));
        if (bang)
            add("Web", webItem(q.split(/\s+/)[0].toLowerCase(), bang.term));
        else
            add("Web", webItem("", q));
        return out;
    }

    Timer {
        id: fileTimer
        interval: 120
        onTriggered: {
            // A search still running would make running=true a no-op and skip this query.
            fileProc.running = false;
            fileProc.forQuery = search.ql;
            fileProc.command = Files.command(search.q, search.fileRoots);
            fileProc.running = true;
        }
    }

    Process {
        id: fileProc
        property string forQuery: ""
        stdout: StdioCollector {
            onStreamFinished: {
                if (fileProc.forQuery !== search.ql)
                    return;
                search.fileHits = Files.parse(text, search.fileRoots, Config.fileResults, search.q);
            }
        }
    }

    onQlChanged: {
        // The settings rows' index is read once a query could find a row.
        if (!bang && ql.length >= 3 && Config.settingsResults > 0)
            rowIndex.active = true;
        if (ql.length >= 3 && !bang && Config.fileResults > 0 && !/^[:=]/.test(ql))
            fileTimer.restart();
        else
            fileHits = [];
    }
}
