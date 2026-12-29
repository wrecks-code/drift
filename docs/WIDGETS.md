# Own widgets in the Drift bar

A drop-in widget is a folder in `~/.config/drift/widgets/`. It belongs to the machine, not to the repo: nothing in Drift changes, and nothing in it is committed. A widget worth keeping in the repo is a part instead (`drift new widget`), off the bar on the machines that don't want it. It shows in the Drift bar.

```
~/.config/drift/widgets/<id>/       <id>: a folder name like agenda or weatherRadar ([a-z][A-Za-z0-9]*), not the id of one of Drift's own widgets
    widget.json    name, icon, description, zone, popoutWidth, display, needs, defaults
    Widget.qml     the pill (required)
    Settings.qml   its settings page (optional)
```

## Start from an example

Three small widgets, each showing one thing, are in [examples/widgets](../examples/widgets/):

| Example | What it is | What it shows you |
| --- | --- | --- |
| [commandOutput](../examples/widgets/commandOutput/README.md) | the first line a command prints, run every few minutes | a program started by a timer, its failure, a pill that comes and goes |
| [textFile](../examples/widgets/textFile/README.md) | the first line of a text file | following a file without looking at it again and again |
| [quickLinks](../examples/widgets/quickLinks/README.md) | the pages you open every day | a popout with rows, a button and a line for an empty list |

1. Copy one. The name after `drop-in` is the folder it gets, yours to choose:

   ```bash
   drift new drop-in myLinks "My Links" --from quickLinks
   ```

   Or by hand, in the Drift checkout (`readlink -f ~/.local/bin/drift` says where it is); its name in Settings is then the one in its `widget.json`:

   ```bash
   mkdir -p ~/.config/drift/widgets
   cp -r examples/widgets/quickLinks ~/.config/drift/widgets/myLinks
   ```

2. Put it on the bar: Settings → Bar → Layout, a click on its chip under "Not on the bar".
3. A right click on it opens its settings.
4. Change `~/.config/drift/widgets/myLinks/Widget.qml`, then `drift reload bar`.

## Making one

```bash
drift new drop-in agenda "Agenda"
```

or Settings → Bar → Advanced → "Make a widget of your own". Both copy `templates/drop-in/` into the folder and set the name. A new widget is off the bar: it stands under "Not on the bar" in Settings → Bar → Layout: a click puts it on (at the end of its `zone`), or drag it to its place. After editing `Widget.qml`, `drift reload bar` (or a restart of `drift-bar.service`). A broken `widget.json` shows as a problem under Settings → Bar → Layout.

The bar looks up a widget id in its own widgets first (`workspaces`, `tray`, the marks `separator` and `spacer`), then in the parts, then in the drop-ins: a folder named like any of these would never be drawn. `drift new drop-in` refuses such a name, and a folder that has one shows as a problem there.

`"display": true` in widget.json gives the widget the Display card in Settings (Full, Compact, Expand on hover), as for a part; it means something only for a widget that declares `expanded` (below).

### What a drop-in cannot do

A drop-in is loaded from its folder, outside the shell's own modules. What follows from that, and what to do when the widget needs it:

