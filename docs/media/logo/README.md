# Drift logo

The Horizon mark: a porthole ring with water inside, its surface one slow wave. Drawn on a 48 grid,
strokes 5 with round caps; the wordmark "drift" uses the same strokes.

| File | Use |
|---|---|
| `drift.svg` | the app icon: the round mark alone, light `#e2e2e2` on a solid `#131313` disc (no transparency, so the dock's outline on the focused app wraps a plain circle) (icon themes, .desktop entries) |
| `drift-mark.svg` | the mark alone, one colour (`currentColor`, `#131313` when used as an image) |
| `drift-logo.svg` | mark and wordmark, one colour (`currentColor`) |
| `drift-logo-on-dark.svg`, `drift-logo-on-light.svg` | mark and wordmark in fixed colours for dark and light backgrounds (README) |
| `png/drift-<size>.png` | the app icon at 16, 24, 32, 48, 64, 128, 256 and 512 px |
| `png/drift-logo-on-<dark\|light>.png` | the logo at 624 × 192 px |

Colours are the palette's: `#e2e2e2` (on_surface) on dark, `#1b1b1b` on light, `#131313` (surface)
for the icon's outline.

## Where Drift shows it

- `drift install` links `drift.svg` into `~/.local/share/icons/hicolor/scalable/apps/` (the core part) and
  `drift-settings.desktop` into `~/.local/share/applications/` (the Settings part): the settings window
  (app id `drift-settings`) shows the icon in the dock, launcher and window switcher. `drift doctor`
  checks that the icon theme finds this icon first.
- Drift's own notifications (the daily test run, a part that failed) carry the icon `drift`.
- The settings app draws the logo itself (`DriftLogo`, kit/qs, in the theme's text colour): the sidebar's
  heading and the Version row on the Updates page.
- Not shown: the login screen (GDM and tuigreet list sessions by name, without icons) and the lock
  screen. The bar has no start button.
