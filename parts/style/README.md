# Appearance

Reference for `parts/style/`. The fixed palette and `drift theme` (`theming/`); the rest of the core is in [DEVELOPING.md](../../docs/DEVELOPING.md).

One fixed neutral dark palette, nothing derived from the wallpaper.

## Settings

### The page

Each topic leads with one large sample, its choices in a list beside it (`DriftPicker.qml`; under it on a narrow page): pointing at a name shows it in the sample, a click picks it.

- **Font** and **Numbers and codes** (`FontSample.qml`): `fonts.js` finds the installed family for each offered name ("JetBrains Mono" is "JetBrainsMono Nerd Font") and keeps the font in use in the list, marked, also one that is not offered or not installed.
- **Style** (`MotionStage.qml`): a panel closes and opens once at full size and real speed, then rests; nothing plays by itself. The outline is where it lands. "Slow motion" plays it at a quarter of the speed.
- **Speed** is named steps (75, 100, 150, 200 %); another stored number (50 to 250, by hand 25 to 400) shows as a step of its own and stays until another is picked.
- **Panels** (`PanelStage.qml`): one panel drawn with the values every surface reads.

### Cursor, fonts and icons in the apps

GTK and Qt apps take Drift's cursor (Keyboard & Mouse), fonts (Appearance → Font, at 11 and 10 pt) and Papirus-Dark, the icons Drift's own units use:

- gsettings `org.gnome.desktop.interface` `cursor-theme`, `cursor-size`, `font-name`, `monospace-font-name`, `icon-theme` (GTK apps, the GTK file picker, Flatpaks through the settings portal);
- qt5ct and qt6ct: `icon_theme` in `[Appearance]`, `general` and `fixed` in `[Fonts]` (Qt takes the cursor from `XCURSOR_*`, which Keyboard & Mouse sets).

**Text size in apps** (`textSize`): Small / Normal / Large / Larger = 0.9 / 1.0 / 1.25 / 1.5 (`TEXT_SCALE` in `bin/drift_lib/theme.py`).

GTK gets it as `text-scaling-factor` (libadwaita and GTK 3 apps take it at once, Firefox follows GTK), Qt as the `[Fonts]` sizes times the factor (not `QT_SCALE_FACTOR`, which scales the whole app).

Chromium and Electron apps keep their own zoom.

Drift's own surfaces keep their own size settings: the scale is for apps.

`drift theme` writes them from the values the last `drift apply` used; after that `drift apply --reload` in the session hands them over when they change in Settings (`live` in `parts/style/apply.py` and `parts/input/apply.py`). A sandbox (`DRIFT_HOME`, the tests) only reports the gsettings it would set.

**No surface styles:** the surface styles of older versions (Quiet, Water pill, Notification card, Tile, and every surface's own `style`) went: every surface has one look. Water shows only where something fills up or runs out: the OSD's level, a popup's time left, the timer, a running meeting, the power menu's hold (`kit/qs/TimeFill.qml`, its wave rolling on a clock of its own while it shows, still with "Reduce motion"). The old keys (`surfaceStyle`, `settingsStyle`, `promptStyle`, `lockStyle` and the surfaces' `style`) are removed by `drift migrate` (`part.json` steps 3 to 13).

No water: hyprlock has none.

## Keys

**Screen zoom** lives in `hypr/drift/binds.lua`: Super + = / Super + - step Hyprland's `cursor:zoom_factor` by 1.25 (1 to 10, around the pointer), Super + 0 sets it back to 1;

`drift.zoom(step)` for a key of your own.

The factor is kept in `$XDG_RUNTIME_DIR/drift/zoom`, so a reload (Drift reloads after a settings change) keeps it and a new login starts at 1.

## Files and units

`theming/colors.json` is the palette: `colors` holds matugen's role names (the surfaces read these), `app_roles` the roles only apps use (GTK's success, the terminal's 16 colours).

Inside Drift the dark roles of `colors.json` are also the one fallback palette, `kit/qs/palette.js` (`tests/unit/palette.test.mjs` holds the two equal): a missing or partial `~/.config/drift/colors.json` leaves every surface, popout and bar widget in the same colours.

Surfaces and popouts read them through the `Colours` singleton, bar widgets through `look`, settings pages through `Ui` ([STANDARDS → Look](../../docs/STANDARDS.md#look)).

| Generated from `colors.json` | Written to | Picked up by |
|---|---|---|
| the palette itself | `~/.config/drift/colors.json` | every surface (live) |
| GTK 3 and GTK 4 colours | `~/.config/gtk-3.0/gtk.css`, `gtk-4.0/gtk.css` | GTK apps; also sets gsettings `prefer-dark` and `adw-gtk3-dark` |
| KDE colour scheme | `~/.local/share/color-schemes/Drift.colors` | qt5ct and qt6ct (`color_scheme_path` in their config) |
| Ghostty theme | `~/.config/ghostty/themes/drift` | Ghostty (`theme = drift`, added where no theme is set; another theme is left alone) |
| hyprtoolkit config | `~/.config/hypr/hyprtoolkit.conf` | Hyprland's own dialogs (hyprland-guiutils); fonts and rounding from `lock-style.conf` (below) |
| every role as `$drift_<role>` | `~/.config/drift/colors.conf` | the lock screen (`config/hyprlock.conf` sources it; its own lines for the roles it uses hold until it exists) |

`drift apply` writes Appearance's `lock-style.conf`: the fonts and corner rounding as hyprlang variables (`$drift_font`, `$drift_mono_font`, `$drift_rounding` for the lock screen's field, `$drift_rounding_large`/`_small` for Hyprland's dialogs: radius M and S times "Corner rounding").

hyprlock and hyprtoolkit source it each time they start.

The lock screen's motion is there too: `$drift_lock_in`/`_out` (tenths of a second, the style's fade times at the chosen speed) with their curves (a spring style takes its micro curve held under 1), `$drift_lock_micro` for the password field's own changes, and `$drift_lock_motion = false` with "Reduce motion"; `config/hyprlock.conf`'s `animations {}` block reads them (the block can't be in lock-style.conf: hyprtoolkit sources it and would not take it).

## Programs

`drift theme` generates every app file from it: `bin/drift_lib/theme.py` has one map per app from its keys to roles, so a role changed in `colors.json` changes every file that uses it, and `tests/unit/test_theme.py` compares each file role by role (a palette with a colour of its own per role: a key that shows another role's colour, or a colour that is no role's, fails).

`drift theme` writes the files and points the apps at them; a file that differs is kept in `~/.local/share/drift-backups/theme-<stamp>/` first (the last 10 runs; archives older versions of `drift migrate` wrote there, 10 of each kind). It then runs `drift apply`, so Hyprland's border and shadow colours (drift · Windows, `parts/hypr/apply.py`: `outline`, `outline_variant`, `shadow`) follow too.

## Decisions

Not written: Firefox, Brave and VS Code. They had colours only through the old shell;

Brave has no userChrome, Firefox needs a userChrome of the user's own, and an editor theme is the user's taste.

Brave follows the GTK dark preference.

Qt apps on the style `kvantum` ignore `Drift.colors`: use `style=Fusion` in qt6ct.