| It cannot | Because | Instead |
| --- | --- | --- |
| use the bar's services (weather, load, network, audio, notifications in `kit/services`) | a singleton imported from a `file://` path is built a second time, empty, next to the bar's own ([GOTCHAS.md → Gotchas](GOTCHAS.md#gotchas)) | read the source itself (`Process`, `LiveFile`), or make it a part |
| keep a program running past a restart of the bar | a `Process` or `execDetached` child ends with the bar (every `drift update`) | `bar.launch(command, name)` for an app it opens; a part for a service of its own |
| keep state of its own (a cache, a history) | it has no `StateDir`; its settings are the only store it gets | a file in its folder (it is machine-local), or a part |
| have a program installed for it | Drift installs only what its own parts need | name it in `needs`: `drift doctor` says when it is missing |

## The layout

The bar has three zones, left, centre and right; each is a list of items in `driftBar` (`leftItems`, `centerItems`, `rightItems`: arrays, like `["weatherMoon", "time", "date"]`). An item is a widget id (a part's folder id, a drop-in's folder name, `tray`, `workspaces`), `separator` or `spacer`; the two marks may stand anywhere, any number of times. Settings → Bar → Layout is a picture of the bar, a band per zone, with what is not on the bar under it (`parts/bar/BarLayoutEditor.qml`): drag a chip anywhere, click one for its settings, click one below to put it on. By keyboard the arrows go from chip to chip, Shift + arrows move the chip, Delete takes it off, Enter opens or adds it. The logic is `kit/bar/layout.js`, the spacing `arrange()` there.

- Two widgets side by side are 2 px apart (plus their pills' own padding) and share a soft background if Settings → Bar asks for one.
- A separator takes the spacing (Small, Normal, Large) with its mark (dot, line, nothing) in the middle. It shows only between two widgets that have room, once however many stand between them: a hidden widget leaves no stray dot.
- A spacer takes the free room of its zone: in the left zone up to the centre zone, in the right zone from it, both a spacing away. In the centre zone it is as wide as a separator.
- The centre: with Time in the centre zone (and shown; the widget that declares `barCentre`), its colon is the exact screen centre, wherever it stands and whatever else is there. Without it, the middle of the centre zone is.

`BarStrip.qml` measures the zones (the room left and right of the centre); `Section.qml` places a zone's items.

### Narrow bars

One layout serves every monitor: a bar too narrow for it (the laptop's own screen) shortens its widgets by itself, each bar for its own width, so no two pills ever overlap and the colon stays on the screen centre. Nothing to set.

- **What is measured.** Each half of the bar on its own: from the screen centre to the left end, the left zone and the centre zone up to Time's colon; to the right end, the centre zone from the colon on and the right zone (a spacer counts as a spacing). Without Time in the centre zone, each centre item counts half in both.
- **The order.** While a half does not fit, its widgets fold to their short form, one at a time, from the bar's end inward: the side zone from its outer end, then the centre zone from its outer end up to Time. So on the right the widgets at the right end fold first, the ones beside the clock last. What stands next to the clock is what the layout puts in sight, so it keeps its full form longest; to keep a widget full longer, move it closer to the clock. A fixed order by position, never by width, so a number that changes doesn't change who folds.
- **Who folds.** Every widget with a short form (it declares `expanded`, through `BarDetail`), whatever its `display` says: a widget set to Full folds too when the bar must, since not overlapping comes first. The settings keep the user's choice; the bar hands the widget `display: "compact"` while it is folded. A folded widget does not open on hover. Widgets without a short form (Time, Date, the bell, Quick Settings, the tray, the workspaces) never fold.
- **Still too wide.** With every widget of a half short, the widgets with a short form drop out in the same order (a widget set to Compact too); the ones without one stay. If even that is not enough, the side zone is cut off at its inner end: it never runs into the centre zone, and the clock never moves.
- **Back.** A widget unfolds only when its full form fits again: the width it had when it folded, plus 12 px to spare, and only once nothing in the bar moved for half a second, folds in a pill included. So a bar at the edge does not fold and unfold in turn, and no width is taken mid-motion. Folding, on the other hand, follows at once: a widget that comes in folds its neighbours while it grows. Folding and unfolding move through `BarDetail` like every other fold; a widget that drops out goes at once.

The rule is `fit()` in `kit/bar/layout.js` (the order `halves()`), the measure `fit` and `refit()` in `BarStrip.qml`; a slot learns its widget's full and short width as the pill rests. `tests/qml/bar/narrow.qml` shows a laptop's layout.

## widget.json

| Key | Meaning |
| --- | --- |
| `name` | shown in Settings, in the layout editor, as the popout's heading |
| `icon` | a Material Symbols name (`event`, `calendar_month`, …) |
| `description` | one line, the tooltip of its chip in Settings → Bar |
| `zone` | where switching it on puts it: `left`, `center` or `right` (default `right`) |
| `popoutWidth` | width of its popout in px (default 340) |
| `needs` | the programs it runs, names only: `["curl", "jq"]`. `drift doctor` warns about a missing one; Drift installs none |
| `defaults` | every setting and its default: `{"label": "Example", "bold": false}`. Only keys listed here exist; their type comes from the default. |

The values live in `~/.config/drift/settings.json` under `"widget:<id>"`, written by its settings page. `drift doctor` does not count them as leftovers while the folder exists.

## The contract

Every bar widget behaves the same, so the bar feels like one thing. The slot (`surfaces/bar/bar/Slot.qml`) does the clicks; a widget declares what it has.

| Input | What it does |
| --- | --- |
| Left click | Opens the widget's popout. Every widget has one. A small icon *inside* the pill may have its own left click if it does what the pill is about (Quick Settings: the volume icon switches the output, the microphone icon the input while inputs are picked on Sound). |
| Right click | Opens the widget's settings page. Always, on every pixel of the pill: no `secondary()`, no mouse area of the widget that takes the right button. One exception: Quick Settings' volume icon opens a popout with the volume of every app that plays, and Settings › Sound (the outputs its left click switches between) from that popout's settings button; the rest of that pill opens its own page. |
| Middle click | The widget's one quick action, if it has one (`quickAction()`): the system monitor, do not disturb, mute. Always on, no setting. |
| Scroll | Only where it changes a value the pill shows (Quick Settings: volume, mic, brightness). |
| Hover | In "Expand on hover" mode the pill shows its full form, except while its popout is open. No tooltips. |
| Touch | A long press is the right click (the settings page). In "Expand on hover" mode a tap on the folded pill unfolds it for 4 s (`tapHoldMs`), the next tap is the left click. The slot does both; tray icons and the dock take a long press for their menu too. |

**The popout** has at least a heading (the name or `popoutTitle`), the full detail of what the pill shows in short, a line for "nothing right now" (never an empty popout), and actions as buttons at the bottom (open an app, join, stop). Refresh, if the widget needs it, is an icon button in the heading row (`popoutActions`), never on the pill. A popout does not change the widget's settings: the right click is for that.

It is built from the popout blocks (`kit/qs`; a drop-in imports `qs.kit.qs`), so every popout reads and behaves the same:

| Block | For |
| --- | --- |
| `PopoutColumn` | the popout's root: as wide as the card, sections `Sizes.popoutSection` apart, no padding of its own (the card pads). Measures are steps: `Sizes.controlS/M/L` (a heading, a slider, a person or device), `rowS/M/L`, `buttonM`, `meter` (a bar's height), `textDisplay` (a timer's digits); `Sizes.*`, not `look.space*`. `drift lint` fails on a bare width, height, x or y in any file of a widget's popout, on a popout whose root is not a `PopoutColumn` (one that cannot be says why in a `// popout-root: …` line inside its Component) and on `look.space*` / `look.radius*` there. `popoutWidth` is `Sizes.popoutNarrow`, `popoutNormal` or `popoutWide` |
| `PopoutText { role }` | every text: `"title"` a heading inside the popout (a day, a section), `"body"` an item's main line, `"quiet"` what goes under it (a time, a place). No colour, size or weight of its own |
| `PopoutRow { name; selected; onClicked }` | a row that does something: hover and keyboard focus fill it, a click, Enter or Space run it; `selected` the row that is on; what it shows goes inside |
| `PopoutRow { iconName \| leading; text; description; trailing; below }` | the two-line row: an icon or a drawing in front (`leadingSize`, Sizes.iconL), the title, a quiet line under it, `detail` beside the title and `value` at its line's end (both on its baseline), a button, tick or figure at the end of the row (its taps are its own), a meter or a note under the text; `clickable: false` a plain row whose button still works, `minHeight` rows of one height, `titleLines` a title that wraps. A drive is `DriveRow { drive }` (kit/bar) in Disk Space; Quick Settings has one compact line per drive (`parts/quickSettings/DriveMeter.qml`). Text without a row: `PopoutText { role }`, never a per-file alias (`component Label: PopoutText`) |
| `PopoutDivider` | the line between two parts |
| `EmptyState { iconName; text }` | a list with nothing in it ("No meetings today"), never an empty popout or a grey line of its own |
| `PopoutFooter { PillButton { … } }` | the popout's buttons, after everything else |
| `PillButton`, `MenuRow` | a button; a row in a menu |

The popout takes the keyboard when it opens: Tab reaches every button and row in it (and the heading's actions), Enter or Space presses the one with the focus, Up and Down move through a list, Escape closes it. Something clickable that is none of the blocks takes the focus itself (`activeFocusOnTab`, an `Accessible` role and name, Enter and Space; `kit/qs/BackButton.qml` is the pattern). `drift lint` fails on a `Text` or a `BarText` in a popout file (the files of the widget's folder its `popout` uses).

**No explanation sentences**, in the popout or on the widget's settings page: nothing says how to click, scroll, drag or middle-click ("Middle click: …", "Scroll to set, click to start", "Click lists the apps"), and no line repeats what the pill or the popout already shows. The clicks are the same on every widget (the table above), so they need no words. Text in a popout is state ("Ends at 14:30", "Paused", "Nothing today"); text on a settings page says what a row changes.

**Display** (`display`, the one base option): `full` (default), `compact` (only the short form; the popout has the rest) or `hover` (the short form at rest, the full form after a short rest of the pointer, but the short form again for as long as the popout is open). On a bar too narrow for its layout, any of them folds to the short form ([Narrow bars](#narrow-bars)). A widget puts what folds away in a `BarDetail` (`kit/bar/BarDetail.qml`; it is as wide as its content is drawn, so a text cut short with its `width` takes that width, not its whole text's) and says `"display": true` in its part.json; the settings app then shows the card "Behaviour → Show: Full / Compact / Expand on hover" at the top of its page (so its own page has no other "Behaviour" card) (`kit/DriftDisplayCard.qml`). The key lives in the widget's store; its default is in `kit/bar/widget.js`, merged under the widget's own defaults. A widget with nothing to fold (Time, Date, the bell) has no such row.

**Nothing to show:** the pill hides itself (`DriftReveal`, `shown: false`): no empty pill. Not under an open popout, though: while one hangs under the pill (its own or a second one), the slot holds the `DriftReveal` in the bar (`held`), and the pill leaves by its `shown` once the popout is closed. So the pill keeps something to draw while `shown` is false: what it last showed, as Performance Monitor keeps its groups. Only a pill that is really gone closes its popout: taken off the bar, dropped by a narrow bar, at width 0, or not a `DriftReveal`. A widget that is hidden because it is not set up (no file, no feed) says so on its settings page, not in the bar.

**Exceptions** are listed in the part's `part.json` with a reason, and `drift lint` holds every built-in widget to the rest:

```json
"exceptions": {
    "popout": "a click focuses the window; a popout would repeat the window switcher",
    "activate": "a click focuses the window"
}
```

| Exception | Allows |
| --- | --- |
| `popout` | no popout |
| `activate` | `activate()` runs on a left click instead of the popout |
| `secondary` | `secondary()` in the code, only for a while (`"until <what>: …"`); the slot never calls it |
| `rightButton` / `middleButton` | a mouse area of the widget's own that takes that button |
| `clock` | `clock: true` on a `BarText`: the bold of drift · Time, the one bold text of the bar |

An exception that excuses nothing any more fails lint, so the list stays true. Reasons that start `until #<issue>` are the parts still being brought in line. The bar's own widgets (workspaces, tray) and drop-ins are not checked; a drop-in's `activate()` still runs.

## Widget.qml

One contract for every widget in the Drift bar: a drop-in's `Widget.qml` and a built-in part's `parts/<id>/Widget.qml` are loaded the same way, by one slot (`surfaces/bar/bar/Slot.qml`). The root item is the pill; give it an `implicitWidth` (0 hides it, e.g. while there is nothing to show). Everything below is optional; the bar hands in or calls what the root item declares:

| Declare | Effect |
| --- | --- |
| `property var look` | the bar's colours, sizes and font (keys in `kit/qs/look.js`: `textColor`, `mutedColor`, `surfaceText`, `outline`, `primary`, `states` (the state layers: hover, pressed, selected, disabled), `textSize` and `iconSize` (the bar's own), the steps by the names of `Sizes` (`textXS`…`textL`, `iconS`…`iconL`, `spaceXXS`…`spaceXL`, `radiusS` for a card), `fontFamily`, `monoFamily`, …; inside a pill `pillGapXS`/`pillGapSM`/`pillGapS`, `dotGap`, `gaugeSize`, `meterWidth`, `lineWidth`, which grow with Settings → Bar → Size). A widget written for the old names (`gapS`, `smallTextSize`, `largeIconSize`, `cornerRadius` …) still draws: `look` keeps them as deprecated aliases |
| `property var conf` | its settings: `defaults` from widget.json with the stored values over them, updated live (plus `display`) |
| `property Component popout` | left click opens it under the pill, `popoutWidth` wide |
| `property string popoutTitle` | the popout's heading. Leave it out: the heading is the widget's `name`, the same word as in Settings → Bar |
| `property var popoutActions` | icon buttons in the popout's heading row: `[{ icon, text, run }]` (refresh) |
| `function quickAction()` | middle click runs this |
| `property bool expanded` | whether the full form shows (`display` mode and pointer; never while the popout is open in `hover` mode, nor while a narrow bar folds it); hand it to `BarDetail`. Declaring it makes the widget one a narrow bar can fold |
| `function activate()` | left click runs this instead of the popout: a drop-in, or a built-in part with `exceptions.activate` |
| `property var bar` | the slot it sits in: `bar.screen`, `bar.openPopout()`, `bar.closePopout()`, `bar.togglePopout({ key, width, content })` for a second popout under the same pill (`bare: true`: no card and no heading around it, the content is its own shape and brings itself in and out by `parent.shown`, from `parent.originX`: Quick Settings' volume per app; `popoutBare: true` for the main popout); `bar.launch(command, name)` starts an app from the popout (it closes first and lets go of the keyboard), `bar.afterClose(fn)` for anything else that must wait |
| `property bool popoutOpen` | true while its popout is open (e.g. to fetch more only then) |
| `property real popoutWidth` | overrides widget.json's `popoutWidth` (a popout sized by what it lists); a built-in widget takes one of three steps, `Sizes.popoutNarrow`, `popoutNormal` or `popoutWide` |
| `property bool moving` | something in the pill animates: the bar keeps frames coming meanwhile |
| `property bool barCentre` | in the centre zone, the bar puts the middle of this pill on the screen centre ([The layout](#the-layout); Time, whose pill is centred on its colon). The first such widget in the centre zone counts |
| `property bool notificationList` | Super+N opens this widget's popout (the bell's list); without one in the bar, the list opens under the right end |

Data: `Quickshell.Io` (`Process` with a `StdioCollector`), `LiveFile` (`qs.kit.qs`) for a file and its changes, `Timer` for what has to be asked again. A drop-in reads `look` and `conf` with a fallback (`look.spaceS ?? 8`): it gets them once it is loaded. A built-in widget gets both as it is created (its root declares them) and may read them plainly. Stick to `QtQuick`, `QtQuick.Layouts`, `Quickshell`, `Quickshell.Io` and `Quickshell.Widgets`, `qs.kit.bar` (the pill's text and icons, `BarDetail`), `qs.kit.qs` for the popout blocks ([The contract](#the-contract)), `LiveFile` and `Paths` (`Paths.home`), `qs.kit.motion` for a pill that comes and goes (`DriftReveal`, `Held`) and files in the folder; the bar's other `qs.*` modules are not an interface and may change. A built-in widget lives in the repo and may import them (`qs.bar`, `qs.notifications`: keep awake, the notification list); lint allows that in `Widget.qml` only, the rest of a part stays host-free: its popout (Date's month, Time's timer, Quick Settings' popout) is a file of its folder, and what it needs of the bar comes in as a property (`look`, `notifications: NotifLink`).

**One shape for the built-in widgets:** `Widget.qml` is the wiring only, under ~40 lines: its root is the pill (`<X>Pill.qml`, the drawing), the data is one object (`<X>.qml`, a `QtObject`: what is read, from where, and what it means) declared as `readonly property <X> <x>Data`, and `popout: Component { Popout { look: root.look; <x>: root.<x>Data; active: root.popoutOpen; onOpen: command => root.bar?.launch(command, "…") } }`. The popout takes what it shows as properties and answers with signals; never `widget: root`, a function property or the bar. A widget as small as the template stays one file until it grows.

A built-in widget part (`drift new widget <Name>`) differs from a drop-in only in where its parts are: `part.json` instead of widget.json (`store` is its settings id), `defaults.js` for the defaults, `Settings.qml` as its page ([DEVELOPING.md](PARTS.md#a-parts-folder)).

## Self-contained

A built-in widget is its folder `parts/<id>/` and nothing else, the same as a drop-in: removing the folder removes the widget completely, and adding one needs no edit outside it. Where a widget declares what the bar or the tools must know:

| What | Where |
| --- | --- |
| Its place in the bar | nowhere in the widget: the layout is the user's (`driftBar`, [The layout](#the-layout)); separators and spacers are items there, so there is no bar group to declare. `drift new widget` and Settings → Bar put a new one at the end of its `zone` |
| A program only it (or its family) needs | a file in its folder, named in its part.json `helpers`; `drift install` links it as `~/.local/bin/<name>`. The calendar part's `drift-calendar` (the feed reader Next Meeting and All-Day Events start) is the example; shared JS of that family (`events.js`) sits next to it |
| A program from the distro it runs | its id in its part.json `needs` (`"needs": ["nethogs"]`); the entry in `deps.json` says what it is and how each distro installs it, never who needs it |
| What the bar does with it beyond the contract | a property of its `Widget.qml` root (`barCentre`, `notificationList`, [Widget.qml](#widgetqml)) |
| Where it differs from the contract | its part.json `exceptions` ([The contract](#the-contract)) |

What several parts share is in the core: `kit/` (`kit/bar/duration.js` for Next Meeting and Work Time, `kit/services/outputs.js` for Quick Settings, Sound and the OSD), `surfaces/`, `bin/`. `drift lint` fails on a file outside `parts/` and `tests/` that names a widget's id in quotes or in a `parts/<id>` path; docs may. Its short allowlist (`WIDGET_IDS_ALLOWED` in `bin/drift_lib/lint.py`) gives each entry a reason: the one-time migrations of `migrate.py` name the ids old settings hold; an entry starting `until #<issue>` is a trace still to remove. An entry that excuses nothing any more fails lint.

## Text and icons in the pill

The bar has one text style. Every text in a pill is a `BarText`, every icon a `FamilyIcon` ([Icons](#icons); a bare Material Symbols icon is a `BarIcon`), the dot between groups inside one pill a `BarDot` (`kit/bar`; a drop-in imports `qs.kit.bar`). They take the font, size and rendering from `look` and their colour and weight from a `tone`, one of three:

| Tone | Looks | Allowed for |
| --- | --- | --- |
| `normal` (default) | `look.textColor` (the theme's on-surface), regular weight | everything that is not one of the two below: values, titles, the short form |
| `quiet` | `look.surfaceVariantText` (on-surface-variant), regular weight | a part that only qualifies the value beside it: a unit, the label before a number (CPU, a drive's name), a temperature beside the load, the title beside a countdown; a number held after it dropped below its line; a setting the user picked to be quiet (Date's "muted") |
| `attention` | `look.primary` (the accent), DemiBold, a 2 px line under the text or icon (`BarText`, `BarIcon`: `Tone.marked`) | something needs the user now: a meeting now or near (Next Meeting), overtime (Work Time), low battery (Quick Settings), news that asks for a step (Update News). Never for a state that lasts all day |

**One line.** In a pill every `BarText`, `BarIcon` and `BarDot` is as tall as the pill and centres itself in it (`kit/bar/line.js`), so every text in the bar stands on one baseline and every icon on one centre, however a widget nests them in rows and `BarDetail`s. A widget never places them vertically itself: no `y`, height, vertical padding or alignment, line height, or anchors to the top, bottom, baseline (lint fails on them); it arranges rows around them.

The time is the one exception: drift · Time is bold (`BarText { clock: true }`, Time only: its part.json `exceptions.clock`). A drawn icon (Canvas) takes the same colours with `litColor: Tone.color(look, tone)` (`kit/bar/tone.js`). Colour is never the only sign: attention also changes the weight, draws a 2 px line under the text or icon, and the widget's icon or text says what it is.

`drift lint` holds every pill in the repo to this, built-in widgets and the templates (`drift doctor` the user's drop-ins, which are not the repo): a `Text`, `Label` or `MaterialIcon` in a pill fails, and so does `color`, `opacity` or `font.weight`, `font.bold`, `font.pixelSize`, `font.family` set on a text or an icon (`BarText`, `BarIcon`, `Image`, any `…Icon`, `Glyph`); the message names the component to use. The pill is the widget's `Widget.qml` and, when its root type is a file of the same folder (`DatePill`), that file. A popout is not a pill: one written in `Widget.qml` is a `Component { }` (`property Component popout: Component { … }`), and this check skips everything inside a `Component`; a popout has rules of its own (the popout blocks, [The contract](#the-contract)).

## Icons

The bar has one icon family, chosen in one place: Settings → Bar → Icons, `iconFamily` of drift · Bar, **Drawn** (Drift's own filled icons) or **Material** (Material Symbols, one weight, outlined). The bar puts it into the look (`look.iconFamily`), so every pill follows it and a switch changes all of them at once. A pill never mixes the two.

A built-in widget offers each of its icons in both families with a `FamilyIcon` (`kit/bar/FamilyIcon.qml`): `materialName` is the Material symbol, the drawn icon goes inside it as the child, sized to it, with `litColor: icon.litColor` (the colour of the `tone`). The icon's width and height are the drawn one's in both families, so a switch does not move the pill; it sizes itself from `look` (`Draw.iconSize`, a little under `look.iconSize`), `small: true` for a second icon beside a first. A drawn icon's root is `DrawnIcon` (`kit/bar`), which draws it again when its size or colour changes; its shading, cuts, slashes and line weight are `draw.js`'s.

```qml
FamilyIcon {
    id: icon
    look: root.look
    materialName: "notifications"
    tone: "normal"
    BellIcon { anchors.fill: parent; litColor: icon.litColor }
}
```

Where Material has no equal for a drawn icon (the moon's phases, the VRAM fill), its symbol stands for the thing, not the state; the pill's text carries the number. A drawn icon with new kinds goes into `kit/bar/Glyph.qml` when two widgets share it, else into the part's own folder. `drift lint` fails on a `BarIcon` or a drawn icon in a built-in widget's pill that is not inside a `FamilyIcon`; `tests/qml/barhost/shell.qml` renders every pill in both families and fails on a Material icon in the drawn one or a drawn icon in the Material one. A drop-in may use `FamilyIcon` too; one that keeps a plain `BarIcon` shows it in both. Popouts and settings previews are not pills: they keep the drawn icons.

## Settings.qml

A `DriftPage` from the kit with rows that each name their key. The app hands in the store and the defaults: the page names neither, and has no defaults file.

```qml
import QtQuick
import qs.kit

DriftPage {
    id: page

    DriftCard {
        title: "Text"
        DriftText { page: page; key: "label"; text: "What it shows" }
        DriftToggle { page: page; key: "bold"; text: "Bold" }
        DriftSlider { page: page; key: "hours"; text: "Look ahead"; minimum: 1; maximum: 24; unit: "h" }
        DriftSegments { page: page; key: "style"; text: "Style"; options: [{ label: "Short", value: "short" }, { label: "Long", value: "long" }] }
        DriftNote { text: "A line of explanation." }
    }
}
```

Rows: `DriftToggle` (bool), `DriftText` (string), `DriftSlider` (number: `minimum`, `maximum`, `step`, `unit`), `DriftSegments` and `DriftTiles` (one of `options: [{label, value}]`), `DriftList` (an array of texts), `DriftFolderRow` (a folder, with `files: true` a file), `DriftNote`, cards with `DriftCard { title; description }`. Search in the settings app finds the quoted `text`, `title`, `description`, `hint` and `label` strings of this file. Without `Settings.qml`, the widget's page says it has no settings.

Keep secrets (tokens, calendar URLs) out of `settings.json` if the machine's config is synced anywhere: read them from a file in the folder instead.
