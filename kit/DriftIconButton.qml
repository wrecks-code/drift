import QtQuick
import "qs"

// A round icon button on a settings page: IconButton (kit/qs) at the page's size and in its
// quiet icon colour, its tooltip placed by DriftTip (above the scroll area, inside the window).
IconButton {
    id: b

    property real buttonSize: Sizes.buttonM

    height: buttonSize
    iconSize: Ui.iconM
    iconColor: Ui.surfaceVariantText
    showTip: false

    DriftTip {
        shown: (b.hovered || b.activeFocus) && b.text !== ""
        text: b.text
    }
}
