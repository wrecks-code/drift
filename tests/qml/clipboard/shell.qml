import QtQuick
import Quickshell
import Quickshell.Io
import "common"
import "kit/qs"

// Headless test: the clipboard picker's state and panel without its windows, against a stand-in
// cliphist (it lists the same four entries whatever was deleted) and stand-ins for hyprctl,
// systemctl and systemd-run, so nothing is pasted anywhere.
// `drift test` links every file of surfaces/clipboard in next to this one.
ShellRoot {

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 8000
    }
    Item {
        id: t
        readonly property string home: Quickshell.env("HOME")
        property real normalHeight: 0
        property string pinned: ""
        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        // A step's optional third element: what the stand-ins must have logged first. Their
        // processes start detached; under load (seven test runs at once) one can take longer
        // than the step's pause, so wait for it, up to 5 s more, then check anyway.

        width: 780
        height: 620

        ClipboardState {
            id: picker
        }

        Shot {
            id: shot
        }

        Card {
            id: panel
            picker: picker
            width: Config.width
            height: naturalHeight
            focusOnShow: false
        }

        // Read fresh at every look, not watched: a watched FileView ignores a change that lands
        // while its own read is still running, so two stand-ins writing at once (the paste and
        // Launch's `systemd-run --version`, both started by the first Launch.app) could leave it
        // one line short for good.
        FileView {
            id: writer
            path: DriftSettings.driftPath
            atomicWrites: true
            blockWrites: true
            printErrors: false
        }

        FileView {
            id: log
            path: t.home + "/calls.log"
            blockAllReads: true
            printErrors: false
        }
        function calls() {
            log.reload();
            return log.text();
        }
        FileView {
            id: markFile
            blockAllReads: true
            printErrors: false
        }
        FileView {
            id: pinFile
            blockAllReads: true
            printErrors: false
        }
        // A pin's bytes, "" while it is not (yet) there.
        function pinBytes(path) {
            pinFile.path = path;
            pinFile.reload();
            return pinFile.loaded ? pinFile.text() : "";
        }
        // A file is there (the step after a detached touch or rm waits for it).
        function exists(path) {
            markFile.path = path;
            markFile.reload();
            return markFile.loaded;
        }

        Component.onCompleted: run.steps([() => {
                        picker.open("TEST-1");
                    }, [() => picker.mapped && picker.history.loaded && panel.list.count === 4, () => shot.take(panel, "clipboard")], [() => shot.idle(), () => {
                        // The window types exist only on a Wayland connection: drift test's own headless sway.
                        const win = Qt.createComponent("Clipboard.qml");
                        t.check("the surface with its window compiles", win.status === Component.Ready, win.errorString());
                        const h = picker.history;
                        t.check("history: every entry from cliphist list, newest first", h.loaded && h.entries.map(e => e.id).join() === "4,3,2,1", h.entries.map(e => e.id).join());
                        t.check("kinds: copied files, a picture, a link, text", h.entries.map(e => e.kind).join() === "file,image,link,text", h.entries.map(e => e.kind).join());
                        t.check("open: on the monitor asked for, the first entry selected", picker.mapped && picker.screenName === "TEST-1" && picker.selected === 0 && picker.current.id === "4");
                        t.check("the window it came from (terminals paste with Ctrl+Shift+V)", picker.fromClass === "com.mitchellh.ghostty", picker.fromClass);
                        t.check("panel: a row per entry", panel.list.count === 4, panel.list.count);
                        t.check("size Normal: smaller than the old 1000 x 620 box, the rows it needs and no more", Config.width < 1000 && panel.height < 620 && panel.listRows === 4 && panel.list.height >= 4 * 64, Config.width + " x " + panel.height + ", list " + panel.list.height);
                        t.check("recording: cliphist.service counts as running", h.recording);
                        t.normalHeight = panel.height;
                        writer.setText('{"$version":1,"driftClipboard":{"size":"small"}}');
                    }], [() => !panel.chipsShown && panel.height < t.normalHeight && panel.list.y === panel.listTop, () => {
                        t.check("Small: no chips row, the list right under the search, the panel shorter by it", !panel.chipsShown && panel.list.y === panel.listTop && panel.height < t.normalHeight, panel.list.y + " / " + panel.listTop + ", " + panel.height + " < " + t.normalHeight);
                        picker.kind = "image";
                        t.check("Small: the filter in use is named in the search field", panel.countText.startsWith("Images · "), panel.countText);
                        panel.showChipsAwhile();
                        t.check("Small: Tab shows the chips", panel.chipsShown);
                        writer.setText('{"$version":1}');
                    }], [() => !Config.chipsOnHover && panel.height === t.normalHeight && (picker.history.files["3"] ?? "").endsWith("/drift/clipboard/3.png"), () => {
                        t.check("Normal: the chips row always there", panel.chipsShown && panel.height === t.normalHeight, panel.height);
                        t.check("filter images: the picture and the copied picture file", picker.shownEntries.map(e => e.id).join() === "4,3", picker.shownEntries.map(e => e.id).join());
                        const f = picker.history.files["3"] ?? "";
                        t.check("a picture is decoded into the cache for its preview", f.endsWith("/drift/clipboard/3.png"), f);
                        picker.selected = 1;
                        t.check("a 1x1 picture: the preview card only as tall as it needs, not the list's height", picker.current.id === "3" && panel.preview.height < panel.list.height - 60, panel.preview.height + " of " + panel.list.height);
                        picker.selected = 0;
                        picker.cycleKind(1);
                        t.check("Tab: the next filter", picker.kind === "file");
                        picker.kind = "all";
                        picker.query = "LINE two";
                    }], [() => picker.shownEntries.length === 1 && picker.history.fullText === "line one\nline two\n", () => {
                        t.check("search: every word, any case", picker.shownEntries.length === 1 && picker.current.id === "1");
                        t.check("the selected text in full, not cliphist's folded preview", picker.history.fullText === "line one\nline two\n", JSON.stringify(picker.history.fullText));
                        picker.pick(picker.current, false);
                        t.check("Enter: the picker leaves first", !picker.shown && typeof picker.deferred === "function");
                        picker.finish();
                    }], [() => / sh 1  1 1\n/.test(t.calls()), () => {
                        const c = t.calls();
                        t.check("paste: copied in its own scope, then Ctrl+Shift+V for the terminal", /systemd-run .*--scope.* sh -c .*wl-copy.*wtype.* sh 1  1 1/.test(c.replace(/\n/g, " ")), c);
                        t.check("left: unmapped", !picker.mapped);
                        picker.open("TEST-1");
                    }], [() => picker.shown && picker.history.loaded && picker.history.entries.length === 4, () => {
                        picker.selected = 2;
                        picker.removeCurrent();
                        t.check("Delete: gone from the list at once, the selection stays in place", picker.history.entries.every(e => e.id !== "2") && picker.selected === 2 && picker.current.id === "1");
                        const out = panel.list.contentItem.children.find(r => r.key === "2");
                        t.check("Delete: its row plays out instead of vanishing", !!out && out.leaving && out.height > 0, out ? out.leaving + " " + out.height : "no row");
                    }], [() => !panel.list.contentItem.children.some(r => r.key === "2" && r.height > 0), () => {
                        const keys = panel.list.contentItem.children.filter(r => r.key !== undefined && r.height > 0).sort((a, b) => a.y - b.y).map(r => r.key).join();
                        t.check("Delete: the rest close the gap, in order", keys === picker.shownEntries.map(e => e.id).join(), keys);
                    }], [() => /delete 2\t/.test(t.calls()), () => {
                        t.check("Delete: cliphist deletes that id", /delete 2\t/.test(t.calls()), t.calls());
                        picker.pick(picker.current, true);
                        picker.finish();
                        Quickshell.execDetached(["rm", t.home + "/gone"]);
                    }], [() => / sh \d  0 1\n$/.test(t.calls()) && !t.exists(t.home + "/gone"), () => {
                        const last = t.calls().trim().split("\n").pop();
                        t.check("Shift+Enter: copies only", / sh \d  0 1$/.test(last), last);
                        picker.open("TEST-1");
                    }], [() => picker.shown && picker.history.state.ready && picker.history.loaded && picker.history.entries.length === 4, () => {
                        // A pin is a copy of its own, first in the list.
                        picker.selected = picker.shownEntries.findIndex(e => e.id === "1");
                        picker.togglePin(picker.current);
                        const h = picker.history;
                        t.check("pin: the entry moves to the top, picked, and is not listed twice", h.entries[0].pinned && h.entries[0].preview === "line one line two" && h.entries.filter(e => e.preview === "line one line two").length === 1 && picker.selected === 0, h.entries.map(e => e.id).join());
                    }], [() => t.pinBytes(picker.history.pinned[0]?.file ?? "") !== "", () => {
                        t.check("pin: its bytes kept under the state folder", t.pinBytes(picker.history.pinned[0].file) === "line one\nline two\n" && picker.history.pinned[0].file.indexOf("/drift/clipboard/pins/") > 0, picker.history.pinned[0].file);
                        picker.history.wipe();
                        t.check("Clear history: the list empties at once, the pinned entry stays", picker.history.entries.length === 1 && picker.history.entries[0].pinned, picker.history.entries.map(e => e.id).join());
                    }], [() => /wipe/.test(t.calls()) && picker.history.loaded, () => {
                        t.check("Clear history: cliphist wipe", /wipe/.test(t.calls()), t.calls());
                        t.check("the pinned entry is still first after the history is read again", picker.history.entries[0].pinned && picker.history.entries.length === 4, picker.history.entries.map(e => e.id).join());
                        picker.selected = 0;
                        picker.history.wantText(picker.current);
                    }], [() => picker.history.fullText === "line one\nline two\n", () => {
                        t.check("its full text from its own file", picker.history.fullText === "line one\nline two\n", JSON.stringify(picker.history.fullText));
                        picker.pick(picker.current, true);
                        picker.finish();
                    }], [() => /pins\/\d+  0 1\n$/.test(t.calls()), () => {
                        const last = t.calls().trim().split("\n").pop();
                        t.check("a pinned entry is copied from its own file", /cat .*pins\/\d+  0 1$/.test(last.replace(/\n/g, " ")) || /pins\/\d+  0 1$/.test(last), last);
                        picker.open("TEST-1");
                    }], [() => picker.shown && picker.history.loaded, () => {
                        const file = picker.history.pinned[0].file;
                        t.pinned = file;
                        picker.selected = 0;
                        picker.removeCurrent();
                        t.check("Delete on a pinned entry unpins it", picker.history.pinned.length === 0 && !picker.history.entries.some(e => e.pinned));
                    }], [() => t.pinBytes(t.pinned) === "", () => {
                        t.check("unpinned: its file goes", t.pinBytes(t.pinned) === "");
                        picker.close("test");
                        picker.finish();
                        Quickshell.execDetached(["touch", t.home + "/slow"]);
                    }],
                    // Once `slow` is there, cliphist answers late; what follows checks that nothing happened yet.
                    [() => t.exists(t.home + "/slow"), () => {
                        // Super+V, then Enter before the slow `cliphist list` has answered.
                        picker.open("TEST-1");
                        picker.pick(picker.current, false);
                        t.check("Enter before the list loaded: waits, nothing pasted yet", picker.wanted && !picker.history.loaded && picker.deferred === null && !/ sh 5 /.test(t.calls()), t.calls());
                    }], [() => !picker.shown && typeof picker.deferred === "function", () => {
                        t.check("Enter before the list loaded: the picker leaves after the answer", !picker.shown && typeof picker.deferred === "function");
                        picker.finish();
                    }], [() => / sh 5  1 1\n$/.test(t.calls()), () => {
                        const last = t.calls().trim().split("\n").pop();
                        t.check("Enter before the list loaded: pastes the newest entry", / sh 5  1 1$/.test(last), last);
                    }]])
    }
}
