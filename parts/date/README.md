# Date

Reference for `parts/date/`

The date in the bar, in a style of your choice, and a month calendar in the popout.

For the contract every bar widget follows, see [WIDGETS.md → The contract](../../docs/WIDGETS.md#the-contract). The clock beside it: [Time](../time/README.md).

## Settings

- **Pill:** `DatePill.qml` draws the date, and with `showWeek` a dot and the ISO week ("W50"). The text comes from `kit/bar/dates.js` (the one way Drift writes a date), so its shape follows Region & Location → Language of dates. `format` picks one of the styles (`short` by default, `long`, `dayLong`, `dayYear`, `weekdayNumeric`, `numeric`, `numericYear`, `iso`) or `custom`, which uses `customFormat` (d, dd, ddd, dddd, M, MM, MMM, MMMM, yy, yyyy; an empty pattern falls back to `short`).
- A Qt pattern saved by an older version still works as it is. `muted` draws it in the quiet colour so the time stands out. The day changes on the minute tick of `SystemClock`. No wheel, no middle click.
- **Popout:** `Popout.qml` opens with today written out and "Week N" with the days left in the year. Below is a month of six weeks with ISO week numbers, starting on the locale's first weekday. Today is a filled circle, public holidays carry a bar under the number (from `ServiceSettings.holidays`, set on the Region & Location page; `parts/region/holidays.js`), days of the neighbouring months are faint. A click on a day rings it and says below how far away it is; without a pick, the next holiday shows there.
- Arrows or the wheel move by month; the month name opens a month picker, the year a block of twelve years. A Today button returns. Every day is reachable by Tab, Enter and Space pick it.
- **Settings:** the format tiles preview today in each style; "Your own format" shows only for `custom`.

## Tests

Logic: `date.js` (the format choice, `isoWeek`) is checked by `tests/unit/date.test.mjs`; `calendar.js` (the month grid, shifting, day counts, the year picker) by `tests/unit/calendar.test.mjs`; `kit/bar/dates.js` by `tests/unit/dates.test.mjs`. The pill and its month popout run in `tests/qml/barhost/shell.qml`.
