# Night Light

Reference for `parts/nightLight/`.

`drift-night-light.service` (`systemd/drift-night-light.service`, part of `drift-session.target`, only under Hyprland, `Slice=session.slice`, crash loop reported by `drift-failed@`) runs `parts/nightLight/drift-night-light`, which is linked as `~/.local/bin/drift-night-light` (`files` in `part.json`).

## Settings

The part is `optional`: off means not started at login, but the Quick Settings tile still switches it on for the session (`offNote`).

**`NightLight.qml`** is the state object of the Quick Settings tile and the page: whether the service runs and whether the `on` file exists. `toggle()` starts or stops the service, `setMode()` picks off, on or schedule. `parts/quickSettings/Popout.qml` draws the tile (`showTileNightLight`).

## Files and units

**State.** `~/.local/state/drift/nightLight/on` means "On": the night colour all day (day colour set one kelvin above the night colour, as `wlsunset` needs).

## Programs

**What the program does**

- Starts `wlsunset` with arguments built from the settings: `driftNightLight` (`defaults.js`) and `latitude` / `longitude` of `driftRegion`. A schedule of `sun` uses the place (found by address through `bin/drift_lib/location.py` while none is picked and that is switched on, shared with the weather; without a place the fixed times hold); fixed times and fade use `-s`, `-S`, `-d`. `drift-night-light --print` shows the arguments.
- `wlsunset` gets `-o` for every monitor except one that shows HDR right now (`skipHdr`), read from the EOTF byte of the connector's `HDR_OUTPUT_METADATA`. With no monitor left, `wlsunset` is stopped, since without `-o` it would tint all of them.
- Waits on events and polls nothing: Hyprland's socket2 (monitors, fullscreen, workspace), inotify on `settings.json`, `~/.local/state/drift/nightLight/on` and `~/.cache/drift/location.json`, logind's session monitor (DRM is opened only while the session is active, since opening it during a VT switch can leave the card without a master after resume), and `wlsunset`'s pidfd (restart after a growing pause).
- `defaults.js` is read once at start; `bin/drift_lib/update.py` restarts the service when an update changes it.

## Tests

**Tests:** `tests/unit/test_night_light.py` drives the program with fake events and no Hyprland, DRM or `wlsunset`; `tests/unit/test_region.py` covers the shared location.
