# Clipboard

Reference for `parts/clipboard/` and `surfaces/clipboard/`.

`cliphist` with `wl-clipboard` records the history (`cliphist.service`, this part's unit (`units`), enabled with the surfaces in [INSTALL.md](../../docs/INSTALL.md#drift-setup); earlier a part of its own, Tools); the picker on Super+V reads it.

## Settings

`parts/clipboard/apply.py` writes the page's values to `~/.config/drift/clipboard-store.conf`; Drift's unit hands its `max-items` to `cliphist store` as the `-max-items` flag on every copy. A config file of your own for cliphist stays untouched, but its `max-items` gives way to the flag.

**Passwords**: password managers (KeePassXC and others) mark a copied password with the MIME type `x-kde-passwordManagerHint` (value `secret`).

Drift's `cliphist.service` stores each copy through `drift-clip-store` (this part's helper, `helpers`, linked to `~/.local/bin`), which leaves such a copy out unless "Leave out passwords" is off (`leaveOutPasswords`, in the same file).

**Look**: one look, the shared panel; the surface styles and the `style` key went.

### Sharing with another machine

"Share with another machine" (off by default): text copied on one of two paired machines can be pasted on the other, in both directions. One machine shows a code, it is typed on the other, and that is done once. The helper is `drift-clip-share`, its unit `drift-clip-share.service`.

- **What moves**: text of at most 1 MiB, at the moment it is copied. Not: pictures and files; what a password manager marks (`x-kde-passwordManagerHint`), whatever "Leave out passwords" says; anything copied while the other machine was away. A password manager that does not mark its copies (some browser extensions) can't be told from any other text.
- **Encryption**: TLS 1.3 with a pre-shared key, Python's `ssl` (3.13 or newer; Arch and Ubuntu 26.04 have 3.14). Both sides prove the key in the handshake, every connection has fresh keys, a recording can't be replayed. No certificates: one offered instead of the key is refused.
- **The code**: 24 characters that hold the address of the machine showing it and 88 random bits, through scrypt the key of one connection that hands over a random 256-bit key. It works once and for five minutes.
- **The key**: `~/.local/state/drift/clipboard/share.json` (0600, not used when others can read it), never in `settings.json`. "Unpair" removes it and, while they are connected, the other machine's too; otherwise unpair there as well.
- **The network**: the machine that showed the code listens on TCP 47017, on its private address in the home network only; the other one connects, and only while it is in the same subnet. So show the code on the machine that stays at home. Nothing is announced or searched for.
- **Firewall**: on the machine that shows the code, incoming TCP 47017 from the other machine's address has to be allowed, with ufw `sudo ufw allow from <its address> to any port 47017 proto tcp`. Drift changes no firewall.
- **Addresses**: the other machine remembers the address the code held. When the router gives the listening machine a new one, pair again, or let the router keep it.

## Keys

**Keys in the picker** (from the page's descriptions): type to search; Tab or the arrows select; Ctrl+Tab switches the filter (all, text, images, files, links); Enter copies the entry and pastes it into the window you came from, Shift+Enter only copies (with "Enter pastes" off the two swap); Ctrl+P pins or unpins it; Delete removes the entry (unpins a pinned one); Esc closes.

"Show key hints" puts these keys in a line at the picker's foot.

At size Small the filter row hides until the pointer is over the search or Ctrl+Tab switches the filter.

## Files and units

Ubuntu's `cliphist` package has no user unit: Drift's `systemd/cliphist.service` is linked in its place (only while the distro ships none).

A distro that ships its own `cliphist.service` runs `cliphist store` directly: Drift's unit, and with it the filter, is linked only where there is none.

**Sharing**: `drift apply` writes `~/.config/drift/clip-share-on` while the switch is on; `drift-clip-share.service` starts only while that file and the pairing's key are there. While it runs it writes whether the other machine is connected to `$XDG_RUNTIME_DIR/drift/clip-share/status.json`. Its log says when a connection came and went, never what was copied.

**Off**: switching Clipboard off (`drift parts off clipboard`, or its page) stops and disables `cliphist.service` and `drift-clip-share.service` with the picker: nothing copied is recorded while it is off, and `drift doctor` does not check the unit. The history so far stays; switching it on starts recording again.

**The unit** (`fallbackUnits`): `systemd/cliphist.service` is linked only while the system ships no `cliphist.service` (`install_map`, `bin/drift_lib/registry.py`); `drift doctor` warns when the link shadows a system unit that appeared later (`check_fallback_units`). It is `PartOf=drift-session.target`, runs only under Hyprland, `Slice=session.slice`; a crash loop ends as `failed` and `drift-failed@` says so.

**Pins**: Ctrl+P or the pin button on a row pins an entry: its bytes are copied to `~/.local/state/drift/clipboard/pins/<n>`, its preview line to `pins.json` there. Pinned entries come first, are copied and previewed from their own file, and stay through "Clear history" and the history's size; Delete (or Ctrl+P again) unpins one and removes its file.

## Tests

`tests/unit/test_clip_store.py` copies with real `wl-copy` on a headless sway.

`tests/unit/test_clip_share.py` runs two machines on 127.0.0.1, each with a home, a headless sway and a clipboard of its own: both directions, large and Unicode text, a marked password, strangers, wrong keys and codes, a replayed recording, going away and coming back.

`tests/qml/clipboard/page.qml` pairs, connects and unpairs on the settings page with the real helper against `peer.py`.

`tests/qml/clipboard/windows.qml` checks the picker on three offscreen monitors with real keys and clicks.

## Decisions

**Why no ready tool shares the clipboard.** KDE Connect (Arch, and 25.12 in Ubuntu 26.04) is the one maintained program in both that syncs it without a second screen to cross. It listens on every address, broadcasts itself on UDP 1716, sends passwords unless told not to (`sendPassword` defaults to true in its clipboard plugin), and brings remote input, files and commands along. Deskflow and Input Leap share a clipboard as the pointer crosses from one machine to the other, which it never does with a remote desktop's window; Lan Mouse has none. So: a small helper with Python's own TLS.
