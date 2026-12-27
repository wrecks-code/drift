import QtQuick
import Quickshell
import Quickshell.Io
import "kit"
import "kit/qs"

// The settings pages of the widgets of examples/widgets, copied into the home as a user's own: each
// loads with its defaults, and one row of each saves under its widget. Offscreen. DRIFT_SHOT=<folder>
// saves a picture of each page.
ShellRoot {
    FloatingWindow {
        id: win
        implicitWidth: 1100
        implicitHeight: 860
        color: Ui.surface

        Rectangle {
            id: stage
            anchors.fill: parent
            color: Ui.surface

            App {
                id: app
                anchors.fill: parent
            }
        }
    }

    TestRun {
        id: run
        patience: 15000
    }

    LiveFile {
        id: stored
        path: Paths.config + "/settings.json"
    }

    Item {
        id: t

        readonly property string shots: Quickshell.env("DRIFT_SHOT") ?? ""
        property bool saving: false

        function find(item, pred, out) {
            out = out ?? [];
            for (const c of item?.children ?? []) {
                if (pred(c))
                    out.push(c);
                find(c, pred, out);
            }
            return out;
        }
        function row(key) {
            return find(app.page, c => c.key === key)[0] ?? null;
        }
        function shows(id, key) {
            return () => !saving && app.page?.store === "widget:" + id && row(key) !== null && settled();
        }
        // The page before has left, this one is in.
        function settled() {
            return find(app, c => c.front !== undefined && c.leaveY !== undefined && c.visible).every(c => c.front && c.opacity === 1);
        }
        function kept(id) {
            return JSON.parse(stored.text || "{}")["widget:" + id] ?? {};
        }
        function shot(name) {
            if (shots === "")
                return;
            saving = true;
            stage.grabToImage(r => {
                r.saveToFile(shots + "/" + name + ".png");
                saving = false;
            }, Qt.size(stage.width * 2, stage.height * 2));
        }

        Component.onCompleted: run.steps([
            [() => ["commandOutput", "textFile", "quickLinks"].every(id => app.entries.some(e => e.dropIn === id)), () => app.open("widget:commandOutput")],
            [shows("commandOutput", "command"), () => {
                run.check("the command's page: its rows with their defaults", app.pageError === "" && row("command").value.startsWith("date ") && row("everyMinutes").value === 5, app.pageError);
                shot("command-settings");
            }],
            [() => !saving, () => {
                row("everyMinutes").edited(10);
                row("command").edited("uptime -p");
            }],
            [() => !saving && kept("commandOutput").command === "uptime -p", () => {
                run.check("both save", kept("commandOutput").command === "uptime -p" && kept("commandOutput").everyMinutes === 10, stored.text);
                app.open("widget:textFile");
            }],
            [shows("textFile", "path"), () => {
                run.check("the text file's page: its own note, nothing wrong", app.pageError === "" && row("path").value === "note.txt" && find(app.page, c => c.kind === "warning" && c.visible).length === 0, app.pageError);
                shot("text-file-settings");
            }],
            [() => !saving, () => row("path").edited("~/nothing-here.txt")],
            [() => kept("textFile").path === "~/nothing-here.txt" && find(app.page, c => c.kind === "warning" && c.visible).length > 0, () => {
                run.check("a file that is not there: the page says why the pill is gone", find(app.page, c => c.kind === "warning" && c.visible)[0]?.text === "There is no such file");
                shot("text-file-settings-gone");
            }],
            [() => !saving, () => app.open("widget:quickLinks")],
            [shows("quickLinks", "links"), () => {
                run.check("the links' page: the list with its defaults", app.pageError === "" && row("links").entries.length === 2, app.pageError);
                shot("links-settings");
            }],
            [() => !saving, () => {
                row("links").add("Drift https://example.org/drift");
            }],
            [() => !saving && (kept("quickLinks").links ?? []).length === 3, () => run.check("an entry added saves", kept("quickLinks").links?.[2] === "Drift https://example.org/drift", stored.text)]
        ])
    }
}
