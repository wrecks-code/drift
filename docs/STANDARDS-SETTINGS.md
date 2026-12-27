# Standards: settings

Part of [STANDARDS.md](STANDARDS.md): the rules for a part's settings page and its keys. How the store, the app and the kit rows work: [SETTINGS.md](SETTINGS.md). The kit rows, `drift lint`, the settings-nav, settings-changed and `settingslayout` tests hold what a script can check (**held** below).

## Settings

### What may be a setting

- A setting changes something the user can see, hear or feel, **and** they would come looking for it. Both, or it is no setting.
- Everything else is a good default in the code. A value a few people really need (a threshold, a timing) goes under **Advanced**.
- Two settings that only make sense together are one. A setting nobody would miss goes, with a `removed` migration step.

### A page

- **Cards** group by task, at most ~5 rows each, the most used first. Titles and order are fixed (held): **Behaviour** (what it does), **Show on**, **Look** (Size first), the page's own topics (Networks, Lid, CPU …), **More** (external tools such as pavucontrol, nothing else), **Advanced** (folded: `collapsible: true; expanded: false`), **Related**. What the page is about may lead under its topic's name (the bar's Layout). A bar widget with `"display": true` gets its Behaviour card from the app.
- **One text per thing**. A row's title says what it does; most rows need no more. A description says what the title can't, in one line of at most 70 characters (held): never the title again, the current value, the options, keys or examples. Edge cases go to the README. The same for a card's description; a card's title is never the page's or its only row's.
- **The switch of a part** carries the part's name and no other words while it is on. Off, it says what that means and who goes without it ("Used by …").
- **Related** is one quiet line of links at the page's end, three at most (`DriftLink`s in a card titled Related; the page draws the line, held), the most useful first, by the plain page name. A link the side list already makes obvious is left out (a page that every part points at, part.json `oneWay` a string, without a `description` of its own). A link leads both ways, or `oneWay` says why not (held).
- **The side list** shows a page's own cards under it, from two on; never More, Advanced or Related (held).
- **A row that does nothing now** (a threshold while "Always" is picked) is hidden, not greyed out.
- **A `DriftNote`** only where it prevents a mistake, one line. **A live preview** only where the look is the point, one per page, at the top; a page whose real thing changes live needs none.
- **Same thing, same words:** Small / Normal / Large, "Centre", "Off" for what turns a thing off, "Stays for", "When above", "From", "Value as", "Widest title", "Darken the screen behind it", "Live window previews". `bannedWords` and `bannedOptions` in `surfaces/settings/nav.js` list the other forms (held).

### A row

- Every row is a kit row in a `DriftCard`, bound to its key. Its label, range, unit and options are said once, in part.json `settings` ([Declared keys](SETTINGS.md#declared-keys)); the page adds the description, `minimumLabel`, visibility and previews (held).
- **Every control ends on the same right edge** (held). Only when the row is too narrow does it go below the text.
- **A changed row** has a dot after its name. With the pointer or the keyboard on the row, the reset button takes the dot's place; nothing moves (held). Pass `page: page` and the kit does it; an order list gets `resets: page.resets` and `resetKeys: [<key>]`.
- **State never reads by colour alone:** a dot, a check mark, a word.
- **No line of text runs across the window:** the page is at most `Ui.contentMaxWidth` wide, a description `Ui.textMaxWidth`.
- **Changed** (System → Changed) names a setting by its row's label and says its value in the row's option words, on its own. What they can't say is declared: `count` ("widget" for "3 widgets"), `words` (`{"0": "Never"}`), `unit`. A value no words fit shows "Changed", never a key, a stored word or JSON (held over every key).

### Picking the control

| The choice | Control | Examples |
|---|---|---|
| on or off | switch (`DriftToggle`) | App name on hover, Shuffle |
| 2 to 4 options with short names, presets of a number too | segments (`DriftSegments`), never more than four (held) | dock running indicator, notification position |
| more than 4, long names, or a number that depends on the machine | dropdown (`DriftSelect`) | "Screens off after", wallpaper transition, a monitor's resolutions |
| a free number | short slider (`DriftSlider`) with its value beside it | dock icon size, gaps between windows |
| a time | presets, by the two rows above | "Stays for" |
| a panel's Size | `DriftSizeRow`: Small / Normal / Large under `size`, one factor for the whole panel (`kit/qs/scale.js`) | Launcher, On-Screen Display |
| monitors | `DriftMonitors` ([Choosing monitors](SETTINGS.md#choosing-monitors)) | Show on |
| a list | `DriftList`, `DriftReorderList` for an order | hidden titles, quick switch outputs |
| a look its name can't show | preview tiles (`DriftTiles`); a list beside one large sample where it needs room (`parts/style/DriftPicker.qml`) | notification card style, cursor theme; font, motion style |

- Both are the exception: not where the names say it (wallpaper transitions). A label that needs an example carries it ("24 h  ·  18:06").

### The window

It opens 1500 × 1100, or as large as the monitor's work area allows, and keeps the size the user gives it per monitor size in its state folder (`surfaces/settings/fit.js`; held by `drift test settingswindow`). A page must work from 720 px on (held at 720, 800, 1100 and 1500).

### Keys and values

- A part's page is its `Settings.qml`; its values live in `~/.config/drift/settings.json` under its `store` id, read through `DriftSettings.store(store)` and written through `DriftPage.set`, never by touching the file. Its surface reads a declared key with `Parts.clamp` / `Parts.option`.
- Defaults: `defaults.js`, one `key: <JSON value>,` per line (the bar widgets' `display` is in `kit/bar/widget.js`). Lint fails on a key read but not defined, or defined but never read.
- Types follow the default: a boolean default makes `"true"` true, a number default makes `"12"` 12 and garbage the default. `0` is a valid number, `""` means unset.
- A list is an array in both files, never comma text: `[]` is empty, `""` the default. A key moved from text gets a `{"from": "<key>", "list": true}` migration step.
- What a part writes itself (usage, recent, pins, a window's size) goes into `~/.local/state/drift/<part>/` through `StateDir`, never into the settings or next to the code.

### The side list

The settings app's side list has five groups, each with one meaning (`groupMeaning` in `surfaces/settings/nav.js`). A part with a page of its own names its group in part.json `group`; lint fails on one that names no known group (a bar widget names none: it sits under the Bar).

| Group | What belongs in it | Pages |
|---|---|---|
| Devices | the computer's hardware and what connects to it | Network, Bluetooth, Displays (+ Night Light), Sound, Keyboard & Mouse, Screen & Sleep, Drives |
| Desktop | how Drift looks and what it keeps on the screen | Appearance, Wallpaper (+ Desktop Menu), Bar, Dock, Launcher, Notifications (+ On-Screen Display) |
| Windows & Workspaces | arranging windows and moving between them | Windows (+ Window Rules), Workspaces (+ Empty Workspace), Overview & Switcher |
| Tools & Games | what you call up with a key, the keys, and playing games | Keys, Screenshots & Clipboard, Power Menu, Games (+ Game Streaming) |
| System | the rest: region, calendar feed, apps at login, default apps, updates | Region & Location, Calendar, Autostart, Default Apps, Updates, Changed |

- **The whole list fits the window at its default size without scrolling** while the open page has no sections (held by `drift test settingsapp`). A new page takes one of the few lines left.
- **A part with only a few rows gets no page of its own**: part.json `pageOn` shows its settings on the page a user would look at first, under its name as a heading, with its switch there if it can be off. The side list has it as a section of that page. Its id, its search words and links to it still lead to it. `pageName` names a page that holds more than its own part.
- A new page goes where a user would look for it first, by what it is for, never into a group because it had to go somewhere. Ask "what did the user come to do?": change how something looks (Desktop), use a device (Devices), call something up (Tools & Games).
- A group holds 3 to 7 pages (`settingsnav.test.mjs`). An eighth means the groups are cut wrong: split one by meaning, or merge, and update the table; never a group of one or two.
- The order inside a group is the parts' `pageAfter`, most used first.

### Naming settings keys

For a new key, and for an old one when it is renamed anyway (with a `part.json` migration from the old name):

- **A number with a unit says it:** `…Ms`, `…Seconds`, `…Minutes`, `…Hours`, `…Days`, `…Percent` (0..100). A fraction (0..1) has no suffix. `drift lint` fails on a time key without its unit, from a slider's `unit` or from segment labels against their values ("5 min" stored as 300 is `…Seconds`), on the page or in the key's declaration.
- **A boolean says what it turns on,** never negated (`showSeconds`, not `hideSeconds`). `enabled` is only for a whole part.
- **"None"** is `"off"` for a thing (a style, a sound) and `"never"` for a timer.
- **A monitor choice** is `monitors` through `DriftMonitors` ([Choosing monitors](SETTINGS.md#choosing-monitors)), never segments of the page's own.
- **One concept has one word across parts,** and one word has one type (`blur` is not a bool in one part and a number in another).
- **A list's default is `[]`.**
- **A key says what it holds,** not where it shows (`timerStyle`, not `timeLeft`).

The bare boolean `blur` and the `show…` keys stay as they are.
