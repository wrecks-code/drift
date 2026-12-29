# Quick Settings

Reference for `parts/quickSettings/`.

## Settings

The popout's layout is the page's "Parts of the popout", "Sliders" and "Drives" cards and the popout's own "Edit tiles", apart from the page's "Icons in the bar": each section (`SECTIONS` in `quick.js`: user and power row, sliders, power profile, tiles, drives) and each tile (`TILES`) has a `show…` key, the order is `sectionOrder` / `tileOrder` (empty = the default order, ids the code no longer knows are dropped, new ones appended).

The first six tiles are on by default, every tile added later is off, so an update never changes a panel.

`Popout.qml` places the sections by that order (a hidden one leaves no gap) and loads the tiles through a `Repeater` that is only rebuilt when the order changes.

A right click on any tile (or the Menu key) opens its page in drift · Settings: each tile's `settingsPage` in `Popout.qml`.

The tiles can also be edited in the popout itself: "Edit tiles" (the pencil in the top line, beside Settings and Power; under the tiles only when the top line is hidden) switches to edit mode, where a click switches no tile, each tile has a remove mark (Delete removes it too) and moves by drag or Ctrl+arrow, and the tiles that are off but could show here are an "Add" row (a click adds one at the end). "Done" leaves it. It writes the page's keys through `DriftSettings.setMany`, one write per edit: a remove the tile's `showTile…` false, an add its key true and `tileOrder` with it last, a move `tileOrder`, always the whole list of ids as a reorder list writes it (`quick.js` `removeTile`, `addTile`, `moveTile`, `placeTile`). Tiles come, go and move with the motion (`Appear`, `DriftReveal`, the grid's move transition on `M.moveMs`) only in edit mode; a change from elsewhere lands at once. The settings page has no list of tiles: its "Arrange the tiles" opens the popout.

Quick Settings' battery icon is on by default and shows only where UPower has a laptop battery.

### Volume per app

A right click on the volume icon opens a popout of its own (`VolumePopout.qml`): the output in use, the system sounds ([Sound](../sound/README.md)) and the apps, each a pill full of water like the OSD's (kit/qs `VolumePill`) that is its own slider; a click on its picture mutes. The round button opens drift · Sound. There is no card around the pills (the popout's `bare`): they come apart as drops from one under the icon and flow together again when it closes (kit/qs `DropRows`, on `Drops`, a shader that joins capsules by liquid necks).

The apps are the ones that play and the ones that played before, still have a window and are silent now (`AppMemory.qml`): a browser gives its sound up while a video is paused, and PipeWire knows nothing of it then. A silent one shows its last volume; one set meanwhile is given to the app when it plays again. The list is kept in `session.json` `playedApps`.

The output and input pages list only what plays or records, as rows with a slider (`AppVolumes.qml`, `VolumeRow.qml`).

### Tiles

- Tiles that need something hide without it: VPN without a profile, Power saver without power-profiles-daemon, Lock without hyprlock.
- Screenshot and Screen recording run `drift-screenshot area` / `drift-record area` once the popout has gone (the recording tile reads `drift-record`'s pid file and stops it with `drift-record stop`); Clipboard opens the clipboard surface on the bar's monitor through its global shortcut; Wallpaper runs `drift-wallpaper next`.
- Displays shows the display profile in use (`drift-displays profiles`, asked again when `current.lua` in its runtime folder changes) and runs `drift-displays next`: the next profile of these monitors, which a notification offers to keep; it hides without the Displays part.
- Game streaming reads `drift-streaming`'s `status.json` (Off, Starting, "On, waiting", "Client connected") and runs `drift-streaming toggle`, which starts or stops Sunshine; it hides while that file is missing (the Game Streaming part off) or names no Sunshine ([parts/streaming](../streaming/README.md)).
- Audio output and Audio input show the device in use; a click switches to the next one as the pill's icons do (`Status.switchNext()` / `switchNextInput()`, the devices picked on drift · Sound; with none picked the list opens), the arrow opens the list.
- Airplane mode (`airplane.js`) turns Wi-Fi and Bluetooth off and keeps which were on in `~/.local/state/drift/quickSettings/airplane.json`; off again, exactly those come back. A radio switched on by hand ends it; the Wi-Fi and Bluetooth tiles say "Off · Airplane mode" meanwhile.

### Drives

The drives (`DriveLine.qml`, one `DriveMeter.qml` per picked drive) are one line each: icon, name, meter, percent.

The figure is bold from Disk Space's warning line (its `threshold`, which is why part.json `uses` names `diskSpace`).

Model, free space and mount point are in the tooltip on hover, a `TipWindow` of its own so the popout's card does not cut it off; Disk Space's popout shows them all the time.

## Programs

The power profile is set from Quick Settings (`ProfileSwitch.qml`, under the sliders): one segment per profile power-profiles-daemon offers, read with `busctl` (`Power.profiles`; Quickshell alone cannot tell a missing daemon from one on balanced), hidden without the daemon. A profile another program holds (GameMode) is named below it (`Power.holdLine`); picking a profile releases the hold, as the daemon does.

## Tests

`drift test powerprofiles` runs both against a fake daemon and UPower on a bus of its own: three profiles with a battery, two without, no daemon.

## Decisions

Dark/light and HDR have no tile: Drift has no light theme, and HDR is a per-monitor setting with a countdown on Displays.
