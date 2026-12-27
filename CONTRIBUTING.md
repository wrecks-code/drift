# Contributing

Bug reports, ideas and changes are welcome. English or German, both are fine; what goes into the repository is English.

## Before you start

- **A small fix** (a typo, one wrong value): open a pull request right away.
- **Anything else:** open an issue first and wait for an answer. Drift is one product with one look, and not every good idea fits it. An early no is better than a finished pull request that stays open.
- **A widget only you need** is a folder on your machine and no change here: [docs/WIDGETS.md](docs/WIDGETS.md).

## Setting up

```sh
git clone https://github.com/<you>/drift.git ~/src/drift
cd ~/src/drift
git config core.hooksPath hooks
bin/drift deps           # names what is missing; the tests need the group "test" (sway, lua, node …)
bin/drift test unit      # one suite
bin/drift lint           # seconds
bin/drift test           # everything, offscreen, a few minutes
```

The tests run in a home of their own and on a compositor without a screen: nothing shows on your desktop and none of your settings change.

If Drift is your desktop too, keep that checkout apart from the one you work in: its files are what runs.

## What a change needs

- It follows [docs/STANDARDS.md](docs/STANDARDS.md). `drift lint` holds most of it, and its messages say what to use instead.
- A test that fails without it, where a test can tell. [docs/TESTING.md](docs/TESTING.md) says how a suite is written.
- The part's `README.md` says what changed, when it said the old thing.
- `drift docs` after a change to a command, a key or a `part.json` (it writes the generated tables).
- One topic per pull request. The title says what changed for the user, in plain words: it is shown to everybody who updates.

The commit hook runs lint and the suites your files can break, the push hook the same for the branch. GitHub then runs them once more on a clean Arch and a clean Ubuntu. How a change gets merged and reaches the machines: [docs/PROCESS.md](docs/PROCESS.md).

## Working with a coding agent

Fine, most of Drift is written that way. [CLAUDE.md](CLAUDE.md) and [AGENTS.md](AGENTS.md) are for it. You are the author: read what it wrote, try it on a desktop, and say in the pull request what you tried.

## How we talk

Be kind, and argue about the change, not about the person. Insults, harassment and publishing private things about others get a comment removed and, if it goes on, the account blocked. If somebody treats you badly here, tell the maintainer through [the private form](https://github.com/wrecks-code/drift/security/advisories/new): only the maintainer reads it.

## Everything is public

An issue and a pull request stay readable for everybody, also after an edit. Look through logs and pictures for names, addresses, network names and window titles first.

## Licence

What you contribute is under the [MIT licence](LICENSE) of the project. Code, a picture or a sound from somebody else needs a licence that allows it and a line in [NOTICE.md](NOTICE.md).
