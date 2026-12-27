# On-Screen Display

Reference for `parts/osd/` and `surfaces/osd/`.

A popup for volume, mic, audio output, a player's own volume, brightness, keyboard light, Caps and Num Lock and keep awake (`drift-osd.service`, `qs -c osd`, optional). `Events.qml` holds every source and calls one `popup({ kind, level, … })`; `Osd.qml` shows the card on the monitor named by Show on, asked when it opens; `Card.qml` draws the card.

## Settings

**Look:** one card, the water pill: a pill filled with the notifications' water up to the level, the icon, the name and the value centred on it (`Card.qml`, the water is `kit/qs/TimeFill.qml`). Lock keys and keep awake have no level: the icon and the text, a pill as wide as they are. The water moves from the value before to the new one, on the way in too (`from`), and its wave rolls on its own while the card shows; with "Reduce motion" it stands at the level, still.

**Above the dock:** at Position "Bottom" the card sits 16 px above the edge, or above the dock while it shows on that monitor: `DockRoom` (`parts/dock/DockRoom.qml`) gives its room, from the dock's `dock-up-` / `dock-down-` signals. The move is not animated.

**Height:** `raise` (0 to 45, default 0, "Height" on the page) lifts the card above that place by that percent of the monitor's height, on every monitor; at "Centre" it does nothing.

**Preview:** "Show a preview" on the page, and every change of Position, Height or Size there, shows a sample volume card on the monitor of the settings window, whatever Show on says (`qs -c osd ipc call osd preview <monitor>`). It stays for "Stays for" after the last change.

**Track changes:** when the followed player (`Media.player`) moves to another track while it plays, the card shows the player's icon, the title and the artist as a plain pill (title · artist). Not for a player's first track (it must have been the followed one for a moment, `playerArmed`), not twice for one track, not while paused, not while the focused monitor shows something fullscreen (`FullscreenMonitors`), and not with "Show track changes" off (`showTrackChanges`, on by default). The rule is `player.js` `showsTrack`.

## Keys

**Keys:** the OSD is optional, so the keys exist in two forms (`hypr/drift/binds.lua`).

- Volume, mute and media keys are bound with the OSD installed and stay while it is off, then without a popup.
- A volume step at 100 % upwards or 0 % downwards changes nothing, so PipeWire and the player report nothing. The volume keys therefore also fire `driftosd:volume-up`, `volume-down`, `player-volume-up` or `player-volume-down` before their step, the bar's wheel the first two; the OSD shows the card from there only at that end (`audio.js` `atEnd`).
- Brightness and keyboard light keys fire `driftosd:brightness-up`, `brightness-down`, `keyboard-light-up`, `keyboard-light-down` while the OSD runs: no event exists for them, so the OSD steps the value itself (the laptop's backlight with `brightnessctl`, any other monitor over DDC with `ddcutil`, the focused monitor's own) and reads it again only after a pause. With the OSD off, `brightnessctl` steps the laptop panel only, never fully dark.
- Caps and Num Lock are release binds that let the key through and fire `driftosd:locks`.
- The bar fires `driftosd:awake-on` and `awake-off` when Keep awake is switched in Quick Settings.

## Files and units

**`apply.py`:** `drift apply` writes `~/.config/drift/osd-settings.lua` from `volumeStep` (1 to 20) and `brightnessStep` (1 to 25), so the keys and the popup use one step.

**Unit:** `bo_reuse=0`, a `memory-thp.conf` drop-in ([MEMORY.md](../../docs/MEMORY.md)). Off means volume, media and brightness keys still work without a popup (`offNote`).

## Programs

**Sources:** system volume and output through the audio service; mic level changes show nothing (auto gain would pop it up all the time). A player's volume shows with its own icon (`player.js`: the app from the MPRIS bus name, else "Player volume"). One change gives one card: a volume card shortly after one from the other source is an echo and is dropped. `qs -c osd ipc call osd popup` shows one for scripts.

## Tests

**Tests:** the suite `osd` (`tests/qml/osd/shell.qml`: every style centred at every size, what each shows, "Reduce motion", one card per change, a card at the end of the range; `brightness.qml`: the keys against a folder standing in for `/sys` and a `brightnessctl` stub).
