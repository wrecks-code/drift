# Performance Monitor

Reference for `parts/performanceMonitor/`

The bar widget for CPU, GPU, VRAM and RAM load, with temperatures.

- **Pill:** `LoadPill.qml` draws a group each for CPU, GPU and RAM, with a dot between (`dots`; off keeps a small gap). Numbers sit in fixed slots of two tabular digits so the pill does not resize. With nothing visible the widget steps aside. Hovering a group picks the popout's tab. No wheel.
- **Popout:** `Widget.qml` builds a `Segments` (kit/qs: CPU, GPU, RAM; the one hovered when it opened) over `TopApps.qml`, up to five apps for that tab; the popout is as tall as they need, and slides to a smaller height once a list was shorter for 5 s (`ProcList`, kit/bar): CPU share, GPU load with VRAM in its own column, or memory. The tab list drops GPU while there is no GPU. The heading icon and a middle click open the system monitor (`SystemMonitor`, Mission Center). A narrow bar that drops the widget stops the readings too (`running`).

For the contract every bar widget follows, see [WIDGETS.md → The contract](../../docs/WIDGETS.md#the-contract). Rates on the network side: [Network Traffic](../networkTraffic/README.md).

## Settings

A temperature shows only when a sensor gave one, in the unit of Region & Location.

- `labels` is `text`, `icons` (drawn by `HwIcon.qml`) or `none`; with `text` and `display` other than `full`, the short form already uses the icons.
- The temperatures (`showTemps`) and the VRAM value fold away with `display`.
- `unit` writes RAM and VRAM as a percentage or in GB.
- VRAM is a part of the GPU group, in one of six looks (`vramStyle`: second value, ring, ring with value, line under the GPU, level bar, or the card icon filling up through `GpuFill.qml` and `VramChip.qml`).
- `gpuPciId` picks the card.
- `showTopApp` (off by default) puts the icon of the group's top app before its load, see below.
- **When a group shows** (`Load.qml`): `cpuShow`, `gpuShow`, `ramShow`, `vramShow` are `always`, `busy` or `off`; the page has one dropdown per value (Always, Above 50%, …, Off) that writes both keys. A busy group appears after 2 samples above its threshold (`cpuThreshold` 50, `gpuThreshold` 50, `ramThreshold` 80, `vramThreshold` 80 percent) and stays 6 s after the last one (`kit/bar/dwell.js`); VRAM appears at once and stays 8 s. A busy VRAM also brings the GPU group. See [STANDARDS.md](../../docs/STANDARDS.md) for the dwell and hold rule.
- **Top app's icon** (`showTopApp`): each group's own: most CPU share, most GPU load (then VRAM), most memory, grouped by `LoadApps.qml` as the popout's list, so both name the same app; one without an icon is its first letter on a tile, as there (`TopAppIcon`, kit/bar).
- Another app takes over only when the shown one was not on top for 3 samples in a row, 6 s (`topapp.js`).
- The icon's place is kept while there is none (nothing measured yet), so the numbers never move.
- **Migrations:** the VRAM value `high` became `busy`; `ramMode` and `vramUnit` became `unit`.

## Files and units

There is no shared `.js` of its own; number formatting is `kit/bar/units.js` and `kit/services/sysload.js` (`tests/unit/services.test.mjs`).

## Programs

The readings come from `kit/services/SystemLoad` (the `cpu`, `memory` and `gpu` modules, each held only while its group is not "Off"); the per-app lists from `Procs`.

The GPU group, its tab and its settings exist only while `nvidia-smi` reports a card; on Intel or AMD graphics the widget is CPU and RAM.

Processes are read (`Procs`, every 2 s) only while the setting is on and the pill draws a group; the GPU's (`nvidia-smi pmon`) only for the GPU group.

## Tests

The widget with stand-in readings runs in `tests/qml/barhost/shell.qml` (dots, no GPU, an NVIDIA card, the RAM tab's apps, the top app's icon and when processes are read) and `tests/qml/bar/`.

## Decisions

Measured on a desktop PC (740 processes) with all three groups always shown: about 35 ms of CPU time a second, 3.5 % of one core, over half of it the readers (`cat`, `nvidia-smi`); the work is done once however many bars there are.

Hidden on-demand groups cost nothing.
