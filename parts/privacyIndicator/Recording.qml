import QtQuick
import Quickshell
import "../../kit/services"
import "../../kit/qs"
import "../../kit/motion"
import "../../kit/services/discordcall.js" as Discord

// drift · Privacy Indicator's data: what is recording (the Privacy service: screen, camera and
// microphone, always all three) and what the capsule shows. Shared by the pill and the app list.
Item {
    id: root

    // Who reports the recordings: { screen, camera, mic } app name lists (tests hand in their own).
    property var source: Privacy
    // Voice Call says so while the user is muted in the call: then Discord's microphone, still open
    // to Discord itself, is left out here.
    property bool callShown: DiscordCall.call !== null
    property bool callMuted: callShown && (DiscordCall.mute || DiscordCall.deaf)
    readonly property var mics: (source?.mic ?? []).filter(n => !(callMuted && Discord.isDiscord(n)))
    // The apps drift · Sound keeps silent while another one records (tests hand in their own).
    property var quiet: Audio.recordingApps.filter(a => DriftSession.value("quietMics", []).includes(a.key) && Audio.appMuted(a) && !(callShown && Discord.isDiscord(a.key))).map(a => a.name)

    function using(kind) {
        return kind === "mic" ? mics : source?.[kind] ?? [];
    }

    readonly property var watched: ["screen", "camera", "mic"]
    readonly property var current: watched.filter(k => using(k).length > 0).concat(quiet.length > 0 ? ["quiet"] : [])

    // Shown state: appears at once, disappears only after 800 ms without use, so a stream
    // renegotiating (a few ms unlinked) doesn't make the capsule flicker.
    property var live: []
    onCurrentChanged: {
        if (current.length > 0) {
            hideDelay.stop();
            live = current;
        } else {
            hideDelay.restart();
        }
    }
    Component.onCompleted: live = current
    Timer {
        id: hideDelay
        interval: 800
        onTriggered: root.live = root.current
    }
    readonly property bool shown: live.length > 0

    // The capsule keeps its last icons while it animates out (Drift motion).
    readonly property Held heldItems: Held {
        value: root.live
        when: root.live.length > 0
    }
    readonly property var items: heldItems.kept ?? []
    readonly property string word: items.length === 0 ? "" : ({
            screen: ownRecording ? "Rec" : "Live",
            camera: "Camera",
            mic: "Mic",
            quiet: "Silent"
        })[items[0]]

    // One row per app, with everything it uses ("Camera · Microphone"): [{ name, kinds }].
    readonly property var apps: {
        const labels = { screen: "Screen", camera: "Camera", mic: "Microphone" };
        const by = new Map();
        for (const kind of watched)
            for (const name of using(kind)) {
                const r = by.get(name) ?? { name: name, kinds: [] };
                r.kinds.push(labels[kind]);
                by.set(name, r);
            }
        for (const name of quiet)
            by.set(name, { name: name, kinds: (by.get(name)?.kinds ?? []).concat(["Microphone silent"]) });
        return Array.from(by.values());
    }

    // Drift's own screen recording (the Screenshots part's drift-record, read by the kit's Recorder):
    // wf-recorder's pid while one runs, else 0 (tests set it).
    property int recorderPid: Recorder.pid
    readonly property bool ownRecording: recorderPid > 0 && live.indexOf("screen") !== -1
    // Stops it as its key does.
    function stopRecording() {
        return Recorder.stop(recorderPid);
    }

    ServiceRef {
        service: Audio
    }
    ServiceRef {
        service: Privacy
        modules: root.watched
    }
}
