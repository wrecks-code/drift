import QtQuick
import "../../kit/qs"
import "../../kit/services"
import "worktime.js" as W

// drift · Work Time's data: the two files the machine's own time tracking writes (paths in
// Settings → Work Time), read again on each change (LiveFile) and only read, and what they
// mean now (worktime.js `view`).
QtObject {
    id: root

    property var conf: ({})

    readonly property string home: Paths.home
    property var work: null
    property real pauseUntil: 0
    property real nowSec: Now.ms / 1000
    readonly property string today: Now.today
    // The day a break was seen (the pause file): without break_minutes in the work file, the break
    // is then no longer derived (worktime.js).
    property string breakSeenOn: ""
    readonly property var v: W.view(work, pauseUntil, nowSec, conf.targetHours, today, breakSeenOn === today)
    readonly property string tone: W.tone(v)

    readonly property LiveFile workFile: LiveFile {
        path: W.path(root.conf.workFile, root.home)
        onRead: text => {
            try {
                root.work = JSON.parse(text);
            } catch (e) {
                root.work = null;
            }
        }
        onGone: root.work = null
    }

    readonly property LiveFile pauseFile: LiveFile {
        path: W.path(root.conf.pauseFile, root.home)
        onRead: text => {
            root.pauseUntil = parseFloat(text) || 0;
            if (root.pauseUntil > root.nowSec)
                root.breakSeenOn = root.today;
        }
        onGone: root.pauseUntil = 0
    }
}
