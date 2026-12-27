pragma Singleton
import QtQuick
import Quickshell
import "palette.js" as P

// The colours of every surface and popout: roles of the theme (DriftSettings.theme,
// ~/.config/drift/colors.json) with the fallback palette (palette.js) under them, and one set of
// state layers. A surface sets no colour of its own: text is `Colours.text`, a hovered row
// `Colours.hover`, a picked one `Colours.selected`. Bar widgets get the same through `look`
// (look.js). The settings app's pages read `Ui`, which takes its roles from the same place.
//
// Selection: a fill in lists (`selected`, with the text in DemiBold), a ring on thumbnails
// (`ring`, `Sizes.ringWidth` wide), so a picked window preview keeps its picture.
Singleton {
    id: root

    readonly property var theme: DriftSettings.theme
    function role(name) {
        return P.role(theme, name);
    }

    // Text and icons on a panel
    readonly property color text: role("on_surface")
    readonly property color textSecondary: role("on_surface_variant")
    readonly property color textDisabled: Qt.alpha(text, disabledLevel)
    // Text and icons on a filled `accent` (a primary button, today in the calendar)
    readonly property color onAccent: role("on_primary")
    readonly property color accent: role("primary")
    readonly property color error: role("error")

    // Lines: a divider or a card's border; `outline` where a line must be seen (a field, a ring).
    readonly property color line: Qt.alpha(text, pressedLevel)
    readonly property color outline: role("outline")
    readonly property color outlineVariant: role("outline_variant")
    readonly property color ring: text

    // Surfaces: the shared panel (drift · Appearance: colour, opacity), raised cards on it, the
    // darkening behind a panel and its shadow.
    readonly property color panel: DriftSettings.panel
    readonly property color surface: role("surface")
    readonly property color surfaceHigh: role("surface_container_high")
    readonly property color surfaceHighest: role("surface_container_highest")
    readonly property color scrim: role("scrim")
    readonly property color shadow: role("shadow")

    // State layers: the text colour over the panel (palette.js `states`).
    readonly property real hoverLevel: P.states.hover
    readonly property real pressedLevel: P.states.pressed
    readonly property real selectedLevel: P.states.selected
    readonly property real disabledLevel: P.states.disabled
    readonly property real quietLevel: P.states.quiet
    readonly property real trackLevel: P.states.track
    readonly property color hover: Qt.alpha(text, hoverLevel)
    readonly property color pressed: Qt.alpha(text, pressedLevel)
    readonly property color selected: Qt.alpha(text, selectedLevel)
    // A card or field that rests on the panel: the hover layer, standing still.
    readonly property color card: Qt.alpha(text, hoverLevel)

    // The fill of a row, tile or button in its state, strongest state first. On a card (`onCard`)
    // the state is laid over the card's own layer; elsewhere it is "transparent" at rest.
    // A selected item that is hovered gets the hover step on top, so hover reads on it as well.
    function fill(selected, pressed, hovered, onCard) {
        const base = selected ? selectedLevel : pressed ? pressedLevel : hovered ? hoverLevel : 0;
        const level = (onCard ? hoverLevel : 0) + base + (selected && hovered && !pressed ? hoverLevel : 0);
        return level > 0 ? Qt.alpha(text, level) : "transparent";
    }
}
