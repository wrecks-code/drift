import QtQuick
import Quickshell
import "notify.js" as Notify

// One notification shortly after a surface starts, when settings.json or session.json was broken
// then: with a settings.json that does not parse every surface runs on its defaults, and
// only the settings app said why. Sent once per start, never again for a later change (the settings
// app shows that). The bar has one (surfaces/bar/shell.qml).
Item {
    id: notice

    // Long enough for the notification daemon (in the bar's own process) to be up.
    property int delay: 5000
    property bool sent: false
    readonly property string text: [DriftSettings.problem !== "" ? "Drift started with its defaults: " + DriftSettings.problem : "", DriftSession.problem].filter(s => s !== "").join("\n")
    // What sends it; a test puts its own here.
    property var send: body => Quickshell.execDetached(Notify.args({ icon: "dialog-warning", summary: "Drift's settings could not be read", body: body }))

    Timer {
        running: true
        interval: notice.delay
        onTriggered: {
            if (notice.sent || notice.text === "")
                return;
            notice.sent = true;
            notice.send(notice.text);
        }
    }
}
