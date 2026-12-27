# Drift

Read `docs/STANDARDS.md` and `docs/DEVELOPING.md` (an index: open the page for your topic, and the part's own `parts/<id>/README.md`) before writing code, `docs/PROCESS.md` for the target picture and how work runs; open work is in GitHub issues (`gh issue list`). All UI text is English.

Never edit the checkout the desktop runs from (`drift version` names it): work in a worktree or a clone of its own.

Working for somebody without write access to the repository: one branch, one pull request, [CONTRIBUTING.md](CONTRIBUTING.md). Working for a maintainer who says what to change ("fix X", "this looks wrong"): choose the lane yourself and say which in one line. Small (one part or one surface, a few lines): the fast lane, now: no issue, no pull request, straight to `main` through the push gate; several of them in one session share one worktree and one push. Anything else: file the issue, give its link and stop, unless they say to do it now. What is not for the fast lane: [docs/PROCESS.md → Fast lane](docs/PROCESS.md#fast-lane-a-small-fix).

## Adding a widget

A widget that only one machine needs is a drop-in folder, not a part of this repo: [docs/WIDGETS.md](docs/WIDGETS.md). For a widget every machine gets:

1. `drift new widget <Name> "<what it shows>"`: a part folder `parts/<id>/` (part.json, defaults.js, Settings.qml, Widget.qml).
2. The pill goes into `Widget.qml` with the widget contract ([docs/WIDGETS.md](docs/WIDGETS.md#widgetqml)), data and drawing into the part's own files (no `qs.*` imports there); the settings page into `Settings.qml` with the kit rows.
3. `drift test`, then commit on a branch and push; it is merged and checked on the desktop.

Pushing runs a fast gate: lint and the suites of what the branch changes since `origin/main`. The full suite runs on `main` after the merge (`drift test --fresh`, before `drift update`). For a risky change (`kit/`, `systemd/`, `session/`, `hypr/`, install, update or migrate code) push with `DRIFT_FULL_GATE=1` in front: [docs/PROCESS.md → Two lanes](docs/PROCESS.md#two-lanes).

Everything here is public. Nothing private and nothing of an employer's goes into this repo or its issues: no calendar data, addresses, account names, host names, serials, tokens or internal URLs. Such values are settings on the machine; tests use made-up ones. For code, a picture or a sound from another project, check the licence before copying it and give it a line in [NOTICE.md](NOTICE.md).
