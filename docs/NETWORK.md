# Network requests

Every request Drift makes, to whom, when, what is in it, and how to switch it off. Back to [DEVELOPING.md](DEVELOPING.md).

There is **no telemetry**: nothing is counted, reported or sent home, there is no Drift server and no account. `drift report` and `drift logs` only print to your terminal. This was checked by going through every place in the tree that opens a connection (Python, QML, JS, shell, Lua, the units, the build recipes in `deps.json`); `drift lint` keeps the tables complete from here on (below).

As with any request, whoever answers sees your internet address. "Sent" says what is in it beyond that.

## What Drift asks by itself

| Host | Part | When | Sent | Off |
|---|---|---|---|---|
| `api.met.no` (MET Norway) | Weather & Moon | every 30 min while its widget is in the bar and a place is known | the place, to 4 decimals | no place in Region & Location, or the widget out of the bar |
| `api.open-meteo.com` | Weather & Moon | instead of MET Norway when that fails | the place, to 4 decimals | the same |
| `ipinfo.io` | Region & Location | only while "Find my location automatically" is on (off on a new install) and no place is picked: at most every 6 h, while the weather, the night light's sun times or their settings page need it | nothing; the answer is a rough place for your internet address | Settings → Region & Location |
| `geocoding-api.open-meteo.com` | Region & Location | when you type in the place search | what you typed | don't search |
| `celestrak.org` | Weather & Moon | at most every 12 h, for the ISS's orbit, while a place is known | nothing | Settings → Weather & Moon, the ISS switch |
| `wallhaven.cc` | Wallpaper | only with Source "Wallhaven" (off by default): a search and downloads (from its picture hosts) when the few pictures kept ready run low | the search terms or a picture's tag, the largest monitor's size | Settings → Wallpaper → Source |
| `1.1.1.1` | Autostart | a ping, once a second until it answers, only for an entry you let wait for the network and only without NetworkManager | nothing | no such entry |
| your calendar feeds | Calendar | every 5 min by default, for each address you entered | nothing but the address itself | remove the address |
| where the checkout came from (`git`'s `origin`) | Updates | when you press "Check now" in Settings → Updates or run `drift update` | what `git fetch` sends | don't press it |
| your own settings repo (`git`) | Settings sync | after a change and at login, only once you ran `drift settings sync --setup` | the settings you share between your machines | never set up unless you do it |
| your Home Assistant | Home Assistant | only once you entered its address and an access token: one connection that stays open, with a ping a minute; tried again every 60 s at most while it is away | the access token, this machine's name, its kernel's version and a number made from its machine id; which button of a notification you pressed; with "Tell it about your Discord call" on (off by default) also whether you are in a call and muted, never who with | Settings → Notifications → Home Assistant → Disconnect |
| the machine you paired in the clipboard settings, in your home network | Clipboard | only with "Share with another machine" on (off by default) and one machine paired: one connection that stays open, tried again every 30 s at most while the other one is away; the machine that showed the code accepts it (below) | the text you copy, up to 1 MiB, encrypted; nothing a password manager marks as secret. While pairing also both machines' names | Settings → Screenshots & Clipboard → the switch, or Unpair |
| `cdn.discordapp.com` | Voice Call | only while its widget is in the bar and you are in a call: the pictures of the people in it, the same ones Discord shows | nothing; Qt's own user agent | the widget out of the bar |
| the address of a picture another program hands over | Media, Notifications | when a player names its cover, or a notification its picture, by a web address | nothing; Qt's own user agent | the player's or the app's settings |

Drift also starts programs of the system that ask their own servers: every 4 hours `checkupdates` (the pacman mirrors) and `flatpak remote-ls` (your Flatpak remotes) count pending updates; `systemctl --user disable --now drift-sysupdates.timer` stops that. `apt list` and `fwupdmgr --no-metadata-check` read only what is on the disk.

## What listens

Two things can, and only after you switched them on.

Voice Call's `drift-voicecall`, while its widget is in the bar: 127.0.0.1, port 47816, so nobody outside this machine reaches it. A plugin in your Discord client tells it who is in your call; a web page gets an answer only as Discord's own.

Who may talk to `drift-voicecall` is told by the page a browser says it is:

| Host | What it is |
|---|---|
| `discord.com`, `ptb.discord.com`, `canary.discord.com` | Discord's own page, the one its desktop clients show; Drift asks nothing there |

Clipboard's `drift-clip-share` on TCP port 47017. It listens while a code is shown (five minutes at most), and on the machine that showed it for as long as sharing is on and a machine is paired. It binds to this machine's private IPv4 address on the network card of the default route, never to all addresses, and closes connections from outside that subnet unread. Everybody else gets no further than a TLS handshake without the key: no name, no answer. Nothing is announced or searched for in the network. How it is secured: [parts/clipboard/README.md](../parts/clipboard/README.md#sharing-with-another-machine).

## What opens in your browser

A click or Enter opens these; Drift itself asks nothing there.

| Host | Where |
|---|---|
| `www.google.com`, `duckduckgo.com`, `www.startpage.com` | the launcher's web search |
| `www.youtube.com`, `en.wikipedia.org`, `aur.archlinux.org`, `wiki.archlinux.org`, `github.com`, `www.protondb.com` | the launcher's short keys (`yt cats`) |
| `wiki.archlinux.org`, `wiki.hypr.land` | the first links of the example widget Links, only if you copy it ([WIDGETS.md](WIDGETS.md#start-from-an-example)) |
| `example.com` | the sign-in page of a public Wi-Fi (a plain address every such network redirects) |

A meeting's link, a link in a notification and an event's link open as they came.

## What installing fetches

Only `drift install`, `drift deps --install` and `drift deps --build`, when you run them: packages from the distribution, and the programs it has no package for, from their own projects at a fixed version (`deps.json`): on Ubuntu most of the desktop, on Arch without an AUR helper grimblast and the default font and cursor. satty on Ubuntu (optional) is built by `cargo`, which loads it and its libraries from crates.io.

| Host | For |
|---|---|
| `github.com`, `raw.githubusercontent.com`, `codeberg.org`, `gitlab.freedesktop.org` | sources and releases of the programs in `deps.json` |
| `dl.flathub.org` | Mission Center on Ubuntu, with its GNOME runtime: `drift deps --build mission-center` adds the Flathub remote and installs it |

## How Drift names itself

Every request Drift makes itself carries one user agent, `Drift (+<the project's address>)`: MET Norway's terms ask for a way to reach whoever asks. No version, nothing about you or the machine. It is written once per language, `USER_AGENT` in `bin/drift_lib/helpers.py` and in `kit/qs/agent.js` (`Agent.get(xhr, url)` opens a request with it); `tests/unit/test_network.py` holds the two together. The exception is in the table: pictures Qt loads.

## Keeping this page true

`drift lint` (`bin/drift_lib/lint_network.py`) reads every address in the code, comments left out, and fails when its host is in no first column of a table here, or when a table names a host the code no longer has. A new request therefore gets its row in the same change. What has no fixed host (your feeds, a git remote, your Home Assistant) has to be added by hand.
