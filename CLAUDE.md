# Drift

Read `docs/STANDARDS.md` and `docs/DEVELOPING.md` (an index: open the page for your topic, and the part's own `parts/<id>/README.md`) before writing code, `docs/PROCESS.md` for the target picture and how work runs; open work is in GitHub issues (`gh issue list`). All UI text is English.

Never edit the checkout the desktop runs from (`drift version` names it): work in a worktree or a clone of its own.

Working for a maintainer: say it, see it, done, whatever the size. Change it in a worktree, `bin/drift show` puts it on the desktop (`--back` takes it away), commit, `git push origin HEAD:main`, `bin/drift show` again. No issue, no pull request, no full `drift test`. Only session start, lock screen, install, update, migrations and `hypr/` run their tests first (the push does it): [docs/PROCESS.md → Two lanes](docs/PROCESS.md#two-lanes). Without write access: one branch, one pull request, [CONTRIBUTING.md](CONTRIBUTING.md).

## Adding a widget

A widget that only one machine needs is a drop-in folder, not a part of this repo: [docs/WIDGETS.md](docs/WIDGETS.md). For a widget every machine gets:

1. `drift new widget <Name> "<what it shows>"`: a part folder `parts/<id>/` (part.json, defaults.js, Settings.qml, Widget.qml).
2. The pill goes into `Widget.qml` with the widget contract ([docs/WIDGETS.md](docs/WIDGETS.md#widgetqml)), data and drawing into the part's own files (no `qs.*` imports there); the settings page into `Settings.qml` with the kit rows.
3. `bin/drift show`, look at it, commit, push.

The push runs lint and the quick tests, 30 seconds at most. Everything else runs once a day on `main` in the background; a red run is fixed by the next session and holds up nobody.

Everything here is public. Nothing private and nothing of an employer's goes into this repo or its issues: no calendar data, addresses, account names, host names, serials, tokens or internal URLs. Such values are settings on the machine; tests use made-up ones. For code, a picture or a sound from another project, check the licence before copying it and give it a line in [NOTICE.md](NOTICE.md).
