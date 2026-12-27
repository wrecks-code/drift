# Calendar

Reference for `parts/calendar/`

The calendar feed that Next Meeting and All-Day Events share. It has no pill of its own. Each widget keeps only how it looks in the bar ([Next Meeting](../nextMeeting/README.md), [All-Day Events](../allDayEvents/README.md)).

## Settings

The part is the settings page (System → Calendar) and `drift-calendar`; the feed and its state live in `kit/services`, so the widgets import no other part.

- The page sets the feeds: "Add calendar" opens a masked address and an optional name, each row shows the name and the host only, the bin removes one, "Check them now" runs `drift-calendar --test` (events per feed, or why not).
- It writes the file through `drift-calendar --set-feeds` on stdin (0600, no address on a command line or in a log), and the bar's `CalendarFeed` fetches again as soon as the file changes.
- The URL is a machine setting and stays out of `settings.json` and the repo.
- **Rules** (`kit/services/calendar.js`): `rules()` reads the settings, `clean()` drops cancelled events (title starts with one of `cancelledPrefixes` and a colon), removes `stripPattern` from every title (a pattern that does not compile removes nothing), then drops `hideTitles`. `kit/services/Calendar.qml` hands these to a widget and also looks up the calendar app (`drift-default-apps calendar`); `calendarCommand` goes before it. `dayLink` (with `{date}`) opens a day for an agenda row without a link of its own.
- **Page state:** `kit/services/CalendarFeedState.qml` only reads the cache file and says "Fetched at 14:05; 12 events in it" or why the fetch failed. `CalendarFeedProblem.qml` is the same line in both popouts.
- **Migrations:** the keys both widgets once had moved here; part.json lists them.

- The title filters, `calendarCommand` and `dayLink` are under Advanced.

## Files and units

- **One fetch per bar:** `kit/services/CalendarFeed.qml` (a singleton) runs `drift-calendar --write` at start and then every `refreshMinutes` (default 5, at least 1). The program writes `~/.cache/drift/calendar/events.json` (events from 31 days back to 15 ahead, plus `error` and `fetched`); the widgets only watch that file and filter. A restart of the bar parses nothing while the copy is fresh. A failed download keeps the last copy. The refresh in a popout runs it with `--no-cache`; a refresh during a run is queued.
- `kit/services/calendar-events.js` (list parsing, all-day dates, cancelled check) is shared with Next Meeting.

## Programs

- **Feed:** `drift-calendar` (a part.json `helper`, linked as `~/.local/bin/drift-calendar`; system Python with `python-icalendar` and `python-recurring-ical-events`) reads an ICS feed: any URL or file, from `--source`, `$DRIFT_CALENDAR_SOURCE` or `~/.config/drift/calendar-url`: one feed per line, "URL" or "URL name", whose events merge, each with its feed's name in `feed`.
- A feed that fails is named in the error ("Work: HTTP 404", "feed 2: …") and the others still show.
- Recurring events are expanded.

## Tests

Tests: `tests/unit/calendarfeed.test.mjs` (rules, the move of keys), `tests/unit/events.test.mjs`, `tests/unit/test_calendar.py` (`drift-calendar` against a made-up feed), `tests/unit/test_calendar_migration.py`.

## Decisions

Why a part carries its own helper: [WIDGETS.md → Self-contained](../../docs/WIDGETS.md#self-contained).
