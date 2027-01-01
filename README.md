<h1 align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/media/logo/drift-logo-on-dark.svg"><img alt="Drift" src="docs/media/logo/drift-logo-on-light.svg" height="72"></picture></h1>

<p align="center">
A desktop for <a href="https://hyprland.org">Hyprland</a>, made with <a href="https://quickshell.org">Quickshell</a>.
</p>

<p align="center">
<a href="#try-it-first">Try it</a> ·
<a href="#installation">Install</a> ·
<a href="#first-steps">First steps</a> ·
<a href="docs/KEYS.md">Keys</a> ·
<a href="docs/PARTS.md">Parts</a> ·
<a href="#privacy">Privacy</a> ·
<a href="#a-bug-or-an-idea">Report a bug</a>
</p>

<img width="100%" alt="A beach under a lilac sky as the wallpaper, a see-through bar on top. The overview switches to a workspace with a browser, an editor and a terminal; the performance popout and Quick Settings open from the bar, the windows close, and the launcher opens them again one by one" src="docs/media/showcase/hero.webp">

Drift is the bar, the dock, the launcher, the notifications and what else is around the windows. Each monitor has a dock, whose icons grow under the pointer; `Super+Tab` opens the overview of the workspaces. Everything is set in one app, with a page for every part.

**Where it stands:** it is the daily desktop on an Arch PC with an NVIDIA card and on an Ubuntu laptop with Intel graphics. Other hardware, AMD cards among it, has not been tried. One person makes it, much of it with a coding agent, so expect an answer in days and now and then a rough edge.

## Launcher

Tap Super and type: apps, open windows, files, settings, sums and units.

<img width="100%" alt="The launcher lists the settings pages for wall, then answers 7 km in miles" src="docs/media/showcase/launcher.webp">

## Notifications

The fill behind the text is the time a popup has left.

<img width="100%" alt="Two notifications arrive below the bar, one from Calendar and one from Maps; the fill behind their text drains, and they leave" src="docs/media/showcase/notifications.webp">

## Volume and brightness

The level is the water in the pill, with the number on it.

<img width="100%" alt="The volume popup above the dock rises in three steps to 82 %" src="docs/media/showcase/osd.webp">

## Settings

Almost every part has its settings in one app (`Super+,`). The values are in `~/.config/drift/settings.json`.

<img width="100%" alt="The settings app on the Appearance page: the fonts to pick from with a preview, and the list of pages on the left" src="docs/media/showcase/settings.webp">

## Everything in it

- [Bar](parts/bar/README.md): widgets with popouts, the tray; you can [write your own widgets](docs/WIDGETS.md), with [three examples](examples/widgets/) to start from
- [Quick Settings](parts/quickSettings/README.md): network, Bluetooth, sound, brightness and power profile, from the bar
- [Dock](parts/dock/README.md) and [launcher](parts/launcher/README.md), which also opens on an [empty workspace](parts/landing/README.md)
- [Overview](parts/overview/README.md) and the Alt+Tab [window switcher](parts/switcher/README.md)
- [Notifications](parts/notifications/README.md): history, do not disturb, rules per app
- [Home Assistant](parts/homeAssistant/README.md): its notifications on the desktop, with their buttons
- [On-screen display](parts/osd/README.md): also for the microphone, the keyboard light, lock keys and track changes
- [Clipboard history](parts/clipboard/README.md)
- [Screenshots](parts/screenshots/README.md) and screen recording
- [Lock screen, screen off and suspend](parts/idle/README.md), [power menu](parts/power/README.md), [login screen](parts/greeter/README.md)
- [Password dialog](parts/polkit/README.md) for apps that need root
- [Displays](parts/displays/README.md): one arrangement per set of monitors
- [Wallpaper](parts/wallpaper/README.md) and [night light](parts/nightLight/README.md)
- [Game streaming](parts/streaming/README.md) with Sunshine, off by default

[PARTS.md](docs/PARTS.md) lists every part.

## Is it for you?

It fits if you want a finished desktop on Hyprland and would rather pick settings in an app than write config files. You keep your own `hyprland.lua`: Drift adds one line to it, and what you write below that line wins.

Look elsewhere if you

