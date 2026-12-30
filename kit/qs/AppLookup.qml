pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Hyprland

// Which desktop entry a window belongs to, shared by dock and launcher. Order: app id / class
// (heuristicLookup, then StartupWMClass), window title (exact name or "Name - …", for Wine games
// sharing one class), and last the program the window's process runs (ProcPaths, for wrong
// StartupWMClass and AppImages). Two entries that start one program, each with its own options (a
// second profile, `--user-data-dir=…`), are two apps: the command line says which (profileOf). Reads DesktopEntries.applications.values, so a binding that
// calls this re-evaluates once the entries load (else an icon created at startup stays generic).
Singleton {
    // Hyprland addresses come with and without "0x" depending on the source.
    function bare(addr) {
        const a = String(addr ?? "");
        return a.startsWith("0x") ? a.slice(2) : a;
    }

    // The desktop entry of a pinned or saved key (a desktop id, or an app id that names one); null
    // for none. Reads the entry list, so a binding that calls it re-evaluates once it loads.
    function entry(key) {
        DesktopEntries.applications.values.length;
        return key ? (DesktopEntries.byId(key) ?? DesktopEntries.heuristicLookup(key)) : null;
    }

    // The name to show for an app that says who it is (a notification's app): one that only gives its
    // desktop id ("io.github.someone.app", "legcord") by its entry's name, any other as it says.
    function shownName(said) {
        DesktopEntries.applications.values.length;
        return (said ? DesktopEntries.byId(said)?.name : "") || (said ?? "");
    }

    function toplevelFor(addr) {
        const want = bare(addr);
        return Hyprland.toplevels.values.find(t => bare(t.address) === want) ?? null;
    }

    function resolveEntry(appId, title, pid) {
        const apps = DesktopEntries.applications.values;
        const lid = (appId ?? "").toLowerCase();
        const e = (lid ? DesktopEntries.heuristicLookup(appId) : null) ?? apps.find(a => lid && (a.startupClass ?? "").toLowerCase() === lid);
        if (e)
            return profileOf(e, pid);
        const lt = (title ?? "").trim().toLowerCase();
        const named = apps.filter(a => !a.noDisplay && a.name);
        const t = lt ? named.find(a => a.name.toLowerCase() === lt) ?? named.find(a => lt.startsWith(a.name.toLowerCase() + " - ")) : null;
        return t ?? entryByProgram(pid);
    }

    // The long options with a value in Exec= (`--user-data-dir=/x`).
    function optionsOf(a) {
        return EntryLists.command(a).filter(o => /^--[\w-]+=./.test(o));
    }

    // `found` is the entry of the window's class. Another entry with the same program and options
    // of its own that the window's process was started with is the better one: a second profile has
    // the first one's class. Until the command line is read, and without such an entry: `found`.
    function profileOf(found, pid) {
        const program = programOf(found).split("/").pop();
        if (!(pid > 0) || !program)
            return found;
        const known = optionsOf(found);
        const others = DesktopEntries.applications.values.filter(a => a.id !== found.id && !a.noDisplay && programOf(a).split("/").pop() === program && optionsOf(a).some(o => !known.includes(o)));
        if (others.length === 0)
            return found;
        if (ProcPaths.paths[pid] === undefined) {
            ProcPaths.request(pid);
            return found;
        }
        return profileIn(others, known, ProcPaths.commands[pid]) ?? found;
    }

    // The entry among `others` whose own options (not in `known`) all stand in `line`; the one with
    // the most of them.
    function profileIn(others, known, line) {
        const said = " " + (line ?? "") + " ";
        const own = a => optionsOf(a).filter(o => !known.includes(o));
        const hits = others.filter(a => own(a).every(o => said.includes(" " + o + " ")));
        return hits.sort((a, b) => own(b).length - own(a).length)[0] ?? null;
    }

    // First token of Exec=, skipping `env VAR=…`.
    function programOf(a) {
        const c = EntryLists.command(a);
        let i = 0;
        if (c[0] === "env")
            for (i = 1; i < c.length && /^[A-Za-z_][A-Za-z0-9_]*=/.test(c[i]); i++);
        return c[i] ?? "";
    }

    // The single entry whose absolute Exec path is what the pid runs; never a bare `wine`.
    function entryByProgram(pid) {
        if (!(pid > 0))
            return null;
        const got = ProcPaths.paths[pid];
        if (got === undefined) {
            ProcPaths.request(pid);
            return null;
        }
        const hits = DesktopEntries.applications.values.filter(a => {
            const p = programOf(a);
            return p.startsWith("/") && got.includes(p);
        });
        return hits.length === 1 ? hits[0] : null;
    }
}
