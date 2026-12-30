import QtQuick
import Quickshell
import "kit/qs"

// App entries change while bindings look apps up (kit/qs/EntryLists): with the lists read from the
// entries themselves, Quickshell died within a few rescans (QTBUG-153365). The runner rewrites the
// .desktop files all the while.
ShellRoot {
    id: t
    property int scans: 0
    // What the launcher and the dock ask of every app, with enough new text for the engine to collect.
    readonly property var found: DesktopEntries.applications.values.map(e => {
        const words = [e.name, e.genericName, e.comment, EntryLists.keywords(e).join(" "), e.id].join(" ").toLowerCase();
        return {
            entry: e,
            words: words.split(/[\s\-_.]+/),
            program: AppLookup.programOf(e).split("/").pop(),
            options: AppLookup.optionsOf(e)
        };
    }).sort((a, b) => a.program.localeCompare(b.program))

    TestRun {
        id: run
    }
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            t.scans++;
        }
    }

    function now(n) {
        const own = t.found.find(f => f.entry.id === "zzapp" + n);
        return own?.program === "app" + n && own.options.length === 1 && EntryLists.keywords(own.entry).includes("k" + n);
    }

    Component.onCompleted: run.steps([
        [() => t.scans >= 15 && t.now(0) && t.now(149), () => {
            run.check("alive after 15 rescans", t.scans >= 15, t.scans);
            const hidden = DesktopEntries.byId("zzhidden");
            run.check("a hidden app's command too", AppLookup.programOf(hidden) === "hidden" && AppLookup.optionsOf(hidden).length === 1, EntryLists.command(hidden));
            run.check("an app's program, options and keywords are there", t.now(0) && t.now(149), t.found.length);
        }]
    ])
}
