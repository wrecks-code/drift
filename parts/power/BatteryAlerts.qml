import QtQuick
import Quickshell.Io
import "../../kit/qs"
import "../../kit/qs/settings.js" as DS
import "../../kit/services"
import "../../kit/services/power.js" as P
import "../../kit/qs/notify.js" as Notify
import "defaults.js" as D

// Battery warnings: one notification when the charge falls to the low line on battery power, one
// critical notification at the lower line, each once per discharge (plugging in starts over). The
// critical one goes out as urgency critical, so do not disturb and fullscreen let it through as the
// notification server's rules say. A machine without a battery sends nothing. Create it once, in a
// process that runs once (drift-power, with the power menu); two copies would warn twice. The notification
// goes through the freedesktop interface (kit/qs/notify.js), like any app's. With a critical action
// (batteryCriticalAction) the PC suspends or hibernates a minute after the critical warning, unless
// it was plugged in meanwhile.
Item {
    id: root

    // The data to judge: Power's summary; the headless test hands in a faked one.
    property var source: null
    readonly property var summary: source ?? Power.summary

    readonly property var conf: DS.read(DriftSettings.store("driftPower"), D.defaults)

    property var state: ({ low: false, critical: false })
    // What went out, newest last: [{ kind, level }]; for the test.
    property var sent: []

    ServiceRef {
        service: Power
        active: root.source === null
    }

    // The command that shows one message ({ summary, body, urgency, icon }); the headless test
    // swaps it for busctl, which a bare CI container has even without libnotify.
    property var command: m => Notify.args({ urgency: m.urgency, icon: m.icon, summary: m.summary, body: m.body })

    function check() {
        const r = P.alertStep(state, summary, {
            enabled: conf.batteryAlerts,
            low: conf.batteryLowThreshold,
            critical: conf.batteryCriticalThreshold
        });
        state = r.state;
        if (r.send !== "")
            send(r.send, summary.level);
        if (r.send === "critical" && P.criticalCommand(conf.batteryCriticalAction).length > 0)
            grace.restart();
    }

    function send(kind, level) {
        const m = P.alertMessage(kind, level, conf.batteryCriticalAction);
        sent = sent.concat([{ kind: kind, level: level }]);
        const p = proc.createObject(root, { command: command(m) });
        p.running = true;
    }

    // The critical action: a minute after the critical warning, if the battery is still
    // critical and nothing is plugged in. `acted` lists what ran; for the test.
    property var acted: []
    property int graceMs: P.CRITICAL_GRACE_MS
    readonly property Timer grace: Timer {
        interval: root.graceMs
        onTriggered: {
            const cmd = P.criticalCommand(root.conf.batteryCriticalAction);
            if (cmd.length === 0 || !P.stillCritical(root.summary, { low: root.conf.batteryLowThreshold, critical: root.conf.batteryCriticalThreshold }))
                return;
            root.acted = root.acted.concat([cmd.join(" ")]);
            const p = proc.createObject(root, { command: root.actCommand(cmd) });
            p.running = true;
        }
    }
    // The headless test swaps it for a harmless one.
    property var actCommand: cmd => cmd

    onSummaryChanged: check()
    onConfChanged: check()

    Component {
        id: proc
        Process {
            onExited: destroy()
        }
    }
}
