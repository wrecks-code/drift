# Screen & Sleep

Reference for `parts/idle/` (settings id `driftIdle`), `config/hyprlock.conf` and `hypr/drift/lid.lua`. For a laptop that loses its Wi-Fi on suspend or sits on a dock, see [Known quirks](../../docs/GOTCHAS.md#known-quirks).

Idle is hypridle (`drift-idle.service`, `~/.config/drift/hypridle.conf` from `drift apply`): screens off and lock after 15 min, suspend after 60 min, lock before sleep by default.

## Settings

The page is "Screen & Sleep" under Settings → Devices.

Keys: `screenOffMinutes` (15), `lockMinutes` (15: the lock comes with the screens off; a machine from an older version keeps 0 through a `pin` step), `suspendMinutes` (60), 0 = never; `lockBeforeSuspend` (true: `before_sleep_cmd` locks and waits up to 3 s for hyprlock; it runs on logind's PrepareForSleep, so the idle timeout, the power menu's `systemctl suspend` and the lid all pass it); `lidClosed` (with an external monitor on): `nothing`, `screenOff`, `lock`, `suspend` (default), `hibernate` (also docked); `lidUndocked` (no external monitor on): `suspend` (default), `hibernate`, `lock` (lock and screen off), `nothing`.

`drift migrate` seeds `lidUndocked` from a `lidClosed` that is set (`screenOff` becomes `lock`; a `keep` step, so `lidClosed` stays), so an update never makes a laptop that kept its lid from suspending suspend in a bag.

The page has the timeouts as presets with "Never" (screens off, lock, suspend), "lock before suspend" (hidden while nothing suspends) and both lid settings as segments with what each does, with a note when one is not `suspend` and `drift-lid.service` is not enabled; it runs `drift apply --reload` after a change (`DriftApply` in `kit/`), so editing `settings.json` by hand is no longer needed.

The inhibitors that keep the screens on (videos, games, "Keep awake") are untouched.

### The lid

While the lid is closed, `lid.lua` asks again when a screen comes or goes: docking turns the internal screen off as `lidClosed` says; unplugging the last external screen turns it back on and does what `lidUndocked` says (a screen that was dark when it dropped off counts as still there, and a removal waits 3 s).

A `systemctl suspend` from the lid that logind refuses (a sleep inhibitor) locks, darkens the screen and says so in a notification.

hypridle's way back from screens off and from sleep (`on-resume`, `after_sleep_cmd`) runs `drift.screens_on()` from `lid.lua`: every screen on except the internal one a closed lid darkened (every screen when the module did not load).

A `lid-settings.lua` that does not load, while `lid-inhibit` exists, makes the lid lock.

### Lock screen look

Its colours are the fixed palette (checked by `tests/unit/test_theme.py`); font and corner rounding come from drift · Appearance through `~/.config/drift/lock-style.conf` (`parts/style/apply.py`, written by `drift apply`; the Style page runs it). The time is at the exact screen centre, in the time format of Region & Location, with the date under it in the language of dates (`Dates.text(…, "long")`'s shape: "Friday, 11. December" in German); `drift apply` writes both into `~/.config/drift/lock-text.conf` (`parts/idle/apply.py`, which reads `driftRegion.timeFormat`, `driftRegion.dateLanguage` and `driftInput.kbLayout` through `READS`; the Region & Location and Keyboard & Mouse pages run the apply).

24 h with a leading zero is hyprlock's own `$TIME`; the other formats and the date are `date` in a `cmd[]` label (`LC_TIME=C` for English words and AM/PM, the system's language otherwise).

The password field shows the keyboard layout (`$LAYOUT`) when Keyboard & Mouse has more than one, takes the tertiary colour while Caps Lock is on and says "Caps Lock is on" under it (read from the keyboards' LEDs, `/sys/class/leds/*::capslock`); a laptop shows its battery level at the bottom. With a fingerprint enrolled in fprintd, a touch unlocks too.

### On battery and the dim step

**On battery and the dim step**. `batteryTimes` (false) turns on a second set, `batteryScreenOffMinutes` (5), `batteryLockMinutes` (5), `batterySuspendMinutes` (0: a laptop whose Wi-Fi does not survive suspend must not get it by switching the set on); the page shows the switch and the "On battery" card only where UPower lists a laptop battery.

hypridle has no condition of its own, so with the set on every listener of both sets is written and each command first asks whether the machine runs on battery (`ON_BATTERY`: a supply in `/sys/class/power_supply` says `Discharging`, what UPower reads too; no process, no D-Bus): the mains times act only on mains, the battery times only on battery, so unplugging needs no restart. A timeout that already passed on the other power source does not fire again until the next idle. `dimSeconds` (0, Off / 15 / 30 / 60 s) dims the backlight to 30% (`brightnessctl -s`) that long before the screens go off and restores it on any input; a mark `$XDG_RUNTIME_DIR/drift-dimmed` says this dim saved the brightness, so a resume after a timeout whose test said no never restores an older saved value.

## Keys

Three quick failures in a row and it gives up; Super+Alt+L is bound at the lock screen too and tries again.

## Files and units

`drift apply` writes `~/.config/drift/hypridle.conf` (one listener per timeout that is not 0; `drift-idle.service` runs hypridle with it), `lid-settings.lua` (read by `hypr/drift/lid.lua`) and, while `lidClosed` or `lidUndocked` is not `suspend` (hibernate included), `lid-inhibit`: `drift-lid.service` starts only while that file exists and a Drift session runs (it is `WantedBy=` and `PartOf=drift-session.target`: in GNOME, at the login screen and in the second or so between login and Hyprland's autostart logind acts on the lid itself) and holds logind's `handle-lid-switch` inhibitor (`systemd-inhibit --what=handle-lid-switch --mode=block`, as GNOME's gsd-power), so logind leaves the lid to Drift even when a dock's screens drop off while dark.

`drift apply` starts or stops it on every run (no --reload needed); a broken `settings.json` or a bad lid value never stops it ([Hyprland config](../../docs/HYPRLAND.md#hyprland-config)).

`drift doctor` checks hyprlock is installed, hypridle starts it with that file and `lock-style.conf` is current.

## Programs

It honours Wayland idle inhibitors (games, video players), D-Bus ScreenSaver inhibits (browsers) and `systemd-inhibit --what=idle`, which is what Quick Settings' "Keep awake" tile holds.

Lock is `bin/drift-lock` (Super+Alt+L, Lock in the power menu, the launcher and Quick Settings, the lid's "lock"): while `drift-idle` runs it asks logind (`loginctl lock-session`) and hypridle's `lock_cmd` starts hyprlock (`config/hyprlock.conf`, linked to `~/.config/drift/`); with Screen & Sleep off, `drift-idle` stopped or failed, or no lock screen 3 s after asking, it starts hyprlock itself, so locking never depends on the idle part.

Either way hyprlock runs under `drift-lock --hold`, in a scope of its own (`drift-lock.scope`, so restarting `drift-idle` does not end it): when hyprlock ends without unlocking (a crash, a GPU reset, `pkill -9 hyprlock`) it starts it again, and `misc:allow_session_lock_restore` (`hypr/drift/look.lua`) lets Hyprland take the new one, so the screen comes back to a password field instead of "locker crashed".

## Tests

Tested by `tests/unit/test_drift_lock.py` against stand-ins.

Tests: `tests/unit/test_idle_battery.py` (both power sources against a faked supply, the dim mark).