- use another compositor, or a distribution other than Arch and Ubuntu 26.04. [Dux Modular Shell](https://github.com/duxlabs-dev/dux-shell) and [Noctalia](https://github.com/noctalia-dev/noctalia) are finished shells too and run on more of both;
- want a bar to build a setup of your own around: [Waybar](https://github.com/Alexays/Waybar) is made for that;
- want themes to switch between, or a light desktop. Drift has one look and it is dark; font, sizes, rounding and opacity are yours to set;
- need every corner covered. There is no file manager and no app store in it. GNOME and KDE Plasma have all that.

## Good to know

- **Memory:** about 1 GB for everything together on a desktop with three 2560×1440 monitors: 935 MiB on Intel graphics, 1225 MiB on NVIDIA. One screen, or parts you switch off, take less. `drift mem` shows yours, [MEMORY.md](docs/MEMORY.md) how it was measured.
- **Keyboard:** every panel opens with a key, and Tab, the arrows, Enter and Escape work in all of them.
- **Motion:** "Reduce motion" in Settings → Appearance turns sliding and growing into a short fade, everywhere.
- **Colour:** nothing is told by colour alone. On and off, warnings and what is selected differ in shape, icon or text too.
- **Language:** the desktop speaks English. Dates, times and public holidays follow your region.

## Try it first

`drift try` opens Drift in one window on the Wayland desktop you already use. It installs nothing, and when you close the window it is gone.

```sh
git clone https://github.com/wreckscode/drift.git ~/Projects/drift
~/Projects/drift/bin/drift try
```

It needs Hyprland, Quickshell and bubblewrap on the computer and names what is missing. What the window cannot show: [INSTALL.md](docs/INSTALL.md#try-it-first-drift-try).

## Installation

On Arch:

```sh
sudo pacman -S --needed git python nodejs quickshell
```

On Ubuntu 26.04:

```sh
sudo apt-get install -y git python3 nodejs
```

Then on both (without the first line if you tried it already):

```sh
git clone https://github.com/wreckscode/drift.git ~/Projects/drift
~/Projects/drift/bin/drift install
~/.local/bin/drift setup
~/.local/bin/drift deps      # names what has to be built: drift deps --build <id>
```

On Arch that takes about five minutes. A few programs are only in the AUR; `drift deps` prints the command for each, and until grimblast is there the screenshot keys do nothing. On Ubuntu there is no desktop yet after these lines: its packages have no Hyprland that is new enough and no Quickshell, so both are built from source, with `drift deps --build`. That took a quarter of an hour on six fast cores; a laptop needs longer. The commands, in order: [INSTALL.md](docs/INSTALL.md#programs-no-package-brings).

Log in to "Hyprland" and run `drift doctor`. What each step does: [INSTALL.md](docs/INSTALL.md).

`drift setup` also changes things outside Drift: colours, fonts, icons and cursor of GTK and Qt apps and of Ghostty, one line in your `hyprland.lua` (it asks), and on a machine that logs in through greetd the login screen. It names each step first; `drift setup --dry-run` only lists them. What was there before is kept, and `drift uninstall` [puts it back](docs/INSTALL.md#taking-drift-off-again).

## First steps

1. Log in to "Hyprland". Drift starts with it.
2. Tap Super and type the name of an app. `Super+F1` shows every key.
3. `Super+,` opens the settings. A right click on something in the bar opens its page.
4. `drift doctor` checks the install and says how to fix what it finds.

```sh
drift settings      # open the settings app
drift update        # update Drift to the newest version
drift doctor        # check the install
```

All commands are in [CLI.md](docs/CLI.md#commands), all keys in [KEYS.md](docs/KEYS.md). To take Drift off again: [INSTALL.md](docs/INSTALL.md#taking-drift-off-again).

## Privacy

Drift has no server, no account and no telemetry. Once you have picked a place it asks others for the weather and the space station's orbit there, and every four hours your package manager looks for updates (a count in the bar, nothing is installed). The rest is what you switch on yourself. [NETWORK.md](docs/NETWORK.md) lists every request with who gets what, and how to turn it off. The desktop looks up where you are only if you allow it.

## A bug or an idea

Something is wrong: [HELP.md](docs/HELP.md) goes by what you see and has the ways back.

[Open an issue](https://github.com/wreckscode/drift/issues/new/choose). For a bug, `drift report` writes one text file with the versions, the check and the last log lines, without the values of your settings. Read it through before you attach it. A security problem goes [another way](SECURITY.md).

## Working on it

[CONTRIBUTING.md](CONTRIBUTING.md) says how a change gets in; [DEVELOPING.md](docs/DEVELOPING.md) how Drift is built. A widget of your own needs no change here: [WIDGETS.md](docs/WIDGETS.md). Coding agents start with [AGENTS.md](AGENTS.md).

## Support

Drift is free. If you like it, you can leave a tip on [Ko-fi](https://ko-fi.com/wreckscode).

## Licence

© 2026 wreckscode, [GPL-3.0](LICENSE). You may use, change and share it; what you share has to stay under the same licence. What comes from other projects, and whose data Drift shows: [NOTICE.md](NOTICE.md).
