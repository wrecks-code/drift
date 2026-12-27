# Security

## Reporting a problem

Please don't open an issue for it. Use [Report a vulnerability](https://github.com/wrecks-code/drift/security/advisories/new) (the repository's Security tab): only you and the maintainer see it.

Say what somebody could do with it, and how to try it. One person maintains Drift in their free time, so there is no bounty and no promised date, but a security problem comes before anything else, and the release names you if you like.

## Which version

The newest release, or `main` while there is none. `drift update` brings it; there are no fixes for older ones.

## What counts

Drift runs as your user, in your session. Worth reporting above all:

- something that runs a command or reads a file because of text from outside: a notification, a window title, a calendar event, a network's name, the title of a song, a wallpaper's description;
- the lock screen letting somebody in or showing what it should hide (Drift starts and sets up [hyprlock](https://github.com/hyprwm/hyprlock); a hole in hyprlock itself goes there);
- the password dialog and what Drift runs as root (`drift setup`, `drift greeter`, `drift deps --build`);
- a secret in a log, in `drift report` or in a file others can read;
- a request that [docs/NETWORK.md](docs/NETWORK.md) does not list.

A program that already runs as you can change your desktop, Drift included. That is how Linux desktops work and not a hole in Drift.
