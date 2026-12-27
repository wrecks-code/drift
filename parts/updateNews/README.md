# Update News

Reference for `parts/updateNews/`.

The bar widget for pending updates and what the last update brought. It has no service or helper of its own; it reads two files and runs `drift-sysupdates` through the page of [parts/updates](../updates/README.md).

## Settings

- **Pill:** hidden while there is nothing to say (`News.qml`), else one sign, the most pressing thing (`sign` in `news.js`): a restart, then a step by hand, then a box with the number of updates. The number stands only beside the box. Icons are drawn in `NewsIcon.qml`, the pill in `NewsPill.qml`.
- Settings: `trigger` (everything new or only decisions; it filters the pill only, the popout lists the pending system updates either way), `showCount`, `systemUpdates`, `rebootHint`.
- **Popout** (`Popout.qml`, 360 px): one short card each, in the pill's order: a restart, what needs the user, the pending system updates, the news since it was last open. "Refresh" in its heading starts `drift-sysupdates.service` (the program itself if the unit fails), and "Update in terminal" at its bottom, there while updates are pending, runs `xdg-terminal-exec drift-sysupdates --upgrade`.
- `migrations` drop the old `popoutEntries`. In the default bar the widget is the first of the right-hand items (`parts/bar/defaults.js`).

## Files and units

- **Sources:** (1) `~/.local/state/auto-updates/news.json`, the news ([The news file](#the-news-file)), read with the boot time; (2) `~/.local/state/drift/updates/system.json`, written by `parts/updates/drift-sysupdates` (`drift-sysupdates.timer`, every 4 hours): packages, Flatpak, firmware and a pending restart.
- A restart from `system.json` counts only when that count came after this boot.
- **Seen state:** `~/.local/state/drift/updateNews/seen.json`, shared by every bar; closing the popout marks all as read in every bar (`News.markSeen()`), so the list holds still while it is open. `drift migrate` imported the old copy once.
- `news.js` holds the logic: `unread`, the pill's sign, the restart check, the package, Flatpak and firmware line, the notice heading.

### The news file

Drift does not write `~/.local/state/auto-updates/news.json`; it is for whatever updates the machine, a script or a scheduled task that wants to say what it did. Without the file the widget shows only the pending system updates and a restart from `system.json`. It is read again on every change. Every key is optional:

```json
{
  "items": [
    {"time": "2026-01-10T09:00:00+01:00", "app": "Firefox", "version": "150", "text": "Vertical tabs", "tryIt": "Turn on vertical tabs in the sidebar's settings"}
  ],
  "attention": [
    {"title": "Merge a config file", "text": "/etc/pacman.conf.pacnew is waiting"}
  ],
  "rebootRecommendedAt": "2026-01-10T09:05:00+01:00",
  "rebootReason": "a new kernel is installed"
}
```

- `items`: what an update brought. `time` (ISO) decides whether it is new since the popout was last open; `app` and `version` are the heading, `tryIt` is shown instead of `text` where there is one, `icon` is an icon name.
- `attention`: what needs a step by hand, shown until it is gone from the file. `title` is what the card says; `text` is the whole story, shown only without a `title`.
- `rebootRecommendedAt` (ISO): a restart is due while this is later than the last boot, `rebootReason` says why.

## Programs

`needs` is `xdg-terminal-exec`.

`drift-sysupdates` only reads; it never refreshes the package database as root and never installs.

## Tests

**Tests:** `tests/unit/news.test.mjs` (`news.js`); `tests/qml/bar/shell.qml`, `barhost/shell.qml` and `baseline.qml` draw it in the bar; `tests/selftest.py` uses its `Popout.qml` as a lint case.

## Decisions

One sign in the pill and only short cards in the popout: an exclamation mark, a number and a restart arrow side by side read as clutter, and a long list is not read past its second entry. So news already seen, dates, the time of the count and the last run are not in it; Settings → Updates has the count's details.

The pill stays measured while empty, since a row in a hidden slot would not measure again when a child shows and kept the pill at 0 px.
