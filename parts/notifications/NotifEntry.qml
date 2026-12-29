import QtQuick

// One notification as drift-notifications keeps it (Notifs) and the Drift bar mirrors it
// (NotifLink): what the cards draw, the same shape for a live one and one read back from the
// history file. `n` is Quickshell's Notification while the app can still hear about it (actions,
// closing); null once it is closed or after a restart, and always in the bar, which sets `live`.
QtObject {
    id: entry

    property string key: ""
    property real time: 0
    property string appName: ""
    // A URL (file:// or a themed icon's image://icon/…), "" for none.
    property string appIcon: ""
    property string image: ""
    property string summary: ""
    property string body: ""
    // 0 low, 1 normal, 2 critical.
    property int urgency: 1
    // [{ id, text }]; "default" is what a click on the card does.
    property var actions: []
    property int progress: -1
    property bool read: false
    // In the list under the bell, and saved in the history file.
    property bool inList: true
    property bool kept: true
    // The x-canonical-private-synchronous / x-dunst-stack-tag the app replaces it by.
    property string tag: ""
    // Its x-drift-withdraw hint: closed by the app it leaves the list too.
    property bool withdraws: false
    property var n: null
    property bool live: n !== null
    readonly property bool hasDefault: actions.some(a => a.id === "default")

    // An inline reply the app offers: the card's Reply opens a field, the app's placeholder
    // in it.
    property bool canReply: false
    property string replyHint: ""
    // Grouped by app. A popup: how many of the app's popups it took the place of. In the
    // bar's list: how many of the app's others this one stands for, whether its group is open,
    // whether it is one of the group's others, and whether that one is folded away (the group is
    // closed: its row has no height).
    property int popupMore: 0
    property int groupMore: 0
    property bool groupOpen: false
    property bool groupMember: false
    property bool groupFolded: false

    // The popup: in (not leaving), how long it stays, and a count bumped when it is refreshed
    // (replaced, the same words again) so its time starts over.
    property bool popupShown: false
    property int timeoutMs: 0
    property int popupGen: 0
    // Where it shows: the monitors' connector names (drift-notifications sets them when it shows).
    property var screens: []
    // Its copies drawn now (one per monitor, while in or leaving), and the ones under the pointer.
    property int copies: 0
    property int holds: 0

    // Its time, one clock for every copy: ms left, and when it last started counting (0 while it
    // does not). It counts while shown and no copy is under the pointer; `timedOut` when it ran out.
    property real leftMs: 0
    property real since: 0
    readonly property bool counting: popupShown && timeoutMs > 0 && holds === 0
    signal timedOut

    // The full time again (shown anew, replaced, the same words again).
    function restartTime() {
        leftMs = timeoutMs;
        since = 0;
        life.stop();
        if (counting)
            startCounting();
    }
    function startCounting() {
        since = Date.now();
        life.interval = Math.max(1, leftMs);
        life.restart();
    }
    onCountingChanged: {
        if (counting) {
            startCounting();
        } else {
            if (since > 0)
                leftMs = Math.max(0, leftMs - (Date.now() - since));
            since = 0;
            life.stop();
        }
    }
    onPopupGenChanged: restartTime()
    readonly property Timer life: Timer {
        onTriggered: {
            entry.leftMs = 0;
            entry.since = 0;
            entry.timedOut();
        }
    }

    // Set by Notifs: refreshes this entry from `n` once per event-loop turn, however many of its
    // properties changed.
    property var refresh: null
}
