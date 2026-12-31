# Keyboard & Mouse

Reference for `parts/input/`.

How Hyprland takes input, and the cursor: keyboard layouts and the key that switches them, the Compose key, Caps Lock as Ctrl or Escape, key repeat, focus follows mouse, mouse and touchpad speed and scroll speed, left-handed, middle click with both buttons, acceleration profile, natural scroll, tap to click, disable while typing, two-finger right click, the monitor of a touchscreen or pen tablet, cursor theme and size.

## Settings

- Empty `kbLayout` means the system's layout: `system_layout()` reads `localectl status` (X11 Layout and Variant, `us` when none). The switch key (`SWITCH`) is written only with more than one layout; Compose is `COMPOSE`; Caps Lock as Ctrl (`ctrl:nocaps`) or Escape (`caps:escape`) is `CAPS` (`capsLock`), left out while Compose sits on Caps Lock (the page hides the row then); both are under Advanced. "Try it here" under the repeat sliders is a field to feel them in; nothing keeps what is typed.
- `leftHanded` (`input:left_handed`), `mouseScrollPercent` and `touchpadScrollPercent` (`input:scroll_factor`, `input:touchpad:scroll_factor`, presets 50/100/150/200 %), `disableWhileTyping`, `twoFingerRightClick` (`clickfinger_behavior`) and `middleClickEmulation` (`input:touchpad:middle_button_emulation`: Hyprland has the option only under `touchpad`, and libinput applies it to every pointer that offers middle-button emulation, the mouse too; under Advanced). Each default is Hyprland's own, so none is written until changed. The touchpad rows show only with a touchpad.
- `touchOutputs`, a list of `{ device, monitor }`: a touchscreen or pen tablet (Hyprland's device name) tied to one monitor (by description). The returned table carries `devices = { { name, output = "desc:…" } }` and `look.lua` calls `hl.device` for each, so the next reload moves it. The card "Touch and pen" shows when Hyprland lists such a device (`hyprctl devices`: `touch`, and `tablets` with a name) or one is stored; a stored device that is not connected stays as "(not connected)". "All monitors" removes the entry. Not tried with a real touchscreen or tablet yet.
- `wrapPointer` (off by default, its row shows with more than one monitor): the pointer that leaves the monitors on the left comes back on the right at the same height, and the other way round. `PointerWrap.qml`, run by the bar, has a 1 px strip on each outer edge and asks Hyprland to move the pointer when it enters one; `wrap.js` says which monitors have one and where it lands. Not while a button is held, not on a monitor with a fullscreen window, not with monitors only above each other.
- `migrations` move the keyboard, focus, scroll, tap and cursor keys here from `driftHypr`, and pin `kbLayout` to `de` for stores from before the system's layout became the default.

## Files and units

No service and no helper; Hyprland cannot read `settings.json`, so the page runs `drift apply --reload` after every change.

The module and generated files are described in [HYPRLAND.md → Hyprland config](../../docs/HYPRLAND.md#hyprland-config); this part's share is below.

**Files**
- `apply.py` writes `~/.config/drift/input-settings.lua` (`FILE`): `hl.config{ input = … }`, `hl.env` for the cursor, and a returned table with `touchpad_sensitivity`. Hyprland takes the touchpad speed only per device, so `hypr/drift/look.lua` finds the touchpads in `/proc/bus/input/devices` and calls `hl.device` for each. The header names the page from `part.json`.
- A value at Hyprland's own default is left out (`HYPRLAND`), so the file grows only with what was changed. `LIMITS` holds ranges and XKB-name patterns; a value outside keeps the last applied one.

**Page helpers.** `xkb.js` parses XKB's `/usr/share/X11/xkb/rules/evdev.lst` into the layout list and lists cursor themes. `cursor_preview.py` draws the arrow and the pointing hand of each theme as PNG from its xcursor files, cached in `~/.cache/drift/cursors`. The themes are picture tiles named after their folders, spaces for dashes. A theme's mirrored copy ("…-Right") has no tile of its own: the tile stores it while "Left-handed" is on, and that switch changes the stored one along (`cursorTiles`, `cursorFor`).

**Who uses it.** [parts/keyboardLayout](../keyboardLayout/README.md) shows the active layout and opens this page. `parts/idle/apply.py` hands `driftInput.kbLayout` to the lock screen (`READS`). Settings → Workspaces reads `followMouse`; Keys and Workspaces link here. `bin/drift_lib/hypr.py` names each Hyprland option and the setting behind it.

## Programs

- The cursor is set twice: `XCURSOR_*` for apps, `HYPRCURSOR_*` for Hyprland. `live` adds `hyprctl setcursor` and gsettings for GTK, the GTK file picker and Flatpaks (`desktop()` in `bin/drift_lib/theme.py`). `drift theme` reads the applied cursor from here (`theme.py`). `drift doctor` warns about a theme that is not installed (`theme_missing`).

## Tests

**Tests:** `tests/unit/input.test.mjs` (`xkb.js`), `tests/unit/wrap.test.mjs` (`wrap.js`), `tests/unit/test_cursor.py`, `tests/unit/test_cursor_preview.py`, `tests/unit/test_hypr.py` (generated file, limits, defaults, fallback), `tests/unit/test_theme.py`.
