# Bar

Reference for `parts/bar/` and `surfaces/bar/`.

The top bar, one window per monitor named by Settings → Bar → Show on (`drift-bar.service`, `qs -c bar`). It is never optional. It holds the zones of widgets (the layout is `leftItems`, `centerItems` and `rightItems` in `driftBar`, see [WIDGETS.md](../../docs/WIDGETS.md#the-layout)), their popouts, the tray (`bar/Tray.qml`, items behind a chevron come from `hiddenTrayIds` in `session.json`) and the workspace dots (off in the default layout).

Narrow bars fold, then drop widgets ([Narrow bars](../../docs/WIDGETS.md#narrow-bars)).

## Settings

**Layout** (`BarLayoutEditor.qml`, geometry in `chips.js`): the page starts with a picture of the bar, which took over the old Widgets page. In the centre zone Time stands on the picture's middle line, as its colon does on the screen.

**Burn-in protection** (`BarGuard.qml`, `oled.js`): auto-hide (the bar then reserves no room), pixel shift and dimming, each on its own set of monitors.

"Hide the bar" (`hideMode`) is Never, Smart or Always, as the dock's; `autoHide` (a switch until then) migrates to Always or Never.

Smart hides the bar while a window on the monitor's shown workspace reaches into its strip (`CoveredMonitors.qml`, `coveredMonitors` in `kit/qs/hypr.js`).

A tiled or maximised window counts from the top of the room Hyprland leaves the windows, not where it stands: with "Make room" the shown bar pushes it down and the hidden bar lets it grow back, so judging where it stands would flip the bar each time.

A floating window counts where it stands and is polled every 750 ms (no event while it is dragged).

"Show after" and "Hide after" (`showAfterMs`, `hideAfterMs`) are the delays at the top edge and after the pointer left.

**Time left as water**: a timer's and a running meeting's time left fill with water (`ProgressWater`); the popouts have no style to pick.

## Keys

**Keys** (`part.json` `keys`): Super+N opens the notification list (`driftbar:notifications-<monitor>`, the bar of the monitor under the pointer); Super+Alt+L locks (`drift-lock`, also at the lock screen); Print and its Ctrl, Alt and Shift variants run `drift-screenshot` and `drift-record`; Super+Shift+C is the colour picker. `layers` lists `selection` and `hyprpicker`, which get no layer animation.

Each monitor also gets a transparent popout window (`PopoutLayer`, namespace `drift-bar-popout`) that takes the keyboard while a popout is open; a click on another monitor closes it: `hypr/drift/binds.lua` binds a plain left click (passed through) to `driftbar:click-<monitor>`, since on real outputs Hyprland does not hand the keyboard-holding window a press on another monitor (a nested Hyprland does, which the click-outside area reaching past the window still covers), and only one popout is open on the whole desktop.

## Files and units

**Unit:** `Slice=session.slice`, five failed starts in 60 s end as `failed` with `drift-failed@`, `QSG_ATLAS_WIDTH/HEIGHT=512` saves about 25 MiB ([MEMORY.md](../../docs/MEMORY.md)). No `bo_reuse=0`: it draws often, so Mesa empties its cache anyway. A `memory-thp.conf` drop-in is linked only on systemd 260 or newer.

## Programs

**Helpers and IPC:** `shell.qml` also runs the NetworkManager secret agent and the BlueZ pairing agent (`drift-nm-agent`, `drift-bt-agent`, both in `bin/`) and the Bluetooth output switch. `parts/bar/drift-tray-contextmenu` asks a tray item without a DBusMenu (a Wine app) for its own menu over the StatusNotifierItem interface. `qs -c bar ipc call bar popout <id>` opens a widget's popout, `bar reload` re-reads every file. The list behind the bell comes from `drift-notifications` over a socket (`surfaces/bar/notifications/NotifLink.qml`, [signals](../../docs/PARTS.md#signals-between-parts)); the bar reconnects every second.

## Tests

**Tests** (`part.json` `suites`): `bar`, `barlayout` (Settings → Bar → Layout by pointer and keyboard, `tests/qml/settingsapp/layout.qml`), `barnarrow`, `barseparators`, `barbusy`, `barkeys`, `barbaselinesmall`, `barbaselinenormal`, `barbaselinelarge`, `barhost` and `notifications`, in `tests/qml/bar/`, `tests/qml/barhost/` and `tests/qml/notify/`. Unit tests: `tests/unit/oled.test.mjs`, `barlayout.test.mjs`, `barchips.test.mjs`, `bargeometry.test.mjs`, `test_bar_outside.py`.

## Decisions

Nothing is mapped on the other monitors, where it would stand over a fullscreen app (`tests/showcase/make.sh --check bar_fullscreen`).
