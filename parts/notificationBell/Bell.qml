import QtQuick

// drift · Notification Bell's data: what the bell shows. The notifications and do not disturb
// belong to the shell's notification server, so the host hands them in as `session`
// ({ notifications: how many are unread, total: how many are in the list, doNotDisturb, running:
// false while the server does not answer }).
QtObject {
    // DS.read(<stored settings>, defaults.js), done by the host.
    property var conf: ({})
    property var session: ({ notifications: 0, total: 0, doNotDisturb: false })

    readonly property int count: session?.notifications ?? 0
    readonly property bool hasUnread: count > 0
    readonly property bool muted: !!session?.doNotDisturb
    // The server is not running (or restarting): neither "nothing waiting" nor muted is known.
    readonly property bool away: session?.running === false
    readonly property bool shown: !conf.hideWhenEmpty || (session?.total ?? 0) > 0 || muted || away
}
