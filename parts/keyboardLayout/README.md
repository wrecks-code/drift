# Keyboard Layout

Reference for `parts/keyboardLayout/`.

The bar widget that shows the active layout code ("de", "us"). It has no settings, service or files of its own (`defaults.js` is empty): which layouts exist and the key that switches them are [parts/input](../input/README.md)'s, and a right click on the pill opens that page (`settingsPage` `driftInput` in `part.json`; its own page, `Settings.qml`, only links there).

- **Pill:** the code of the active layout, shown only while more than one layout is set; with one it is gone (`DriftReveal`, `shown: code !== ""`). In the default right-hand layout of the bar, before Quick Settings (`parts/bar/defaults.js`).
- **Click:** `hyprctl switchxkblayout all next`, the same as the switch key. There is no popout, which is why `part.json` lists `exceptions` for `popout` and `activate`.

## Files and units

- **State:** `layout.js` (`read`, `label`) takes the keyboards from Hyprland's device list through `HyprQuery` (`what: ["devices"]`): the keyboard marked `main`, else the first, with `layout`, `variant` and `active_layout_index`. A layout used twice (`us` and `us(intl)`) keeps its variant in the code. The list is read again on Hyprland's `activelayout` and `configreloaded` events; no polling.

## Tests

**Tests:** `tests/unit/keyboardlayout.test.mjs` (`layout.js`); `tests/qml/bar/shell.qml` (no pill with one layout, the code with two, the click, the right click); `tests/unit/test_launch_scope.py` holds the widget to running only `hyprctl`.
