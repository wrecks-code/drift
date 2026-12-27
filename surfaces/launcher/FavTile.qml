import QtQuick
import "kit/qs"

// The tile behind the favourites, the same in its three places: one padding round the row
// it holds or lies under (`content`), the large corner, and a Colours role: the panel where it
// stands alone ("above", "below"), a card on the search field ("inside", `onField`).
Rectangle {
    required property var l
    property Item content: null
    property bool onField: false
    readonly property real pad: Sizes.spaceM * l.s

    width: (content?.width ?? 0) + 2 * pad
    height: (content?.height ?? 0) + 2 * pad
    radius: Sizes.radiusXL * l.s
    color: onField ? Colours.card : Colours.panel
}
