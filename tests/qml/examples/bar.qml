import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import qs
import qs.bar
import "kit/qs"

// The widgets of examples/widgets as a user's own, copied into the home by `drift new drop-in …
// --from`: each on the bar with its defaults, its popout opened by a left click, and one thing it
// does: the command's failure, the file's change, the links' rows and button. Offscreen.
// DRIFT_SHOT=<folder> saves a picture of the bar and the popout at each stop.
ShellRoot {
    FloatingWindow {
        id: win
        implicitWidth: 1400
        implicitHeight: 420
        color: "black"

        Rectangle {
            id: stage
            anchors.fill: parent
            color: "#3a4250"

            BarStrip {
                id: strip
                width: parent.width
                height: 56
                start: (cmd, name) => t.started.push(cmd)
            }
            PopoutCard {
                id: card
                spec: strip.popout
                visible: spec !== null
                x: spec ? Math.min(stage.width - width - 8, spec.anchor.mapToItem(stage, spec.anchor.width / 2, 0).x - width / 2) : 0
                y: 64
                height: implicitHeight
                maxHeight: 340
            }
        }
    }

    TestCase {
        id: input
        name: "examples"
        when: false
    }

    TestRun {
        id: run
        patience: 15000
    }

    Process {
        id: shell
    }

    Item {
        id: t

        readonly property string folder: Paths.config + "/widgets/"
        readonly property string shots: Quickshell.env("DRIFT_SHOT") ?? ""
        property var started: []
        property bool saving: false

        function slot(id) {
            return Array.from(strip.sections[2].children).find(c => c.slotId === id) ?? null;
        }
        function find(item, pred, out) {
            out = out ?? [];
            for (const c of item?.children ?? []) {
                if (pred(c))
                    out.push(c);
                find(c, pred, out);
            }
            return out;
        }
        // The texts drawn in an item, icons left out.
        function texts(item) {
            return find(item, c => c.visible && c.width > 0 && typeof c.text === "string" && c.text !== "" && c.font !== undefined && c.font.family !== "Material Symbols Rounded").map(c => c.text);
        }
        function reads(id, text) {
            return () => !!slot(id)?.visible && !strip.moving && texts(slot(id)).includes(text);
        }
        function sh(script) {
            shell.exec(["sh", "-c", script, "sh", folder + "textFile/note.txt"]);
        }
        function set(id, key, value) {
            DriftSettings.set("widget:" + id, key, value);
        }
        function click(id) {
            const s = slot(id);
            input.mouseClick(s.body, s.body.width / 2, s.body.height / 2, Qt.LeftButton);
        }
        function press(text) {
            const c = find(card, c => c.visible && c.text === text && typeof c.clicked === "function")[0];
            run.check("the popout has \"" + text + "\" to press", !!c);
            if (c)
                input.mouseClick(c, c.width / 2, c.height / 2, Qt.LeftButton);
        }
        function open(id) {
            return () => strip.popout?.key === id && !!card.content.item && Math.abs(card.height - card.implicitHeight) < 1;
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
        function saved() {
            return !saving && !strip.moving;
        }

        Component.onCompleted: run.steps([
            [() => ["commandOutput", "textFile", "quickLinks"].every(id => slot(id)?.visible) && !strip.moving, () => {
                for (const id of ["commandOutput", "textFile", "quickLinks"])
                    run.check(id + " is on the bar with its defaults", slot(id).visible && slot(id).width > 16 && slot(id).popout !== null, slot(id).width);
                run.check("the text file: its first line in the pill", texts(slot("textFile")).join() === "Water the plants", texts(slot("textFile")));
                run.check("the command: the first line it printed in the pill", /^Week \d+$/.test(texts(slot("commandOutput")).join()), texts(slot("commandOutput")));
                click("commandOutput");
            }],
            [open("commandOutput"), () => {
                run.check("the command: all it printed in the popout, under its name", texts(card)[0] === "Command" && /Week \d+\nDay \d+/.test(texts(card).join("|")), texts(card));
                shot("command");
            }],
            [saved, () => set("commandOutput", "command", "echo 'no such printer' >&2; exit 3")],
            [reads("commandOutput", "Failed"), () => {
                run.check("a command that fails says so in the pill", texts(slot("commandOutput")).join() === "Failed", texts(slot("commandOutput")));
                run.check("and what it said in the popout", texts(card).includes("no such printer"), texts(card));
                shot("command-failed");
            }],
            [saved, () => set("commandOutput", "command", "printf '%s\\n' 'a b' | tr a-z A-Z")],
            [reads("commandOutput", "A B"), () => {
                run.check("quotes and a pipe work as in a terminal", texts(slot("commandOutput")).join() === "A B", texts(slot("commandOutput")));
                strip.closePopout();
                set("commandOutput", "command", "true");
            }],
            [() => !slot("commandOutput").visible, () => {
                run.check("a command that prints nothing takes the pill off", !slot("commandOutput").visible);
                click("textFile");
            }],
            [open("textFile"), () => {
                run.check("the text file: the whole text in the popout", texts(card).includes("Water the plants\nBuy stamps\nReturn the library books"), texts(card));
                shot("text-file");
            }],
            [saved, () => sh("echo 'Call the dentist' >\"$1\"")],
            [reads("textFile", "Call the dentist"), () => {
                run.check("a change of the file is in the pill", texts(slot("textFile")).join() === "Call the dentist", texts(slot("textFile")));
                sh("echo 'Saved by an editor' >\"$1.new\"; mv \"$1.new\" \"$1\"");
            }],
            [reads("textFile", "Saved by an editor"), () => {
                run.check("also one that replaces the file", texts(slot("textFile")).join() === "Saved by an editor", texts(slot("textFile")));
                press("Open file");
                run.check("the button opens the file and closes the popout", JSON.stringify(started) === JSON.stringify([["xdg-open", folder + "textFile/note.txt"]]) && strip.popout === null, started);
                started = [];
                click("textFile");
            }],
            [open("textFile"), () => sh("rm \"$1\"")],
            [() => texts(card).includes("No such file"), () => {
                run.check("a file that is gone: the open popout says so, the pill keeps its text", texts(card).includes("No such file") && texts(slot("textFile")).join() === "Saved by an editor", texts(card));
                shot("text-file-gone");
            }],
            [saved, () => strip.closePopout()],
            [() => !slot("textFile").visible, () => {
                run.check("and the pill leaves with it", !slot("textFile").visible);
                click("quickLinks");
            }],
            [open("quickLinks"), () => {
                run.check("the links: a row each, the address under the name", texts(card).join("|") === "Links|Arch Wiki|wiki.archlinux.org|Hyprland Wiki|wiki.hypr.land|Open all", texts(card));
                shot("links");
            }],
            [saved, () => {
                press("Hyprland Wiki");
                run.check("a row opens its page", JSON.stringify(started) === '[["xdg-open","https://wiki.hypr.land"]]', started);
                started = [];
                set("quickLinks", "links", ["example.org", "Notes file:///srv/notes.html"]);
                click("quickLinks");
            }],
            [() => texts(card).includes("Notes"), () => {
                press("Open all");
                run.check("the button opens all, an address without https:// too", JSON.stringify(started) === '[["xdg-open","https://example.org"],["xdg-open","file:///srv/notes.html"]]', started);
                click("quickLinks");
            }],
            [open("quickLinks"), () => set("quickLinks", "links", [])],
            [() => texts(card).includes("No links"), () => {
                run.check("no link left: the open popout says so, without a button", texts(card).join("|") === "Links|No links", texts(card));
                shot("links-empty");
            }],
            [saved, () => strip.closePopout()],
            [() => !slot("quickLinks").visible, () => run.check("and the pill leaves with it", !slot("quickLinks").visible)]
        ])
    }
}
