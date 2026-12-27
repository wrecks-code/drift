import QtQuick

// The ring of a thumbnail, one look in the switcher, the overview and Landing's side
// cards: `Sizes.ringWidth` wide, `Sizes.ringGap` outside the edge of `target` (a sibling or the
// parent), its corners following the target's `targetRadius`. `picked` (the keys' pick or the one
// under the pointer) is the full ring; `current` (what is shown now: the workspace you are on, the
// one a side screen shows) the same ring at the quiet level. Shape, not colour, and no fade.
Rectangle {
    property Item target: null
    property real targetRadius: 0
    property bool picked: false
    property bool current: false

    anchors.centerIn: target
    width: (target?.width ?? 0) + 2 * (Sizes.ringGap + Sizes.ringWidth)
    height: (target?.height ?? 0) + 2 * (Sizes.ringGap + Sizes.ringWidth)
    radius: targetRadius + Sizes.ringGap + Sizes.ringWidth
    color: "transparent"
    border.width: Sizes.ringWidth
    border.color: Colours.ring
    visible: picked || current
    opacity: picked ? 1 : Colours.quietLevel
}
