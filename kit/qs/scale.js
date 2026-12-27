.pragma library

// The size scales: every radius, text size, gap and icon size in Drift is a step of these.
// Surfaces, popouts and the kit read them through the `Sizes` singleton (radii already times the
// "Corner rounding" setting), settings pages through `Ui`, bar widgets through `look` (look.js).
// A preview that draws at its own scale or with a corner value of its own multiplies these plain
// numbers itself. `drift lint` fails on a literal size outside them (`// size-exempt: <why>`).

// Corners, times drift · Appearance → "Corner rounding" (0..1). A pill is half its height, times
// the same setting.
var radius = { xs: 4, s: 8, m: 14, l: 20, xl: 28 };

// Text, px.
var text = { xs: 12, s: 14, m: 17, l: 20, xl: 24, xxl: 34 };
// Display text, px: a number that is the whole point of its popout (the timer's and stopwatch's
// digits), large and a smaller one beside it.
var display = { l: 56, s: 40 };

// Gaps, margins and padding, px.
// sm (6) keeps the dense popouts' gaps between an icon and its text and between rows.
var space = { xxs: 2, xs: 4, sm: 6, s: 8, m: 12, l: 16, xl: 24 };

// The inset from a panel's edge to its content, on the space steps: a panel that stands
// alone (clipboard, power menu's questions, prompts, switcher) and a popout or menu (bar popouts,
// the dock menu, the power menu's list, the launcher's results).
var pad = { panel: space.xl, popout: space.l };

// A panel's Size (its settings page: Small / Normal / Large, key `size`): the factor its
// measures take. A panel whose Normal is larger multiplies it by its own base.
var steps = { small: 0.85, normal: 1, large: 1.2 };

function step(name) {
    return steps.hasOwnProperty(name) ? steps[name] : 1;
}

// Icons (Material Symbols and drawn ones), px. App icons have their own sizes (dock, launcher).
var icon = { s: 16, m: 20, l: 24, xl: 32 };

// An app's icon (AppIcon), px before a surface's own scale: s beside a small card's title,
// m beside a card's title, l a list row's (the launcher's results), xl alone (the launcher's
// most-used apps, a card that is only the icon). Without a picture, the app's first letter at
// `appLetter` of the icon; an emoji or symbol in its place (the calculator's "=") at `appGlyph`.
var appIcon = { s: 22, m: 38, l: 44, xl: 52 };
var appLetter = 0.6;
var appGlyph = 0.77;

// The app icon that stands in for a missing thumbnail (ThumbPlaceholder), a share of the
// thumbnail's shorter side: alone on an empty one, a badge over a picture, filling a row's small
// picture (a file's kind in the clipboard).
var thumbIcon = { alone: 0.4, over: 0.28, row: 0.8 };

// A PillButton's height by its size: s in a dense form, m in popouts and lists, l in a
// prompt's or dialog's buttons (DialogButtons), which are at least `dialog` wide so a pair lines up.
var button = { s: 28, m: 32, l: 40, dialog: 104 };

// A ListRow's height by its size: xs in a long side list that is to fit without scrolling
// (the settings app's pages), s one line in a side list, m two lines there, l a picking
// list's row with a picture or a large icon (launcher, clipboard, power menu).
var row = { xs: 28, s: 44, m: 56, l: 64 };
// A bar popout (kit/qs/PopoutColumn): its width (a widget's `popoutWidth`): narrow for a short
// list or a month, normal, wide for a table or a grid of tiles; the gap between its sections.
var popout = { narrow: 340, normal: 380, wide: 420, section: space.m };
// A prompt's card (the password dialog, Wi-Fi and Bluetooth: PromptCard), px.
var prompt = 440;
// A control's height inside a popout that is not a button or a list row: s a heading or a
// line of a list, m a slider, l a person or a device with a picture, and a text field (DriftInput).
var control = { s: 36, m: 40, l: 48 };
// A meter's bar in a popout (a drive's use, the timer's progress), px.
var meter = 6;
// A switch (DriftSwitch): its track, the knob off and on (or pressed), px.
var toggle = { width: 52, height: 32, knob: 16, knobOn: 24 };
// A slider's knob (SliderTrack): at rest and pressed, px.
var knob = { rest: 18, pressed: 22 };
// The widest an explanation runs (an empty list's, a source's problem), px.
var readable = 320;
