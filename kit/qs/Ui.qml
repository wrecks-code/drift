pragma Singleton
import QtQuick
import Quickshell
import "look.js" as L
import "palette.js" as P
import "scale.js" as S

// The look of the settings app and its pages: colours from the fixed palette
// (DriftSettings.theme, Material roles), sizes at the scale the pages were laid out for, the font
// and motion from Appearance, and the measures of a settings row and card.
Singleton {
    readonly property var roles: DriftSettings.theme
    // A role of the theme, else of the fallback palette (palette.js).
    function role(name) {
        return P.role(roles, name);
    }

    // Motion for small transitions (Appearance, reduce motion included).
    readonly property var motion: DriftSettings.motion

    // Colours
    readonly property color surface: role("surface")
    readonly property color surfaceContainerLowest: role("surface_container_lowest")
    readonly property color surfaceContainer: role("surface_container")
    readonly property color surfaceContainerHigh: role("surface_container_high")
    readonly property color surfaceContainerHighest: role("surface_container_highest")
    readonly property color surfaceText: role("on_surface")
    readonly property color surfaceVariantText: role("on_surface_variant")
    readonly property color primary: role("primary")
    readonly property color onPrimary: role("on_primary")
    readonly property color secondaryContainer: role("secondary_container")
    readonly property color outline: role("outline")
    readonly property color outlineVariant: role("outline_variant")
    readonly property color error: role("error")

    // Sizes: the steps of the scales (scale.js); corners times "Corner rounding".
    readonly property real spaceXXS: S.space.xxs
    readonly property real spaceXS: S.space.xs
    readonly property real spaceSM: S.space.sm
    readonly property real spaceS: S.space.s
    readonly property real spaceM: S.space.m
    readonly property real spaceL: S.space.l
    readonly property real spaceXL: S.space.xl
    readonly property real panelPad: S.pad.panel
    readonly property real popoutPad: S.pad.popout
    readonly property real textS: S.text.s
    readonly property real textM: S.text.m
    readonly property real textL: S.text.l
    readonly property real textXL: S.text.xl
    readonly property real textXXL: S.text.xxl
    readonly property int fontWeightMedium: Font.Medium
    readonly property real iconS: S.icon.s
    readonly property real iconM: S.icon.m
    readonly property real iconL: S.icon.l
    readonly property real iconXL: S.icon.xl
    readonly property real iconButtonSize: Sizes.buttonL
    readonly property real radiusXS: Sizes.radiusXS
    readonly property real radiusS: Sizes.radiusS
    readonly property real radiusM: Sizes.radiusM
    readonly property real radiusL: Sizes.radiusL
    // A pill or a circle (Sizes.pill, Sizes.circle).
    function pill(height, rounding) {
        return Sizes.pill(height, rounding);
    }
    function circle(diameter) {
        return Sizes.circle(diameter);
    }
    readonly property real focusRingWidth: Sizes.ringWidth
    readonly property real focusRingOffset: 3
    // The state layers (palette.js), as opacities of the row's text colour: Colours' levels.
    readonly property real hoverLevel: P.states.hover
    readonly property real pressedLevel: P.states.pressed
    readonly property real selectedLevel: P.states.selected
    readonly property real disabledLevel: P.states.disabled
    readonly property real quietLevel: P.states.quiet
    readonly property real trackLevel: P.states.track
    // A row, tile or entry's fill in its state: Colours.fill on settings pages. An item with a
    // colour of its own (a card's row, a tile) takes StateLayer over it instead.
    function fill(selected, pressed, hovered, onCard) {
        return Colours.fill(selected, pressed, hovered, onCard);
    }
    readonly property string fontFamily: DriftSettings.font
    readonly property string monoFamily: DriftSettings.monoFont

    // A settings row and the card that joins rows
    readonly property real rowPaddingH: spaceL + spaceXS
    readonly property real rowPaddingV: spaceL
    readonly property real rowMinHeight: 56
    readonly property real rowMinHeightTwoLine: 72
    readonly property real rowContentSpacing: spaceL
    // A row's fill, in a card or a group alike.
    readonly property color rowColor: surfaceContainerHigh
    readonly property real groupGap: spaceXXS
    readonly property real groupInnerRadius: radiusXS
    readonly property real groupOuterRadius: radiusM
    readonly property real headingTopGap: spaceS
    readonly property real headingBottomGap: spaceM
    readonly property real buttonGroupCompactThreshold: 200
    // The page's column in a large window, and the widest a line of explanation in it runs: about
    // 90 characters, never the whole column.
    readonly property real contentMaxWidth: 1000
    readonly property real textMaxWidth: 640
    // A slider's track beside its row's label, and the room its value has at least ("128 px"), so
    // the tracks of one card line up.
    readonly property real sliderWidth: 220
    readonly property real sliderValueWidth: 64

    // Bar widgets previewed on a page draw with the Drift bar's look.
    readonly property var barLook: L.drift(roles, fontFamily, motion, DriftSettings.dateLocale, { corner: DriftSettings.cornerScale, mono: monoFamily, timeFormat: DriftSettings.timeFormat })
}
