# Time

Reference for `parts/time/`

The time at the exact centre of the screen, and a timer and an alarm in the popout.

For the contract every bar widget follows, see [WIDGETS.md → The contract](../../docs/WIDGETS.md#the-contract). The date beside it: [Date](../date/README.md).

## Settings

- **Settings:** `showSeconds`. The time format is on the Region & Location page.
- **Pill:** `TimePill.qml` writes the time with `kit/bar/clock.js` (the one time format of Drift, 12 h or 24 h from Region & Location); `showSeconds` adds seconds and ticks every second instead of every minute. The time is the one bold text of the bar (`clock: true`, the `clock` exception in part.json).
- In the centre zone the pill is centred on its pivot, the colon in "HH:mm" (the middle segment with an even number of colons, the whole text without one), so the colon sits on the screen centre in any font (`barCentre`, [WIDGETS.md → Widget.qml](../../docs/WIDGETS.md#widgetqml)). Both sides get the width of the font's widest digits, so the pill does not change width while the time ticks. No wheel, no middle click.
- **Popout:** `Popout.qml` holds one timer and one alarm. The timer's digits sit between − and +; a click on them (or Enter) lets you type a duration ("25" minutes, "1:30", "1:02:30"), Up and Down or the wheel change it (a minute a notch, Shift ten seconds, between 10 s and 24 h). Start at the foot, then a click pauses and resumes; Reset ends it.
- The alarm's icon turns it on or off, − and + move it five minutes, its time can be typed ("7:15", "7:15 PM") or turned with the wheel (left of the colon the hour, right of it the minute). A ringing alarm takes over the popout until dismissed.

**Time left as water:** the running timer shows its time left as water in its readout (`kit/qs/ProgressWater.qml`); the wave rolls on its own and stands still with "Reduce motion".

## Files and units

- **State:** `Timers.qml` is a singleton, one timer and one alarm for every bar, running while the popout is closed.
- The alarm is kept in the part's state folder (`~/.local/state/drift/time/alarm.json`; one in the bar's folder, where it was earlier, moves over once), so it survives a restart; one more than ten minutes overdue does not ring (a suspend or restart). The timer is not kept.

## Programs

At the end it plays the freedesktop alarm sound with `pw-play` (the `pipewire` need), every 3 s for a minute at most or until dismissed, and asks the bar on the focused monitor (found through Hyprland, `ringScreen`) to open the popout.

## Tests

Logic: `time.js` (the pivot split and slot widths, `tests/unit/time.test.mjs`), `timers.js` (durations, parsing of typed values, the alarm's next time, `tests/unit/calendar.test.mjs`); `kit/bar/clock.js` by `tests/unit/clock.test.mjs`. The pill, the timer and the popout's typed values run in `tests/qml/bar/shell.qml`.

## Decisions

**Migrations:** `bold` and `showDots` are gone.
