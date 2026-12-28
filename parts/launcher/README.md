# Launcher

Reference for `parts/launcher/` and `surfaces/launcher/`.

The search pill on a bare Super tap (`drift-launcher.service`, `qs -c launcher`, optional). [Empty Workspace](../landing/README.md) (Landing) runs inside this surface.

## Settings

**Settings** (what the page's rows leave out):

- `newWorkspace` (on): the monitor switches to the next empty workspace and the app opens there (`drift.launch_workspace` in `hypr/drift/workspaces.lua`: the monitor's block with monitors listed on Workspaces, else the first free id above the current one). Ctrl+Enter or Ctrl+click opens it on the current one instead; with the setting off it is the other way round. On Landing the app always opens where you are.
- `showDock` (on): while the launcher is open the dock slides up on that monitor, above the darkening; an app clicked there starts and the launcher closes.
- `webEngine`: where a search with no other answer goes. `webEngineUrl` (Own address): `%s` marks where the query goes, like `https://search.example.org/?q=%s`; without it, Google is used.
- `webKeys` (Web search keys): a short key in front of the search picks a site instead, `yt cats` YouTube. Built in are g, yt, w, aur, aw, gh and pdb (`KEYS` in `web.js`); own ones are `{key, name, url}`, the address http or https with `%s`, and win over a built-in one with the same letters. An entry that breaks the rules (a hand edit) is skipped.
- `files`: from three typed letters on (plocate). `recent`: Up and Down in the empty search field step through them.
- `calculator`: a sum like `17*23` shows its result first, Enter copies it. Start with `=` for anything else; units and currencies (`5 km in miles`) need `qalc`.
- `emojiSearch`: start with `:` and a name (`:thumbs`, `:arrow`). Enter pastes it into the window you came from; on Landing it is only copied.
- `favoritesStyle`: a row of the most started apps while the search field is empty, Left and Right pick one; `favoritesTiles` puts each on a tile; in the field (`inside`) at most 5 fit.

## Keys

`hypr/drift/binds.lua` binds the tap (Super press resets a flag, the release opens it unless a combination cancelled it); another key goes through Settings → Keys. The tap fires `driftlauncher:tap-<monitor>`, another key `driftlauncher:toggle-<monitor>`, for the monitor under the pointer, the dock's click `driftlauncher:close`.

Keys follow [the key table](../../docs/STANDARDS.md#behaviour).

## Files and units

**Files:** usage counts, Recent and launch times are in `~/.local/state/drift/launcher/` (`usage.json`, `recent.json`, `launches.json`); `seed.json` is read only, written once by `drift migrate`. New counts wait until the launcher is gone so the most-used row does not re-sort while it fades. The result list keeps clear of the dock's window (`parts/dock/geometry.js`), so it reads the dock's settings too.

**Unit:** `bo_reuse=0`; a `memory-thp.conf` drop-in; 600 open, type and close rounds stayed flat, see [MEMORY.md](../../docs/MEMORY.md). The state object is the shared `SurfaceState`.

## Programs

IPC `qs -c launcher ipc call launcher toggle|open|close|reload|landingState|landingPull`.

**What it finds** (`Search.qml`): apps, open windows, Drift's settings pages (`drift settings <store>`) and the rows on them through the settings app's own index (`parts/settings`: `search.js`, `SearchIndex.qml`; `drift settings <store> <row>`), power actions, files, web searches (`parts/launcher/web.js`), the calculator (`calc.js`: plain arithmetic in JS, units and currencies through `qalc`, which never gets an expression naming a program or file), and emoji and symbols after `:` (`emoji.js`). Files come from `plocate` per user folder (`files.js`). Right at the end of a query opens an app's own actions.

Everything starts through `Launch.app`; emoji and clipboard picks type with `wtype` and `wl-clipboard`.

## Tests

**Tests:** the suite `launcher` (`tests/qml/launcher/windows.qml`: three monitors, real keys, a stand-in Hyprland), `tests/unit/launcher.test.mjs` (calculator, emoji, paste, web search and its keys), `landing.test.mjs`, `tests/unit/test_launcher_settings.py`.
