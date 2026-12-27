# Wallpaper

Reference for `parts/wallpaper/`.

A tool, not a surface: `bin/drift-wallpaper` (Python, standard library and `drift_lib`, installed as `~/.local/bin/drift-wallpaper`) runs as `drift-wallpaper.service`, optional. It starts `awww-daemon`, shows the picture and rotates it. Off means no wallpaper; the picture stays as it is.

## Settings

The settings (`driftWallpaper`) are fit, transition, rotation, shuffle, subfolders, folder, "One per monitor" and the source (folder or Wallhaven, its search terms and "More like the ones I kept", the keep folder, how many shown pictures stay). The script reads them through `drift_lib.settings.conf` with the defaults of `defaults.js`, so no default is written twice.

**Online source:** with Source "Wallhaven" the rotation, "Next picture" and `drift-wallpaper next` take new pictures from `parts/wallpaper/drift-wallpaper-source` (Python, standard library) instead of a folder.

New search terms or the switch "More like the ones I kept" drop the pool and fetch again. "Keep this one" (`drift-wallpaper keep`) copies the common picture into `keepFolder` under its own name and never replaces a file there; a source's picture keeps its id in that name (`wallhaven-<id>.jpg`), which is how the source knows what was kept, for as long as the file is there (pictures kept another way have none and don't count). Back on Source "Folder" with no folder set, a cached picture's folder is not used: the rotation goes on in `keepFolder`.

The search terms are Wallhaven's syntax as typed (`mountain +lake -people`; the `style` of older versions became them, `drift migrate`: `landscapes` → `landscape` …).

**More like the ones I kept** (`moreLikeKept`, on): every other search is for one tag (`id:<tag>`) of one kept picture, the others for the search terms, and while both take turns each search gives 6 pictures, so both reach the pool; a kept picture's tags are asked for once (`/api/v1/w/<id>`, remembered in `state.json`). Keeping a picture drops the pool, so the next ones are of its kind (its tags first).

## Files and units

**Where things are:** the picture itself is not a setting: it is `wallpaperPath` in `~/.local/state/drift/session.json` (with `includedTransitions` and, per monitor, `monitorWallpapers`), written by the settings page through `DriftSession` and by `drift-wallpaper next`.

Each read-modify-write of `session.json` takes the same lock as `settings.json` writers (`drift_lock` in `bin/drift_lib/settings.py`) and renames atomically.

It only fills and prunes `~/.cache/drift/wallpapers/<source>/`: `pool/` holds 5 pictures not shown yet, `shown/` the ones shown (the newest `shownLimit` kept, never one `session.json` names), `state.json` what the pool was fetched for, the search results not downloaded yet and the ids already taken (no picture comes twice).

**Used by:** [Overview](../overview/README.md) shows each monitor's picture on its cards; [Desktop](../desktop/README.md) runs `next` and `keep` from its right-click menu.

## Programs

Needs `awww`; the online source needs nothing more.

**What the loop does:** it waits (inotify through ctypes, at most a minute) for a change in the state or settings folder, the next rotation, or a Hyprland `monitoradded` event. A monitor goes by its Hyprland description (the key the page stores, `kit/qs/monitors.js`); with "One per monitor" one with its own picture shows that, every other the common one, which the rotation changes. An output that appears later (a dock, MST) or went black after DPMS gets its picture without a transition, and the script logs one line each time it repairs one.

`drift doctor` warns about outputs without a picture.

The loop runs `drift-wallpaper-source fill` in the background at every wake (one at a time, under a lock in the cache folder; it does nothing while the pool is full); `next` moves the oldest pool picture to `shown/` and the script writes its path to `session.json` as for a folder, so Night Light, the Overview and "One per monitor" see an ordinary file.

Wallhaven (`https://wallhaven.cc/api/v1/search`, no key): `purity=100` (safe for work) always, `ratios=landscape`, `sorting=random`, `atleast=` the largest enabled monitor (its long side first), category General only (photos and art; Anime and People are left out, and there is no choice for it on the page).

The user agent is Drift's ([docs/NETWORK.md](../../docs/NETWORK.md)), nothing else is sent. Without network `fill` logs one line (`wallpaper source: … failed`) and `next` goes round `shown/`, never the current picture twice in a row. A second source is a class with `name`, `params(conf)` and `search(params, screen)` in `SOURCES`, plus its option on the page's Source row; the pool and the cache stay as they are.

## Tests

**Tests:** `tests/unit/test_wallpaper_source.py` (a stand-in Wallhaven on a local port: `DRIFT_WALLHAVEN_URL`, `XDG_CACHE_HOME`, `HYPRCTL`), `tests/unit/test_wallpaper.py` (a stand-in `awww`, a Unix socket for Hyprland's events; `AWWW`, `HYPRCTL`, `DRIFT_WALLPAPER_SESSION`, `DRIFT_WALLPAPER_SETTINGS` and `DRIFT_WALLPAPER_SETTLE` are for it), `tests/unit/test_doctor_wallpaper.py`; `settingsapp` runs the page with a folder of two pictures.

## Decisions

A new version of the script on disk ends the service with exit 75, which the unit restarts on (`RestartForceExitStatus=75`), since the program keeps running the code it read and an update does not restart this unit.

Wallhaven's own `like:<id>` would be the obvious search, but it answers a program with a browser check (403), so tags it is. One search returns 24 pictures, which fill the pool several times; searches are at least 3 s apart (Wallhaven allows 45 a minute), and after a failed one `fill` waits 5 minutes (a `next` on an empty pool tries once at once).
