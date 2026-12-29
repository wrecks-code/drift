import QtQuick
import Quickshell
import "../../kit/qs"
import "../../kit/services"
import "../../kit/qs/settings.js" as DS
import "defaults.js" as D
import "../../kit/services/discordcall.js" as Discord
import "quietMics.js" as Q

// drift · Sound's "While an app records", run by the Drift bar (once, not per monitor): mutes the
// picked apps' recording streams while another one records, and only those it muted come back.
// In the same turn of the loop, no settling: the first word counts. The rules: quietMics.js.
Scope {
    id: root

    readonly property var conf: DS.read(DriftSettings.store("driftSound"), D.defaults)

    readonly property ServiceRef audioRef: ServiceRef {
        service: Audio
    }

    readonly property bool live: Audio.active && Audio.ready && DriftSession.writable
    readonly property var apps: live ? Audio.recordingApps.filter(a => a.nodes.every(n => n.ready)).map(a => ({ key: a.key, name: a.name, muted: Audio.appMuted(a) })) : []
    readonly property var watched: [live, apps, conf.whileRecording]
    onWatchedChanged: Qt.callLater(run)

    // With Voice Call in the bar Discord's own mute goes along, so its button and the others in the
    // call see it.
    readonly property bool discordQuiet: Q.silenced(apps, conf.whileRecording).some(a => Discord.isDiscord(a.key))
    onDiscordQuietChanged: DiscordCall.quiet = discordQuiet

    function run() {
        if (!live || apps.length === 0)
            return;
        const known = DriftSession.value("recordingApps", []);
        const seen = Q.remember(known, apps);
        const before = DriftSession.value("quietMics", []);
        const r = Q.step(before, apps, conf.whileRecording);
        const changes = {};
        if (seen !== known)
            changes.recordingApps = seen;
        if (r.ours.join() !== before.join())
            changes.quietMics = r.ours;
        // Kept before the mute: whatever happens in between, it is known whose mute it is.
        if (Object.keys(changes).length > 0)
            DriftSession.setMany(changes);
        if (r.ours.length > 0)
            settle.restart();
        for (const a of Audio.recordingApps) {
            if (r.mute.includes(a.key) || r.unmute.includes(a.key))
                Audio.setAppMuted(a, r.mute.includes(a.key));
        }
    }

    Timer {
        id: settle
        interval: Q.SETTLE_MS
        onTriggered: {
            const before = DriftSession.value("quietMics", []);
            const left = Q.settled(before, root.apps, root.conf.whileRecording);
            if (left.length !== before.length)
                DriftSession.set("quietMics", left);
        }
    }
}
