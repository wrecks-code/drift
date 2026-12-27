import QtQuick
import QtTest
import Quickshell
import "kit"
import "kit/qs"

// The first login's page (surfaces/settings/Welcome.qml) with real key events, in a home without a
// settings.json: the keys as the stand-in hyprctl has them bound (the launcher on another key than
// Drift's, no key for the list of keys), no choice of a location made, every control by keyboard.
ShellRoot {
    FloatingWindow {
        id: win
        implicitWidth: 1100
        implicitHeight: 1100
        color: Ui.surface

        App {
            id: app
            property int closes: 0
            anchors.fill: parent
            onCloseRequested: closes++
        }
    }

    TestCase {
        id: input
        name: "welcome"
        when: false
    }

    TestRun {
        id: run
        patience: 15000
    }

    Item {
        id: t

        function find(item, pred, out) {
            out = out ?? [];
            for (const c of item?.children ?? []) {
                if (pred(c))
                    out.push(c);
                find(c, pred, out);
            }
            return out;
        }
        function named(name) {
            return find(app.page, c => c.objectName === name)[0] ?? null;
        }
        function keysOf(name) {
            return (named(name)?.combos ?? []).map(c => c.join("+")).join();
        }
        function tabTo(target) {
            for (let i = 0; i < 200 && app.Window.activeFocusItem !== target; i++)
                input.keyClick(Qt.Key_Tab);
            return app.Window.activeFocusItem === target;
        }

        Component.onCompleted: run.steps([[() => app.entries.length > 2, () => app.open("welcome")],
            [() => t.keysOf("welcomeLauncher") !== "", () => {
                run.check("the keys as they are bound", t.keysOf("welcomeLauncher") === "Super+Space" && t.keysOf("welcomeSettings") === "Super+,", t.keysOf("welcomeLauncher") + " " + t.keysOf("welcomeSettings"));
                run.check("a key that is gone says so", t.keysOf("welcomeKeys") === "" && t.find(t.named("welcomeKeys"), c => c.visible && c.text === "No key").length > 0);
                run.check("no location chosen: the lookup off, no place", t.named("welcomeAuto").checked === false && !t.named("place").visible && t.named("placeField").visible);
                run.check("no line in the side list, no search result", !app.sidebarEntries.some(e => e.id === "welcome") && app.entries.some(e => e.id === "welcome" && e.hidden));
                run.check("the wallpaper row can be reached", t.tabTo(t.named("welcomeWallpaper")));
                run.check("Tab reaches the list of keys", t.tabTo(t.named("welcomeKeys")));
                input.keyClick(Qt.Key_Return);
            }],
            [() => app.current === "driftKeys", () => {
                run.check("Enter opens it", app.current === "driftKeys", app.current);
                app.open("welcome");
            }],
            [() => !!t.named("welcomeAuto") && t.named("welcomeAuto").visible, () => {
                run.check("Tab reaches the lookup", t.tabTo(t.named("welcomeAuto")));
                input.keyClick(Qt.Key_Space);
            }],
            [() => DriftSettings.store("driftRegion").autoLocation === true, () => {
                run.check("Space switches it on", DriftSettings.store("driftRegion").autoLocation === true);
                run.check("Tab reaches Done", t.tabTo(t.named("welcomeDone")));
                input.keyClick(Qt.Key_Return);
                run.check("which closes the window", app.closes === 1, app.closes);
            }], () => run.done()])
    }
}
