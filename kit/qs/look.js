.pragma library
.import "palette.js" as P
.import "scale.js" as S
.import "ui-defaults.js" as UI

// Every key here is part of the widget contract, for drop-in widgets too (docs/WIDGETS.md), so a
// key no built-in widget reads (surface, outline, textXS, iconM, spaceXL, monoFamily)
// stays for them.
// The `look` every kit widget draws with: plain values a host fills from its own theme (the Drift
// bar: drift() below). A widget reads `look.<key>` and nothing from a host directly; a key it needs
// that isn't here is added here first, with a default, and then to every host.
// A colour with alpha: Qt.alpha(look.surfaceText, look.states.selected).
// These defaults are the Drift bar's with an empty theme (what drift() below returns for {}), so
// tests and a bare host measure the bar that runs; their colours are the fallback palette (palette.js).
var defaults = {
    // Text and icons in the bar
    textColor: P.roles.on_surface,  // bar text
    mutedColor: Qt.alpha(P.roles.outline, P.muted), // secondary marks in the bar: dots, outlines (outlineButton); the outline at palette.js' muted level
    // Text and fills on panels and popouts
    surface: P.roles.surface,       // the theme's surface, the bar's own colour (today's digits in Date's month)
    surfaceText: P.roles.on_surface,
    surfaceVariantText: P.roles.on_surface_variant,
    surfaceHigh: P.roles.surface_container_high,       // a raised card
    surfaceHighest: P.roles.surface_container_highest, // a pressed or selected card
    outline: P.roles.outline,       // a ring, a border that must be seen
    primary: P.roles.primary,       // accent
    error: P.roles.error,
    onError: P.roles.on_error,
    // State layers over a surface, as opacities of surfaceText (palette.js: hover, pressed, selected, disabled)
    states: P.states,
    // Sizes: the bar's own measures (30 px pills, text 20 px, font
    // scale 1.2 x 1.45), the rest steps of the scales (scale.js).
    textSize: S.text.l,             // bar text
    iconSize: 26,                   // bar icon: the bar's own measure, scaled with Settings → Bar → Size
    // An app's icon in the bar (tray, window title): scaled with the bar's Size like iconSize.
    // iconL stays the step, so popout rows (ProcList) keep their icons at their text's size.
    barIcon: S.icon.l,
    iconL: S.icon.l,
    textXS: S.text.xs,
    textS: S.text.s,
    textM: S.text.m,
    textL: S.text.l,
    iconS: S.icon.s,
    iconM: S.icon.m,
    pillPadding: S.space.s,         // padding inside a pill, each side
    spaceXXS: S.space.xxs,
    spaceXS: S.space.xs,
    spaceSM: S.space.sm,
    spaceS: S.space.s,
    spaceM: S.space.m,
    spaceL: S.space.l,
    spaceXL: S.space.xl,
    panelPad: S.pad.panel,
    popoutPad: S.pad.popout,
    // Inside a pill: these and the measures below grow with Settings → Bar → Size, like textSize
    // (surfaces/bar/bar/BarLook.qml); the gap* above are for popouts and keep theirs.
    pillScale: 1,                  // Settings → Bar → Size as a factor (1 at Normal): widths the user sets in px grow with it
    pillGapXS: S.space.xs,
    pillGapSM: S.space.sm,
    pillGapS: S.space.s,
    dotGap: 11,                     // text to a status dot (Disk Space, Performance Monitor, Network Traffic)
    gaugeSize: 19,                  // a ring gauge, and the length of a level meter, beside bar text
    meterWidth: 5,                  // a level meter's width
    lineWidth: 3,                   // an underline meter
    // A card or row in a popout list: radius S, times "Corner rounding" (drift() below)
    radiusS: S.radius.s,
    // "Corner rounding", 0..1, for a pill drawn from the look: Sizes.pill(height, look.corner)
    corner: 1,
    dividerWidth: 1,
    // The icon family of the bar's pills (Settings → Bar → Icons): "drawn" or "material" (kit/bar/FamilyIcon.qml)
    iconFamily: "drawn",
    // Fonts
    fontFamily: UI.defaults.font,
    monoFamily: UI.defaults.monoFont, // numbers and codes that must not jump
    fontWeight: 400,                // UI text weight
    mediumWeight: 500,
    renderType: 1,                  // Text.NativeRendering
    renderQuality: -1,              // Text.DefaultRenderTypeQuality
    // Behaviour
    motion: {},                     // Appearance's motion settings + "reduce motion" (M.cfg)
    timeFormat: "",                 // DriftSettings.timeFormat, for kit/bar/clock.js; "" = 24 h
    locale: null                    // weekday and month names (DriftSettings.dateLocale); null = Qt.locale()
};


// The old names, kept for drop-in widgets written for them: deprecated, each one the value
// of its new key (the Sizes names). `drift lint` fails on them inside the repo.
var oldNames = {
    gapXXS: "spaceXXS",
    gapXS: "spaceXS",
    gapSM: "spaceSM",
    gapS: "spaceS",
    gapM: "spaceM",
    gapL: "spaceL",
    gapXL: "spaceXL",
    xsTextSize: "textXS",
    smallTextSize: "textS",
    mediumTextSize: "textM",
    largeTextSize: "textL",
    smallIconSize: "iconS",
    mediumIconSize: "iconM",
    largeIconSize: "iconL",
    cornerRadius: "radiusS"
};

// `look` with the old names filled in from the new ones: a host calls it last, after its own changes.
function withOldNames(look) {
    for (var old in oldNames)
        look[old] = look[oldNames[old]];
    return look;
}
withOldNames(defaults);


// The look in the Drift bar, from the theme roles (DriftSettings.theme), the font and the motion:
// what the bar draws with and what settings pages preview widgets in. `extra`: `corner` ("Corner
// rounding", 0..1), `mono` (the monospaced font) and `timeFormat` (DriftSettings.timeFormat), all optional.
function drift(theme, font, motion, locale, extra) {
    var x = extra || {};
    var corner = typeof x.corner === "number" ? x.corner : 1;
    var role = function (name) {
        return P.role(theme, name);
    };
    return withOldNames(Object.assign({}, defaults, {
        textColor: role("on_surface"),
        mutedColor: Qt.alpha(role("outline"), P.muted),
        surface: role("surface"),
        surfaceText: role("on_surface"),
        surfaceVariantText: role("on_surface_variant"),
        surfaceHigh: role("surface_container_high"),
        surfaceHighest: role("surface_container_highest"),
        outline: role("outline"),
        primary: role("primary"),
        error: role("error"),
        onError: role("on_error"),
        fontFamily: font || defaults.fontFamily,
        monoFamily: x.mono || defaults.monoFamily,
        radiusS: defaults.radiusS * corner,
        corner: corner,
        motion: motion,
        locale: locale || Qt.locale(),
        timeFormat: x.timeFormat || defaults.timeFormat
    }));
}
