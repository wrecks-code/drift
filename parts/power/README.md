# Power Menu

Reference for `parts/power/` and `surfaces/power/`.

(`surfaces/power/`, actions in `kit/qs/power.js`).

## Settings

**Limit charging** (Battery card here and on Quick Settings' power page): UPower's charge threshold (UPower 1.90+), so no root and no sysfs file of Drift's own. `kit/services/Power.qml` probes every battery with `busctl` (`ChargeThresholdSupported`, `ChargeThresholdEnabled`, `ChargeEndThreshold`) and switches with `EnableChargeThreshold` (polkit asks where the machine's rules want it). The switch shows only where a battery supports it; UPower keeps it across restarts. A battery whose firmware sets the level itself (Lenovo's conservation mode, `ChargeEndThreshold` 0) stops at about 80 %. Plugged in and held there, the battery line says "limited" (`power.js batteryLine`).

**Time left**: UPower's estimate for all batteries (its display device's `TimeToEmpty` / `TimeToFull`) follows the battery line: "64% · on battery · 2 h 10 min left", "77% · charging · full in 40 min" (`power.js timeLeft`, the kit's duration words). While UPower can't tell yet (0) the line has none. Quick Settings' power page shows it on the Limit charging row, or on a Battery row where there is no charge limit.

**At critical battery**.

`batteryCriticalAction` (`off`, `suspend`, `hibernate`; default `off`): `BatteryAlerts.qml` sends the critical warning as before, saying what follows, and a minute later (`CRITICAL_GRACE_MS`) runs `systemctl suspend` or `hibernate` if the battery is still at or below the critical line, not charging and not plugged in (`power.js stillCritical`). Plugging in during that minute stops it. Hibernate needs a resume swap.

**The hold:** the held row fills with the notifications' water (`kit/qs/ProgressWater.qml`); its wave rolls on its own clock while the water shows and stands still with "Reduce motion". There is no style to pick. The action list, "Still open" and "… anyway?" fade into each other on the motion style, the panel's height follows on the move token (at once with "Reduce motion"), and all three views use `Sizes.panelPad`.

## Keys

While `drift-power` runs it holds logind's `handle-power-key` inhibitor (`systemd-inhibit --what=handle-power-key --mode=block`, a `Process` of the menu, so it ends with the unit, a reload takes it again, and GNOME or a stopped menu leaves the key to logind), and `hypr/drift/binds.lua` binds `XF86PowerOff` to the menu under the pointer: a short press opens it, held for seconds the firmware cuts the power.

At the lock screen the key does nothing (the bind has no `locked`; the menu can't show above hyprlock).

**Keys in the menu**: Super+X opens it; the arrows or Tab select, Enter or the letter on the row runs it, Escape closes. "Hold to confirm" is how long the key or mouse button stays down before an action runs; a short tap never runs one, Lock runs at once. Lock shows only while hyprlock is installed.

## Programs

Every action's command is run by the menu and its answer read: a non-zero exit becomes a notification in plain words (`failure()`: the inhibitors logind names, "not allowed" for a polkit refusal, else the command's first line).

Log out (`closeFirst`) first sends every window (`hyprctl -j clients`) the close request of its close button, looks every 0.5 s and ends Hyprland (its exit hook runs `drift-session stop`) as soon as none is left; after 5 s the menu comes back on its monitor with what is still open: "Wait" (W) lets the menu go so the apps can ask about unsaved work and logs out once they are gone, giving up after a minute with a notification; "Log out anyway" (X) ends it with them open; Escape cancels.

Reboot and power off close nothing first: systemd stops the apps.

On opening, the menu asks logind for its inhibitors (`busctl … ListInhibitors`, `INHIBITORS` in `power.js`): a row whose action a lock in `block` mode holds back (shutdown for reboot and power off, sleep for suspend; never Drift's own, never a `delay` lock) says "Blocked by …" under its label, and held to the end it asks once "… anyway?" (A, or the button) before it runs with `--check-inhibitors=no`; logind then asks for the password where its policy wants one.

## Tests

`drift test power` runs all of it against stand-ins (`tests/qml/power/stub`: windows as files, one that refuses to close, a failing `systemctl`), `tests/unit/power.test.mjs` the wording.

`drift test powerprofiles` runs it against the fake UPower; the real stop is a live check.

Tests: `tests/unit/batterytime.test.mjs`.

Tests: `tests/unit/batterycritical.test.mjs`; the real action at a dying battery is a live check.
