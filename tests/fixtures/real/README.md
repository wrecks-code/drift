# Real-shaped fixtures

Made up, but in the shape real machines have: what broke layouts that tidy demo content never did.

- `monitors-0.json`, `monitors-1.json`, `monitors-3.json`: `hyprctl monitors -j`. Long descriptions with a serial (the laptop panel without one, as real panels report it), two monitors of one model, out of order, scale 1.5.
- `monitors-gone.json`: a monitor stored in settings.json (workspace blocks) that is not connected now.
- `hyprctl`: a stand-in that answers from them (`DRIFT_FIXTURE_MONITORS` picks the file).
- `window-titles.json`: 300 characters, umlauts, Arabic, Hebrew, CJK, emoji, empty, markup.
- `apps.json`: a 60-character name, entries without an icon or with a missing one.
- `notifications.json`: none, one, 40 from one app, a body with line breaks and a link, no summary, three long action labels.

A settings.json with a stored value that is not the default for every part is made from the parts' defaults when the test starts (`real_settings()` in `bin/drift_lib/testing.py`).

A new suite that draws content uses these, not its own tidy copy. Who reads them: `settingslayout`
(monitors-3, monitors-gone), `popoutlayout` and `surfacelayout` (window titles, apps, notifications, monitors-0, -1, -3), the notification
popups (notifications), the switcher (window titles), the launcher (apps).
