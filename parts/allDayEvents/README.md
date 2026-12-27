# All-Day Events

Reference for `parts/allDayEvents/`

Today's all-day events (holidays, birthdays and the like) from the calendar feed. Next Meeting skips all-day events; this widget shows them. The feed itself, what counts as an event and how titles are cleaned belong to [Calendar](../calendar/README.md).

For the contract every bar widget follows, see [WIDGETS.md → The contract](../../docs/WIDGETS.md#the-contract).

## Settings

- **Pill:** an event icon, then one entry per event, side by side with a dot between. The short form is the part of the title before the first `:` ("Holiday: Anna" shows "Holiday"). A title with no colon is cut to `shortChars` (12) characters at a space, and the bar adds `…` while it is folded. The rest of the title sits in a `BarDetail`, so it follows `display` (default `hover`) and is cut at `titleWidth` px.
- With no event today the pill is hidden and takes no room. A day change is noticed within a minute, also after a suspend. No wheel and no middle click.
- **Popout:** `Popout.qml` lists the full titles, wrapped. An event that runs several days shows its range under the title, from its first day to the day before its end (an all-day event ends on the day after). Without events it shows "No all-day events today".
- The heading has a refresh action that fetches the feed at once (`CalendarFeed.refetch()`); the footer has a Calendar button while a calendar app or command is set. The popout asks for the app again each time it opens. A failed fetch shows `CalendarFeedProblem` at the top.
- **Settings:** `titleWidth` only. The link to the Calendar page says why the widget is empty when the feed has a problem (`CalendarFeedState`, kit/services).

## Files and units

**Data:** `CalendarFeed.events` through `Calendar.clean()`; nothing is read from the part itself.

## Tests

`allday.js` holds the logic: `entries` (today's events, a title once, sorted), `lastDay` and `shortForm`. `tests/unit/alldayevents.test.mjs` checks it together with the Calendar rules. The widget runs with the other bar widgets in `tests/qml/barhost/shell.qml` and in `tests/qml/bar/narrow.qml`.
