import QtQuick
import "../../kit/bar"
import "../../kit/qs"
import "../../kit/motion"
import "timers.js" as T
import "../../kit/bar/duration.js" as Dur
import "../../kit/bar/clock.js" as Clock

// The Time popout: one timer and one alarm, each set without a wheel too: a click on the
// value (or Enter on it) lets the user type it ("25", "1:30"; "7:15", "7:15 PM"), − and + beside
// it, Up and Down while it has the focus, the wheel (a minute a notch, Shift ten seconds; on the
// alarm its hours or minutes). The timer: Start at its foot, then a click on it pauses and resumes
// it, it rings when it ends. The alarm: its icon turns it on and off; a typed time turns it on.
// The state lives in Timers, so both keep running while the popout is closed.
PopoutColumn {
    id: popout

    // The timer and alarm (one for every bar, Timers); the host hands them in as every popout's data.
    property QtObject timers: Timers

    // Ticks only while the popout is open and the timer runs or the alarm is on.
    property real now: Date.now()
    Timer {
        running: popout.timers.timerState === "running" || popout.timers.alarmDue > 0
        interval: 200
        repeat: true
        triggeredOnStart: true
        onTriggered: popout.now = Date.now()
    }
    Connections {
        target: popout.timers
        function onTimerStateChanged() {
            popout.now = Date.now();
        }
        function onAlarmDueChanged() {
            popout.now = Date.now();
        }
    }

    readonly property string ts: popout.timers.timerState
    // A ringing alarm takes over the popout until it is dismissed.
    readonly property bool alarming: popout.timers.alarmRinging
    readonly property bool alarmOn: popout.timers.alarmDue > 0
    readonly property bool active: ts === "running" || ts === "paused"
    readonly property real remainingMs: popout.timers.remaining(now)
    readonly property real total: active ? Math.max(popout.timers.durationMs, remainingMs) : popout.timers.durationMs
    // The time left, 0..1: water in the readout.
    readonly property real timeLeft: alarming ? 0 : active ? (total > 0 ? remainingMs / total : 0) : ts === "idle" ? 1 : 0


    function toggle() {
        if (alarming)
            popout.timers.dismissAlarm();
        else if (ts === "running")
            popout.timers.pause();
        else if (ts === "ringing")
            popout.timers.reset();
        else
            popout.timers.start();
    }
    // A notch is a minute, with Shift ten seconds.
    function scroll(up, fine) {
        if (alarming || ts === "ringing")
            return;
        const step = fine ? 10000 : 60000;
        popout.timers.nudge(up ? step : -step);
    }

    function scrollAlarm(hours, up, coarse) {
        popout.timers.turnAlarm(hours, (up ? 1 : -1) * (coarse && !hours ? 5 : 1));
    }

    // Typing a value: "timer", "alarm" or "" (none). Enter sets it (an idle timer starts, the
    // alarm turns on), Escape or leaving the field keeps the old one.
    property string editing: ""
    readonly property bool timerSettable: !alarming && ts !== "ringing"
    function edit(which) {
        editing = which;
        Qt.callLater(() => (which === "timer" ? timerField : alarmField).input.forceActiveFocus());
    }
    function commit(which, text) {
        if (which === "timer") {
            const ms = T.parseDuration(text);
            if (isNaN(ms))
                return false;
            if (ts === "idle")
                popout.timers.start(ms);
            else
                popout.timers.setDuration(ms);
        } else {
            const at = T.parseTime(text, DriftSettings.timeLook);
            if (isNaN(at))
                return false;
            popout.timers.setAlarm(at);
        }
        editing = "";
        return true;
    }
    // The readout's click: an idle timer is typed, a running one pauses, and so on.
    function readoutClicked() {
        if (ts === "idle" && !alarming)
            edit("timer");
        else
            toggle();
    }

    // The timer's digits between − and +. The digits are a button: a click, Enter or Space type an
    // idle timer and pause, resume or dismiss it otherwise; the wheel or Up and Down set it.
    Row {
        id: timerRow
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Sizes.spaceS

        PillButton {
            objectName: "timerLess"
            anchors.verticalCenter: parent.verticalCenter
            visible: popout.timerSettable
            iconName: "remove"
            Accessible.name: "A minute less"
            onClicked: popout.scroll(false, false)
        }

        DriftInput {
            id: timerField
            objectName: "timerField"
            anchors.verticalCenter: parent.verticalCenter
            visible: popout.editing === "timer"
            width: 160 // size-exempt: an input for "m:ss", not a step
            placeholderText: T.clock(popout.remainingMs, popout.ts === "running")
            accessibleName: "Timer, minutes or m:ss"
            onVisibleChanged: if (visible) {
                text = "";
                error = false;
            }
            onKeyPressed: event => {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    error = !popout.commit("timer", text);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Escape) {
                    popout.editing = "";
                    readoutButton.forceActiveFocus();
                    event.accepted = true;
                }
            }
            input.onActiveFocusChanged: if (!input.activeFocus && popout.editing === "timer")
                popout.editing = ""
        }

        Rectangle {
            id: readoutButton
            objectName: "timerReadout"
            visible: popout.editing !== "timer"
            anchors.verticalCenter: parent.verticalCenter
            width: readout.implicitWidth + 2 * Sizes.spaceM
            height: readout.implicitHeight
            radius: Sizes.radiusM
            color: Colours.fill(false, readoutArea.pressed, readoutArea.containsMouse)
            activeFocusOnTab: true

            FocusRing {
                radius: readoutButton.radius
            }
            Accessible.role: Accessible.Button
            Accessible.name: popout.alarming ? "Dismiss alarm" : popout.ts === "running" ? "Pause timer" : popout.ts === "paused" ? "Resume timer" : popout.ts === "ringing" ? "Dismiss timer" : "Type the timer"
            Keys.onPressed: event => {
                if (Press.activates(event))
                    popout.readoutClicked();
                else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down)
                    popout.scroll(event.key === Qt.Key_Up, event.modifiers & Qt.ShiftModifier);
                else
                    return;
                event.accepted = true;
            }

            ProgressWater {
                id: water
                anchors.fill: parent
                radius: parent.radius
                level: popout.active ? popout.timeLeft : 0
            }

            PopoutText {
                id: readout
                role: "title"
                anchors.centerIn: parent
                text: popout.alarming ? T.hhmm(popout.timers.alarmAt, DriftSettings.timeLook) : popout.ts === "ringing" ? "Time's up" : T.clock(popout.remainingMs, popout.ts === "running")
                font.pixelSize: popout.ts === "ringing" && !popout.alarming ? Sizes.textDisplayS : Sizes.textDisplay
                font.features: {
                    "tnum": 1
                }
                opacity: popout.ts === "paused" && !popout.alarming ? Colours.quietLevel : 1
            }

            MouseArea {
                id: readoutArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: popout.readoutClicked()
                onWheel: wheel => popout.scroll(wheel.angleDelta.y > 0, wheel.modifiers & Qt.ShiftModifier)
            }
        }

        PillButton {
            objectName: "timerMore"
            anchors.verticalCenter: parent.verticalCenter
            visible: popout.timerSettable
            iconName: "add"
            Accessible.name: "A minute more"
            onClicked: popout.scroll(true, false)
        }
    }

    // The status line folds open and shut and keeps its last words while it folds away.
    Fold {
        open: status.text !== ""
        cfg: DriftSettings.motion
        width: parent.width

        PopoutText {
            role: "quiet"
            anchors.horizontalCenter: parent.horizontalCenter
            text: status.text || status.kept
        }
    }

    QtObject {
        id: status
        property string kept
        onTextChanged: if (text !== "")
            kept = text
        readonly property string text: {
            if (popout.alarming)
                return "Alarm";
            switch (popout.ts) {
            case "running":
                return "Ends at " + Clock.time(popout.timers.endsAt, DriftSettings.timeLook);
            case "paused":
                return "Paused";
            case "ringing":
                return "The " + T.spoken(popout.timers.durationMs) + " timer has ended";
            }
            return "";
        }
    }

    PillButton {
        id: foot
        anchors.horizontalCenter: parent.horizontalCenter
        text: popout.alarming || popout.ts === "ringing" ? "Dismiss" : popout.ts === "idle" ? "Start" : "Reset"
        on: text === "Start"
        onClicked: popout.alarming ? popout.timers.dismissAlarm() : popout.ts === "idle" ? popout.timers.start() : popout.timers.reset()
    }

    Column {
        id: alarm
        width: parent.width
        visible: !popout.alarming
        spacing: Sizes.spaceM

        PopoutDivider {}

        // The alarm: its icon turns it on and off; − and + move it five minutes; its time is a
        // button that types it (a click, Enter or Space), the wheel or Up and Down turn it (Up and
        // Down the minute, with Shift the hour; the wheel left of the colon the hour).
        Row {
            id: alarmRow
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Sizes.spaceS

            PillButton {
                id: alarmSwitch
                objectName: "alarmSwitch"
                anchors.verticalCenter: parent.verticalCenter
                iconName: popout.alarmOn ? "alarm_on" : "alarm"
                on: popout.alarmOn
                Accessible.name: popout.alarmOn ? "Turn off the alarm" : "Turn on the alarm"
                onClicked: popout.timers.toggleAlarm()
            }
            PillButton {
                objectName: "alarmLess"
                anchors.verticalCenter: parent.verticalCenter
                iconName: "remove"
                Accessible.name: "Five minutes earlier"
                onClicked: popout.scrollAlarm(false, false, true)
            }

            DriftInput {
                id: alarmField
                objectName: "alarmField"
                anchors.verticalCenter: parent.verticalCenter
                visible: popout.editing === "alarm"
                width: 160 // size-exempt: an input for an alarm time, not a step
                placeholderText: alarmTime.text
                accessibleName: "Alarm time"
                onVisibleChanged: if (visible) {
                    text = "";
                    error = false;
                }
                onKeyPressed: event => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        error = !popout.commit("alarm", text);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Escape) {
                        popout.editing = "";
                        alarmButton.forceActiveFocus();
                        event.accepted = true;
                    }
                }
                input.onActiveFocusChanged: if (!input.activeFocus && popout.editing === "alarm")
                    popout.editing = ""
            }

            Rectangle {
                id: alarmButton
                visible: popout.editing !== "alarm"
                anchors.verticalCenter: parent.verticalCenter
                width: alarmTime.implicitWidth + 2 * Sizes.spaceM
                height: alarmTime.implicitHeight + 2 * Sizes.spaceXS
                radius: Sizes.radiusM
                color: Colours.fill(false, alarmArea.pressed, alarmArea.containsMouse)
                activeFocusOnTab: true

                FocusRing {
                    radius: alarmButton.radius
                }
                Accessible.role: Accessible.Button
                Accessible.name: "Type the alarm time, now " + alarmTime.text
                Keys.onPressed: event => {
                    if (Press.activates(event))
                        popout.edit("alarm");
                    else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down)
                        popout.scrollAlarm((event.modifiers & Qt.ShiftModifier) !== 0, event.key === Qt.Key_Up, false);
                    else
                        return;
                    event.accepted = true;
                }

                // The alarm's time is a display too, a size above the text.
                PopoutText {
                    id: alarmTime
                    role: "title"
                    anchors.centerIn: parent
                    opacity: popout.alarmOn ? 1 : Colours.quietLevel
                    text: T.hhmm(popout.timers.alarmAt, DriftSettings.timeLook)
                    font.pixelSize: Sizes.textXL
                    font.features: {
                        "tnum": 1
                    }
                }

                MouseArea {
                    id: alarmArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: popout.edit("alarm")
                    // Left of the time's middle (the colon) turns the hour, right of it the minute.
                    onWheel: wheel => popout.scrollAlarm(wheel.x < width / 2, wheel.angleDelta.y > 0, wheel.modifiers & Qt.ShiftModifier)
                }
            }

            PillButton {
                objectName: "alarmMore"
                anchors.verticalCenter: parent.verticalCenter
                iconName: "add"
                Accessible.name: "Five minutes later"
                onClicked: popout.scrollAlarm(false, true, true)
            }
        }

        Fold {
            open: popout.alarmOn
            cfg: DriftSettings.motion
            width: parent.width

            PopoutText {
                id: alarmIn
                role: "quiet"
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property string live: popout.alarmOn ? Dur.until(Math.ceil(Math.max(0, popout.timers.alarmDue - popout.now) / 60000) * 60000) : ""
                property string kept
                onLiveChanged: if (live !== "")
                    kept = live
                text: live || kept
            }
        }
    }

    // For the headless test.
    readonly property string readoutText: readout.text
    readonly property string statusText: status.text
    readonly property alias water: water
    readonly property string footText: foot.visible ? foot.text : ""
    readonly property string alarmText: alarm.visible ? alarmTime.text + (popout.alarmOn ? " " + alarmIn.text : "") : ""
}
