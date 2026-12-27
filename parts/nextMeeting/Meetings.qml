import QtQuick
import "../../kit/qs"
import "../../kit/qs/notify.js" as Notify
import "../../kit/launch"
import "../../kit/services/calendar-events.js" as Events
import "../../kit/services"
import "meetings.js" as M

// drift · Next Meeting's data: the calendar feed (CalendarFeed, read once for every bar) with the
// shared rules applied, the next meeting, its countdown and the agenda's days; the reminders.
// All-day events don't count; cancelled ones and hidden titles are drift · Calendar's (Calendar.qml).
QtObject {
    id: root

    property var conf: ({})

    // The feed's events as the agenda shows them: its days, and the pill's meeting when that is
    // just after midnight.
    property var feed: CalendarFeed.events
    readonly property var cleaned: calendar.clean(feed)
    readonly property var events: M.withNext(M.inAgenda(cleaned, today, conf.agendaDays), next)
    property real now: Now.ms
    // Today's midnight: changes once a day, so the list above is not filtered again every tick.
    readonly property real today: new Date(now).setHours(0, 0, 0, 0)
    readonly property var next: M.next(cleaned, now, conf.nowWindowMinutes * 60000)
    readonly property string countdown: next ? M.countdown(next, now) : ""
    // Now, or within the lead time before the start (when the title unfolds by itself): attention.
    readonly property bool soon: next !== null && (countdown === "Now" || (conf.titleLeadMinutes > 0 && Events.startMs(next) - now <= conf.titleLeadMinutes * 60000))

    readonly property Calendar calendar: Calendar {}

    // "Remind me": one notification per meeting `remindMinutes` before it, with Join where a
    // link is known. A marker folder per meeting in the runtime dir (mkdir is atomic) keeps it to one
    // however many bars run this widget, and across a bar restart.
    property var reminded: ({})
    onNowChanged: remind()
    function remind() {
        if (!(conf.remindMinutes > 0))
            return;
        for (const ev of M.due(cleaned, now, conf.remindMinutes)) {
            const key = M.remindKey(ev);
            if (reminded[key])
                continue;
            reminded[key] = true;
            const r = M.reminder(ev, now);
            const note = Notify.args({ icon: "x-office-calendar", summary: r.summary, body: r.body, actions: r.join ? { join: "Join" } : {} });
            // In its own scope (Launch.app): the wait for Join, and the browser it opens, outlive the bar.
            Launch.app(["sh", "-c", 'd=$1/drift-meeting-reminders; mkdir -p "$d" && find "$d" -mindepth 1 -maxdepth 1 -mmin +2880 -delete 2>/dev/null; (set -C; : >"$d/$2") 2>/dev/null || exit 0; url=$3; shift 3; a=$("$@"); if [ "$a" = join ] && [ -n "$url" ]; then exec xdg-open "$url"; fi', "sh", Paths.runtime, key, r.join].concat(note), "meeting reminder");
        }
    }

    // Downloads the feed now; every bar reads it once drift-calendar is done.
    function refetch() {
        CalendarFeed.refetch();
    }
}
