pragma Singleton
import QtQuick
import Quickshell

// "Now" for every widget and page: one clock per process, so the Time pill, a countdown
// and the date change in the same frame on the minute, on every bar. Read `Now.minute` (a Date,
// changes on the minute), `Now.ms` (the same in ms), `Now.today` ("2026-12-20"). `Now.second`
// ticks every second only while something holds it: `ServiceRef { service: Now; active: … }`.
RefCounted {
    id: now

    // A test sets a Date here: every reader sees it.
    property var fake: null

    readonly property date minute: _minute
    readonly property date second: _second
    readonly property real ms: minute.getTime()
    readonly property string today: Qt.formatDate(minute, "yyyy-MM-dd")

    // Set by the handlers below, never bound to the clocks: a binding on a clock ran again
    // while the engine tore the process down and gave undefined ("Unable to assign [undefined] to
    // QDateTime", now and then in the suites); a handler does not run then.
    property date _minute: new Date()
    property date _second: new Date()
    // The clocks' last tick, null until they ticked: the system time until then.
    property var _tickMinute: null
    property var _tickSecond: null

    function _update() {
        _minute = fake ?? _tickMinute ?? new Date();
        _second = fake ?? (active ? _tickSecond : _tickMinute) ?? new Date();
    }

    onFakeChanged: _update()
    onActiveChanged: _update()
    Component.onCompleted: {
        _tickMinute = _valid(minuteClock.date);
        _tickSecond = _valid(secondClock.date);
        _update();
    }
    function _valid(d) {
        return d && !isNaN(d.getTime()) ? d : null;
    }

    SystemClock {
        id: minuteClock
        precision: SystemClock.Minutes
        onDateChanged: {
            now._tickMinute = date;
            now._update();
        }
    }
    SystemClock {
        id: secondClock
        enabled: now.active
        precision: SystemClock.Seconds
        onDateChanged: {
            now._tickSecond = date;
            now._update();
        }
    }
}
