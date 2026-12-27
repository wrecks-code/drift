# Next Meeting

Reference for `parts/nextMeeting/`

The bar widget for today's next meeting, with an agenda in the popout.

## Settings

- **Pill:** the calendar icon and a countdown ("1h31m", "<1m", "Now").
- The meeting is the running one for its first `nowWindowMinutes` (default 5; 0 turns "Now" off), else the next one that starts today, or within the next hour, so a meeting at 00:10 counts down from 23:10.
- Without a meeting the pill is hidden.
- The icon and the countdown turn to the attention tone during "Now" and in the last `titleLeadMinutes` (15) before the start. The title sits in a `BarDetail`: with `display` `hover` it shows on hover and by itself from `titleLeadMinutes` before the start until it is no longer "Now", never while the agenda is open and never in the compact form.
- It is cut at `titleWidth` px.
- The countdown ticks every 10 s. No wheel, no middle click.
- **Reminder:** `remindMinutes` (Off, 1, 5, 10; off by default) sends one notification that many minutes before each meeting, with "Join" where it has a link.
- **Popout:** `Popout.qml` is the agenda for `agendaDays` days (1 to 14): a heading per day ("Today · ...", "Tomorrow · ..."), that day's all-day events as one dim line, then the timed meetings with their time and place. Past ones are faded, the running one marked "Now".
- Join opens the meeting link (shown until the meeting is past). A click on a row opens the event's own link, else the day in the web calendar (`dayLink` of the Calendar page, `{date}` for the day); with neither the row is not clickable.
- Links open through `bar.launch(["xdg-open", url])` (the popout closes first). The heading refreshes the feed; the Calendar button shows while a calendar app or command is set and is looked up each time the popout opens.
- The pill's meeting is added to the agenda when it is past the agenda's days.
- **Settings:** `display`, `titleWidth`, `titleLeadMinutes`, `nowWindowMinutes`, `agendaDays`; a link to the Calendar page says why the pill is empty when the feed has a problem.

**Time left as water:** the running meeting's row fills with water up to its time left (`kit/qs/ProgressWater.qml`, `meetings.js` `left`) and its line says "20 min left"; the wave rolls on its own and stands still with "Reduce motion".

## Files and units

The events come from `CalendarFeed`, read once for every bar; which events count (cancelled, hidden titles) is [Calendar](../calendar/README.md)'s.

A marker file per meeting in `$XDG_RUNTIME_DIR/drift-meeting-reminders` (made with the shell's `set -C`, which lets one win; the `mkdir` of Ubuntu's coreutils can tell two that they made it) keeps it to one, however many bars run the widget and across a bar restart.

## Programs

the wait for Join runs in its own scope (`Launch.app`).

## Tests

Logic in `meetings.js` (`next`, `inAgenda`, `showTitle`, `countdown`, `eventLink`, `phase`, `agenda`), checked by `tests/unit/nextmeeting.test.mjs`; shared `kit/services/calendar-events.js` by `tests/unit/events.test.mjs`. The widget runs in `tests/qml/barhost/shell.qml` (no feed) and `tests/qml/bar/narrow.qml`.

## Decisions

All-day events never count here, [All-Day Events](../allDayEvents/README.md) shows them.

The `refreshSeconds` key is gone: the feed's rate is the Calendar page's.

For the contract every bar widget follows, see [WIDGETS.md → The contract](../../docs/WIDGETS.md#the-contract).
