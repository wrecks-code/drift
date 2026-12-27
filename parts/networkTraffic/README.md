# Network Traffic

Reference for `parts/networkTraffic/`

The bar widget for up and down rates, there only while a transfer lasts.

For the contract every bar widget follows, see [WIDGETS.md → The contract](../../docs/WIDGETS.md#the-contract). The load side: [Performance Monitor](../performanceMonitor/README.md).

## Settings

- **Pill:** `NetPill.qml` draws an arrow per direction and, in a `BarDetail`, the rate (`display` folds it away). The arrow is drawn by `NetArrow.qml` in the style `arrowStyle` (`tray`, `arrow`, `chevron`); up and down differ by shape, not colour.
- `unit` is `MB` or `Mbit` (`MB/s` by default), `showUnit` writes it after the number, `showTopApp` puts the icon of the busiest app before the arrows.
- **When it shows** (`Net.qml`): a direction must stay above its threshold (`downThreshold` 8 Mbit/s, `upThreshold` 2 Mbit/s) for 8 s in a row, so a video buffering stays out of the bar, and then stays 6 s after it calms down (`kit/bar/dwell.js`; [STANDARDS.md](../../docs/STANDARDS.md)).
- Upload only counts when it is at least 5 % of the download: the ACKs of a big download are no upload (`net.js`).
- `style` `rates` shows the busy direction, `both` shows both with the quiet one dimmed. In the hold-off the arrow and number turn quiet. Before the first traffic the download side stands in, so the pill is never measured empty. Nothing moving: the pill is hidden.
- **Popout:** `Popout.qml` is an app list (`ProcList`): up to six apps named and iconed by `Procs`, down and up rates with a bar for the share, "Measuring…" until two blocks are in, or why nethogs failed; the popout is as tall as they need and shrinks after 5 s with fewer. The list is only measured while the popout is open (`popoutOpen`). The heading icon and a middle click open the system monitor (`SystemMonitor`, Mission Center). No wheel.

## Files and units

`net.js` (`uploadAbove`, `fmt`, `kbToMbit`) and `kit/services/traffic.js` do the numbers.

## Programs

The totals come from `kit/services/Traffic` (physical interfaces only, sampled once a second; a VPN tunnel would count twice), the per-app rates from the same service's `apps` module (nethogs, which runs as root, so it is held only while it is needed; the sudo rule it needs is in [INSTALL.md](../../docs/INSTALL.md#network-traffic-per-app)).

## Tests

Tests: `tests/unit/dwell.test.mjs` (appear and hold), the widget with a stand-in service in `tests/qml/barhost/shell.qml`, the service in `tests/qml/services.qml`.

## Decisions

**Migrations:** `appearSeconds` and `holdSeconds` are gone (fixed values now); the `triangle` and `circle` arrow styles became `tray`.
