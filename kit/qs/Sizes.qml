pragma Singleton
import QtQuick
import Quickshell
import "scale.js" as S

// The size scales of every surface and popout (kit/qs/scale.js): corners, text, gaps and
// icons. Radii come times drift · Appearance → "Corner rounding", so a panel needs nothing else.
// A surface that draws at a scale of its own (launcher size, notification size) multiplies the
// step: `Sizes.radiusXL * l.s`. Settings pages read the same steps through `Ui`, bar widgets
// through `look`.
Singleton {
    // "Corner rounding", 0..1: 1 is the designed radius, 0 square corners.
    readonly property real corner: DriftSettings.cornerScale

    // Corners: a small mark's 4 (an app icon's letter tile), a button, small card, popout or menu row's
    // 8, a card or list row's 14 (ListRow: launcher, clipboard, power menu), a bar popout's 20,
    // a panel that stands alone (launcher, clipboard, power menu, prompts) 28.
    readonly property real radiusXS: S.radius.xs * corner
    readonly property real radiusS: S.radius.s * corner
    readonly property real radiusM: S.radius.m * corner
    readonly property real radiusL: S.radius.l * corner
    readonly property real radiusXL: S.radius.xl * corner
    // Round shapes. A pill (button, chip, tab, segment, track, selection bar, the OSD) takes
    // "Corner rounding" like every corner: round ends at 100%, square at 0. `rounding` is for a
    // preview that draws at a rounding of its own. A true circle (avatar, dot, knob, a round icon
    // button, a badge) stays a circle at any rounding. `drift lint` fails on `height / 2` or
    // `width / 2` in a `radius:`, so each round shape says which it is.
    function pill(height, rounding) {
        return height / 2 * (rounding ?? corner);
    }
    function circle(diameter) {
        return diameter / 2;
    }

    // Text
    readonly property real textXS: S.text.xs
    readonly property real textS: S.text.s
    readonly property real textM: S.text.m
    readonly property real textL: S.text.l
    readonly property real textXL: S.text.xl
    readonly property real textXXL: S.text.xxl
    // Display digits: the timer's, large and small.
    readonly property real textDisplay: S.display.l
    readonly property real textDisplayS: S.display.s

    // Gaps, margins, padding
    readonly property real spaceXXS: S.space.xxs
    readonly property real spaceXS: S.space.xs
    readonly property real spaceSM: S.space.sm
    readonly property real spaceS: S.space.s
    readonly property real spaceM: S.space.m
    readonly property real spaceL: S.space.l
    readonly property real spaceXL: S.space.xl
    // Panel edge to content: a panel that stands alone, a popout or menu.
    readonly property real panelPad: S.pad.panel
    readonly property real popoutPad: S.pad.popout

    // The selection ring on thumbnails (Colours.ring; PickRing): a window or workspace
    // picked with the keyboard or under the pointer, the same in the switcher, the overview and on
    // Landing, and the gap between it and the thumbnail's edge.
    readonly property real ringWidth: 2
    readonly property real ringGap: S.space.xs

    // Icons
    readonly property real iconS: S.icon.s
    readonly property real iconM: S.icon.m
    readonly property real iconL: S.icon.l
    readonly property real iconXL: S.icon.xl
    // An app's icon (AppIcon), before a surface's own scale.
    readonly property real appIconS: S.appIcon.s
    readonly property real appIconM: S.appIcon.m
    readonly property real appIconL: S.appIcon.l
    readonly property real appIconXL: S.appIcon.xl

    // A PillButton's height by size (s, m, l) and a dialog button's least width.
    readonly property real buttonS: S.button.s
    readonly property real buttonM: S.button.m
    readonly property real buttonL: S.button.l
    readonly property real dialogButton: S.button.dialog
    // A ListRow's height by size (s, m, l).
    readonly property real rowXS: S.row.xs
    readonly property real rowS: S.row.s
    readonly property real rowM: S.row.m
    readonly property real rowL: S.row.l
    // A bar popout's width (narrow, normal, wide), the gap between its sections.
    readonly property real popoutNarrow: S.popout.narrow
    readonly property real popoutNormal: S.popout.normal
    readonly property real popoutWide: S.popout.wide
    readonly property real popoutSection: S.popout.section
    // A prompt's width (PromptCard: the password dialog, Wi-Fi, Bluetooth).
    readonly property real prompt: S.prompt
    // A popout control's height by size (s, m, l) and a meter's bar.
    readonly property real controlS: S.control.s
    readonly property real controlM: S.control.m
    readonly property real controlL: S.control.l
    readonly property real meter: S.meter
    // A switch's track and knob (off, on), a slider's knob (at rest, pressed), the widest an
    // explanation runs.
    readonly property real toggleWidth: S.toggle.width
    readonly property real toggleHeight: S.toggle.height
    readonly property real toggleKnob: S.toggle.knob
    readonly property real toggleKnobOn: S.toggle.knobOn
    readonly property real knob: S.knob.rest
    readonly property real knobPressed: S.knob.pressed
    readonly property real readable: S.readable
    // How far a window's click-outside area reaches past it (ClickOutside): wider than any
    // row of monitors.
    // size-exempt: how far the click-outside area reaches, past any row of monitors; no size on screen
    readonly property int beyond: 100000

    // Fonts: UI text and the monospaced one for numbers and codes that must not jump
    // (drift · Appearance → Font).
    readonly property string font: DriftSettings.font
    readonly property string mono: DriftSettings.monoFont
}
