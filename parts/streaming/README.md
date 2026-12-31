# Game Streaming

Reference for `parts/streaming/` (settings id `driftStreaming`).

Sunshine streams this computer to a Moonlight client: the picture, the sound, and the client's mouse, keyboard and pad. Drift starts and stops it and looks after the screen while a client is connected; pairing and Sunshine's own settings stay in its web UI (`https://localhost:47990`).

## Settings

`enabled` (false): only a machine that streams needs it. While off, `drift apply` removes `~/.config/drift/streaming-on` and stops `drift-streaming.service`, whose `ConditionPathExists` on that file keeps it from starting at login too; the Quick Settings tile hides.

- **While a client is connected:** `profile` (""): a display profile of these monitors ([Displays](../displays/README.md)) put into effect with `drift-displays use <name>`, which shows it without choosing it (chosen.json stays) and without the 10 s countdown, and keeps what the monitors showed before in its runtime folder (`used.json`); "" leaves the monitors as they are. Keep the streamed monitor on in that profile. `darkScreen` (true): the laptop backlight (the first of firmware, platform, raw in `/sys/class/backlight`) goes to 0 through logind's `SetBrightness` (no `video` group needed; `brightnessctl` if logind refuses). The panel keeps drawing, so the capture goes on.

## Files and units

Switched on, the unit runs `drift-streaming` (this folder, linked as `~/.local/bin/drift-streaming`):

- **Sunshine's unit** is `sunshine.service` (Arch) or `app-dev.lizardbyte.app.Sunshine.service` (the `.deb`), the first systemd knows. Drift never enables it: the tile **Game streaming** (Settings → Quick Settings → Tiles, off by default) runs `drift-streaming toggle`, which starts or stops it and pokes the service (`SIGUSR1`) to look at once. A start from elsewhere (a script, `systemctl --user start`) is seen within 10 s, or at once when Sunshine writes its log.
- **Clients** are only in Sunshine's log (`log_path` in `~/.config/sunshine/sunshine.conf`, else `sunshine.log` there): `CLIENT CONNECTED` and `CLIENT DISCONNECTED`, the second also when a client times out (a PC gone to sleep). Then Sunshine runs no "undo" of its own `prep-cmd`, so a screen it darkened stays dark; this is why Drift reads the log instead. The service reads it as it grows (one stat a second, no process; a new file at Sunshine's start is read from its start) and, while Sunshine runs, checks its main pid in `/proc`.
- **Idle** is held off while Sunshine runs (`systemd-inhibit --what=idle`, as "Keep awake" does): a client's pad is no activity for hypridle, and a screen switched off has no picture to stream.
- **The way back**, when the last client leaves or times out, Sunshine stops, or the service stops: `drift-displays unuse` (each monitor as it was before, even one without a saved rule; when other monitors are there by then, their chosen profile, as `apply`) and the backlight value from before, if it is still 0. What to undo is in `~/.local/state/drift/streaming/restore.json` before anything changes, so a crash or a new login still finds it.
- **Status** for the tile and the page: `$XDG_RUNTIME_DIR/drift/streaming/status.json`, `{"sunshine": "missing" | "stopped" | "starting" | "running", "clients": n}`, removed when the service stops. The tile shows Off, Starting, "On, waiting" and "Client connected".

## Programs

`sunshine` is in `deps.json`, needed only while the part is on (`needsWhen`); on Ubuntu `drift deps` prints the recipe for the release `.deb`.

## Tests

Tests: `tests/unit/test_streaming.py` (a stub `systemctl`, a fake Sunshine log a client connects to, leaves and times out from, a stub `drift-displays` and `busctl`, a fake backlight), `test_displays.py` for `drift-displays use`.

## Decisions

The privacy indicator needs nothing from this part: Sunshine's capture is a Hyprland monitor capture, which [privacyIndicator](../privacyIndicator/README.md) counts as a shared screen (kept repainting while the picture stands still). With the backlight off the monitor still draws, so the pill stays while the client watches.
