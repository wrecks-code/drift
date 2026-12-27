# Media

Reference for `parts/media/`.

The bar widget for what plays. The players come from `kit/services/Media` (MPRIS through
Quickshell; playerctld left out), the same pick the OSD follows: a playing player beats a paused one.

- **Pill:** the play/pause icon (a click on it pauses or plays, the one click of its own the
  contract allows) and the title (`titleWidth`, folds with `display`). While nothing plays the pill
  stays for `pausedHoldMinutes` minutes after the pause (0 gone at once, -1 as long as the player runs);
  with no player it is gone and takes no room (an open popout holds it, like every widget). No wheel: the pill shows no value to change.
- **Popout:** cover, title, artist, the player's name, position with seek (Mpris sends no position
  while a track plays: the popout asks once a second), previous / play / next, the player's own
  volume, and a row per player when more than one runs. A player picked there stays picked while
  it runs; the pill keeps following Media's pick.

## Files and units

playerctld itself, which the media keys follow, runs as `drift-playerctld.service` (this part's `units`);
it is skipped when D-Bus activation started one first.

## Tests

- Logic in `media.js` (tests/unit/media.test.mjs); the widget with stand-in players in
  `tests/qml/bar/shell.qml`.
