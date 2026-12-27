# Work Time

Reference for `parts/workTime/`

The bar widget for the workday: the time left to today's target, the overtime after it, or the time worked, and a cup during a break. It reads files that the machine's own time tracking writes and changes none of them; nothing is kept in Drift.

For the contract every bar widget follows, see [WIDGETS.md → The contract](../../docs/WIDGETS.md#the-contract).

- **Pill:** the icon is the short form (timer while running, more_time in overtime, a cup in a break or when the break is due, a clock while checked out); the time folds away with `display`. `show` is `left` (time left, or `+12m` overtime) or `worked`; in a break the pill always shows the break left. `targetHours` (default 8) sets the target. The tone is attention in overtime and when the break is due within 30 min, quiet while checked out. No wheel, no middle click.
- **Popout:** `Popout.qml` shows the headline (time left, or overtime, with "done at 17:05" or "since 16:30"), then only the rows that have something to say: the break ("by 14:05 · in 40m", "overdue since 14:05", "until 13:31 · 12m left", "31m taken"), "Worked today" with the first check-in, and a status when it is not the normal one. It changes no file.

## Files and units

- **Files:** `workFile` is JSON with `day` (`yyyy-MM-dd`), `hours`, `at` (unix time it was written) and `checked_in`; `since`, `break_minutes` and `last_in` are optional (the full format and what each gives is in the header of `worktime.js`). `pauseFile` holds the unix time a break ends and exists only during a break. `~/` is the home folder. Both are read every 5 s. With no file set, a file from another day or an unreadable one the pill is hidden; the settings page says which (`problem`). A file not rewritten for 10 min shows "Not updated since ...".

## Tests

`worktime.js` (`view`, `day`, `pillMs`, `pillSign`, `tone`, `problem`) is checked by `tests/unit/worktime.test.mjs`; durations are `kit/bar/duration.js` (`tests/unit/events.test.mjs`). The widget and the popout's rows run in `tests/qml/barhost/shell.qml`.

## Decisions

- **Break rule** (`worktime.js`): 30 min are due before more than 6 h of work, 45 min before more than 9 h, and no stretch of work runs longer than 6 h without one; a pause shorter than 15 min does not count. Without `break_minutes` the widget assumes no break yet, but only below 6 h and only if it saw no break today (the pause file); after that the break row stays out. A break due only after the target is reached is no concern until overtime.
