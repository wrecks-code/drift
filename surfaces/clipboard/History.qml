import QtQuick
import Quickshell
import Quickshell.Io
import "kit/launch"
import "clip.js" as C
import "kit/launch/paste.js" as Paste
import "kit/qs"

// cliphist's history (the cliphist.service recording it runs on its own): the entries, pictures
// decoded into ~/.cache/drift/clipboard for their previews (one at a time, the ones on screen
// first), the full text of the selected entry, removing, clearing, and copying or pasting one.
// Pinned entries are copies of their own under ~/.local/state/drift/clipboard/pins, listed
// first: "Clear all" and the history's size leave them, Delete on one unpins it.
Item {
    id: h

    // Pinned first, then cliphist's list without what is pinned.
    readonly property var entries: pinned.concat(recent.filter(e => !pinList.some(p => p.line === e.preview)))
    property var recent: []
    property var pinned: []
    property bool loaded: false
    // cliphist.service records the history; without it the list stops growing.
    property bool recording: true

    readonly property string cacheDir: Paths.cache + "/clipboard"
    // id -> decoded picture file, path -> video thumbnail; replaced (not mutated) so bindings see it.
    property var files: ({})
    property var thumbs: ({})
    property var queue: []

    // The answer of `cliphist list` is in (loaded went true again).
    signal listed

    // The entries stay until the new answer is in, but `loaded` says they may be stale.
    function refresh() {
        loaded = false;
        list.running = false;
        list.running = true;
        recordingCheck.running = true;
    }

    // The picture behind an image entry: its file once decoded, "" until then (and queued).
    function want(e) {
        if (!e || e.kind !== "image" || files[e.id] || queue.some(q => q.key === e.id))
            return;
        if (e.pinned) {
            const add = {};
            add[e.id] = e.file;
            files = Object.assign({}, files, add);
            return;
        }
        enqueue({
            key: e.id,
            out: cacheDir + "/" + e.id + "." + e.ext,
            cmd: "cliphist decode \"$1\" > \"$2.part\" && mv \"$2.part\" \"$2\"",
            arg: e.id,
            into: "files"
        });
    }
    // A still from a video file, for files the file manager has no thumbnail of.
    function wantVideo(path) {
        if (thumbs[path] !== undefined || queue.some(q => q.key === path))
            return;
        enqueue({
            key: path,
            out: cacheDir + "/v-" + Qt.md5(path) + ".png",
            cmd: "[ -s \"$2\" ] || ffmpegthumbnailer -i \"$1\" -o \"$2\" -s 512 -q 6",
            arg: path,
            into: "thumbs"
        });
    }
    function enqueue(job) {
        queue = queue.concat([job]);
        if (!worker.running)
            next();
    }
    function next() {
        if (queue.length === 0)
            return;
        const job = queue[0];
        worker.job = job;
        worker.command = ["sh", "-c", "mkdir -p \"${2%/*}\" && " + job.cmd, "sh", job.arg, job.out];
        worker.running = true;
    }

    Process {
        id: worker
        property var job: null
        onExited: code => {
            const j = job;
            if (h.queue.length === 0)
                return;
            const add = {};
            add[j.key] = code === 0 ? j.out : "";
            if (j.into === "files")
                h.files = Object.assign({}, h.files, add);
            else
                h.thumbs = Object.assign({}, h.thumbs, add);
            h.queue = h.queue.slice(1);
            h.next();
        }
    }

    // The whole text of one entry (the list's preview is cut to 100 characters).
    property string textId: ""
    property string fullText: ""
    function wantText(e) {
        if (!e || e.kind === "image" || e.kind === "binary" || e.id === textId)
            return;
        textId = e.id;
        fullText = e.preview;
        // One process per read: a Process stopped and started again at once took the stopped
        // read's end of stream as the new one's, an empty text (a slow cliphist, the full test run).
        textRead?.stop();
        textRead = textReader.createObject(h, { forId: e.id, command: ["sh", "-c", h.source(e) + " | head -c 60000", "sh", e.pinned ? e.file : e.id] });
    }
    property QtObject textRead: null
    Component {
        id: textReader
        Process {
            id: read
            property string forId
            running: true
            function stop() {
                forId = "";
                running = false;
            }
            onRunningChanged: if (!running)
                Qt.callLater(read.destroy)
            stdout: StdioCollector {
                onStreamFinished: if (read.forId !== "" && read.forId === h.textId)
                    h.fullText = text
            }
        }
    }

    function remove(e) {
        if (!e)
            return;
        if (e.pinned) {
            unpin(e);
            return;
        }
        const f = h.files[e.id];
        edit.exec(["sh", "-c", "printf '%s\\t\\n' \"$1\" | cliphist delete; [ -z \"$2\" ] || rm -f \"$2\"", "sh", e.id, f || ""]);
        h.recent = h.recent.filter(x => x.id !== e.id);
    }
    // Clears cliphist's history; the pinned entries stay.
    function wipe() {
        edit.exec(["sh", "-c", "cliphist wipe; rm -rf \"$1\"", "sh", cacheDir]);
        h.recent = [];
        h.files = {};
        h.thumbs = {};
    }

    // ---- pins ----

    // The command that writes an entry's bytes to stdout, its argument as $1: the pin's file or the id.
    function source(e) {
        return e.pinned ? "cat \"$1\"" : "cliphist decode \"$1\"";
    }
    // pins.json: [{ n, line }], `line` cliphist's preview of the entry when it was pinned; the bytes
    // are pins/<n>.
    readonly property StateDir state: StateDir {
        part: "clipboard"
    }
    property var pinList: []
    FileView {
        id: pinsFile
        path: h.state.file("pins.json")
        blockLoading: true
        printErrors: false
        onLoaded: h.readPins(text())
        onLoadFailed: h.readPins("[]")
    }
    function readPins(text) {
        let list = [];
        try {
            list = JSON.parse(text || "[]");
        } catch (err) {
            list = [];
        }
        pinList = Array.isArray(list) ? list : [];
        pinned = pinList.map(p => {
            const e = C.parseLine("0\t" + p.line);
            if (!e)
                return null;
            e.id = "p" + p.n;
            e.pinned = true;
            e.file = h.state.dir + "/pins/" + p.n;
            return e;
        }).filter(e => e);
    }
    function savePins(list) {
        pinsFile.setText(JSON.stringify(list));
        readPins(JSON.stringify(list));
    }
    // Ctrl+P and the row's pin button: pins the entry, or unpins a pinned one.
    function togglePin(e) {
        if (!e || !h.state.ready)
            return;
        if (e.pinned) {
            unpin(e);
            return;
        }
        const same = pinList.find(p => p.line === e.preview);
        if (same) {
            unpin({ id: "p" + same.n, pinned: true, file: h.state.dir + "/pins/" + same.n });
            return;
        }
        const n = Date.now();
        const file = h.state.dir + "/pins/" + n;
        pinProc.pinId = "p" + n;
        pinProc.exec(["sh", "-c", "mkdir -p \"${2%/*}\" && cliphist decode \"$1\" > \"$2.part\" && mv \"$2.part\" \"$2\"", "sh", e.id, file]);
        savePins([{ n: n, line: e.preview }].concat(pinList));
    }
    function unpin(e) {
        const n = String(e.id).slice(1);
        Quickshell.execDetached(["rm", "-f", e.file]);
        savePins(pinList.filter(p => String(p.n) !== n));
    }
    Process {
        id: pinProc
        // The pin being written: the pinned entry is listed (and previewed) at once, before its
        // file is there; once it is, a preview that read too early reads it again.
        property string pinId: ""
        onExited: {
            const e = h.pinned.find(x => x.id === pinId);
            if (e && h.textId === pinId) {
                h.textId = "";
                h.wantText(e);
            }
            pinId = "";
        }
    }
    Process {
        id: edit
        onExited: h.refresh()
    }

    // Copies the entry (a picture with its type, copied files as files) and, with `paste`, pastes it
    // into the window that has the keyboard (kit/launch/paste.js).
    function copy(e, paste, terminal) {
        // Copied files go back as a URI list, without the "copy"/"cut" line Nemo puts first.
        const fill = "case \"$2\" in text/uri-list) cliphist decode \"$1\" | grep -v -x -e copy -e cut | wl-copy --type \"$2\" ;; '') cliphist decode \"$1\" | wl-copy ;; *) cliphist decode \"$1\" | wl-copy --type \"$2\" ;; esac";
        Launch.app(Paste.command(fill.replace(/cliphist decode "\$1"/g, h.source(e)), e.pinned ? e.file : e.id, e.mime || "", paste, terminal), "clipboard");
    }

    Process {
        id: list
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                h.recent = C.parseList(text);
                h.loaded = true;
                h.listed();
            }
        }
    }
    // The clipboard isn't recorded: switch the recording on (the Turn on button), then look again.
    function turnOn() {
        turnOnProc.running = true;
    }
    Process {
        id: turnOnProc
        command: ["systemctl", "--user", "enable", "--now", "cliphist"]
        onExited: h.refresh()
    }
    Process {
        id: recordingCheck
        command: ["systemctl", "--user", "is-active", "-q", "cliphist"]
        onExited: code => h.recording = code === 0
    }

    // The picker has left: nothing of the last look stays in memory (the lists, the pictures decoded
    // for the previews, which sit in the page cache the unit is charged for). The next open
    // reads cliphist again anyway.
    function release() {
        list.running = false;
        textRead?.stop();
        textRead = null;
        worker.running = false;
        queue = [];
        recent = [];
        files = {};
        thumbs = {};
        textId = "";
        fullText = "";
        loaded = false;
        Quickshell.execDetached(["rm", "-rf", cacheDir]);
    }

    // Pictures decoded in an earlier run may belong to ids cliphist has dropped since.
    Component.onCompleted: Quickshell.execDetached(["rm", "-rf", cacheDir])
}
