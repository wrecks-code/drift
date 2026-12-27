import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import "clip.js" as C
import "kit/qs"

// A copied file's picture: the file manager's thumbnail if it made one, the picture itself, a
// still from a video (made here when needed), else the file type's icon.
Item {
    id: t

    required property string path
    required property var history
    // Crop to the box (rows) or show it whole (the preview's tiles).
    property bool crop: true

    readonly property string kind: C.mediaKind(path)
    readonly property string hash: Qt.md5(C.fileUri(path))
    readonly property string thumbRoot: Paths.cacheHome + "/thumbnails/"
    // Candidate files, best first; one lookup picks the first that exists, so the Image never
    // opens a missing file (Qt logs a warning for each).
    readonly property var sources: {
        const s = ["x-large", "large", "normal"].map(d => thumbRoot + d + "/" + hash + ".png");
        if (kind === "image")
            s.push(path);
        if (kind === "video" && history.thumbs[path])
            s.push(history.thumbs[path]);
        return s;
    }
    property string found: ""
    property bool looked: false
    onSourcesChanged: {
        look.running = false;
        looked = false;
        look.running = true;
    }
    onLookedChanged: if (looked && found === "" && kind === "video")
        history.wantVideo(path)

    Process {
        id: look
        running: true
        command: ["sh", "-c", "for f; do [ -s \"$f\" ] && { printf %s \"$f\"; exit 0; }; done", "sh"].concat(t.sources)
        stdout: StdioCollector {
            onStreamFinished: {
                t.found = text;
                t.looked = true;
            }
        }
    }

    Image {
        id: img
        anchors.fill: parent
        visible: status === Image.Ready
        source: t.found ? "file://" + t.found : ""
        sourceSize.width: Math.ceil(t.width * 2)
        sourceSize.height: Math.ceil(t.height * 2)
        fillMode: t.crop ? Image.PreserveAspectCrop : Image.PreserveAspectFit
        asynchronous: true
        cache: false
    }

    ThumbPlaceholder {
        visible: img.status !== Image.Ready
        share: "row"
        source: Quickshell.iconPath(C.iconFor(t.kind), "text-x-generic")
    }
}
