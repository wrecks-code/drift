pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import "privacy.js" as P

// What is recording right now, judged by where each stream reads from, not by app names
// (privacy.js). Each kind runs only while referenced: `ServiceRef { service: Privacy;
// modules: ["screen", "camera", "mic"] }`.
// - camera: a stream reading a camera device (v4l2/libcamera) through PipeWire, or any process
//   besides PipeWire holding /dev/video* open (Chromium and Electron apps use V4L2 directly).
// - screen: a stream reading another video stream (the portal's screen cast), or a Hyprland
//   monitor capture lasting over 1.5 s (OBS, wf-recorder, Sunshine; a screenshot or the frozen
//   screen of one blips for 0.5 s), ending 1 s after a stop event that stays (a still screen
//   is kept repainting meanwhile). Window captures are left out: those are the shell's own
//   previews, and their stop event can name another window title than the start.
// - mic: a stream reading a real audio source (not a speaker monitor), neither side muted.
// Never a count of any video input as camera: a screen share would show up as the camera.
RefCounted {
    id: root

    moduleRefs: ({ screen: 0, camera: 0, mic: 0 })
    defaultModules: ["screen", "camera", "mic"]
    readonly property bool screenOn: moduleRefs.screen > 0
    readonly property bool cameraOn: moduleRefs.camera > 0
    readonly property bool micOn: moduleRefs.mic > 0

    // App names per kind; "" = in use, app unknown. Empty for a kind nobody holds.
    readonly property var screen: !screenOn ? [] : P.uniq(pw.screen.length ? pw.screen : (hyprCast ? [""] : []))
    readonly property var camera: !cameraOn ? [] : P.uniq(pw.camera.concat(deviceCamera))
    readonly property var mic: !micOn ? [] : P.uniq(pw.mic)

    // Single links, not Pipewire.linkGroups: a group's state stays Unlinked on Quickshell 0.3.2
    // even while its links are Active.
    readonly property var links: active && (screenOn || cameraOn || micOn) ? Pipewire.links.values : []

    // Link state, node properties and mute state only arrive for bound objects.
    PwObjectTracker {
        objects: root.links
    }
    PwObjectTracker {
        objects: {
            const out = [];
            for (const l of root.links) {
                if (l.source)
                    out.push(l.source);
                if (l.target)
                    out.push(l.target);
            }
            return out;
        }
    }

    function node(n) {
        // By media.class: Quickshell's isStream is only set for audio streams.
        return n ? { name: n.name ?? "", description: n.description ?? "", mediaClass: n.properties?.["media.class"] ?? "", props: n.properties ?? {}, muted: !!n.audio?.muted } : null;
    }
    readonly property var pw: P.classify(links.map(l => ({ active: l.state === PwLinkState.Active, source: node(l.source), target: node(l.target) })))

    // Processes with a webcam open, PipeWire itself left out (its readers are seen above).
    property var deviceCamera: []
    onCameraOnChanged: if (!cameraOn)
        deviceCamera = []
    // Every open and close of a webcam. Without one it waits for the first to appear and ends
    // (the Watch starts it again, now on the camera); an unplugged one ends it the same way. A
    // second camera plugged in while one is watched counts from the next start.
    Watch {
        id: camWatch
        wanted: root.cameraOn
        command: ["sh", "-c", "set -- /dev/video*; [ -e \"$1\" ] && exec inotifywait -m -q -e open -e close -e delete_self --format '%e %w' \"$@\"; exec inotifywait -q -e create --include '/video[0-9]+$' --format %f /dev"]
        stdout: SplitParser {
            onRead: line => {
                if (line.startsWith("DELETE_SELF"))
                    camWatch.running = false;
                camDebounce.restart();
            }
        }
    }
    Timer {
        id: camDebounce
        interval: 300
        onTriggered: {
            camCheck.running = false;
            camCheck.running = root.cameraOn;
        }
    }
    Process {
        id: camCheck
        running: root.cameraOn
        command: ["sh", "-c", "for p in $(fuser /dev/video* 2>/dev/null); do cat /proc/$p/comm 2>/dev/null; done"]
        stdout: StdioCollector {
            onStreamFinished: root.deviceCamera = P.cameraProcesses(text)
        }
    }

    // Hyprland monitor capture sessions ("monitor,DP-4"), from screencastv2. Hyprland reports a
    // capture as stopped 500 ms after its last frame, and a frame only comes when the monitor
    // repaints: a stream of a still screen (Sunshine) stopped and started with every change on it,
    // and the pill came and went. So while a monitor has a capture open, and for a second
    // after its stop event, a 1 px window on it repaints every 400 ms: a client still capturing
    // gets its next frame (and the capture starts again), a screenshot or a client that ended
    // asks for none. A capture counts after 1.5 s and ends 1 s after a stop that stays.
    property var casts: ({})
    property bool hyprCast: false
    // The monitors kept repainting, by connector name: open captures, and ones in their last second.
    property var capturedMonitors: []
    function setCasts(next) {
        casts = next;
        if (Object.keys(casts).length > 0) {
            endHold.stop();
            capturedMonitors = P.castMonitors(casts);
            if (!castHold.running && !hyprCast)
                castHold.start();
        } else {
            castHold.stop();
            if (!endHold.running)
                endHold.start();
        }
    }
    function endCasts() {
        endHold.stop();
        hyprCast = false;
        capturedMonitors = [];
    }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name === "screencastv2")
                root.setCasts(P.castEvent(root.casts, ev.data));
            else if (ev.name === "monitorremoved") {
                root.setCasts(P.monitorGone(root.casts, ev.data));
                if (Object.keys(root.casts).length === 0)
                    root.endCasts(); // an unplugged monitor's capture ends with it
            }
        }
    }
    Timer {
        id: castHold
        interval: 1500
        onTriggered: root.hyprCast = Object.keys(root.casts).length > 0
    }
    Timer {
        id: endHold
        interval: 1000
        onTriggered: root.endCasts()
    }

    // The repaint, while the screen is watched (CaptureFrames.qml). Loaded from its own file only
    // while needed: a window needs a Wayland display, and the tests run offscreen.
    Loader {
        active: root.screenOn && root.capturedMonitors.length > 0
        source: "CaptureFrames.qml"
        onLoaded: item.monitors = Qt.binding(() => root.capturedMonitors)
    }
}
