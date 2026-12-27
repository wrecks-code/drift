import QtQuick
import "../motion"

// The part of a bar widget's pill that folds away (docs/WIDGETS.md, `display`): the title next to
// a countdown, the numbers next to an icon. The slot hands the widget `expanded` (its display mode,
// the pointer, the popout); the detail slides in and out with the Drift motion, so the neighbours
// move once and "Reduce motion" makes it a fade. A part that uses it says `"display": true` in
// part.json, which puts the "Behaviour → Show" row on its settings page (lint checks both go together).
//   Row { Icon {}  BarDetail { look: root.look; expanded: root.expanded; BarText { … } } }
// The detail is as wide as its content is drawn (`width`), not its `implicitWidth`: a title cut
// short with `width: Math.min(implicitWidth, …)` keeps the whole text's implicitWidth, and the
// pill took that, wide enough to fold on a 2560 px bar.
DriftReveal {
    property var look: ({})
    property bool expanded: true
    default property alias detail: box.data

    shown: expanded
    cfg: look.motion ?? ({})
    // Folding is a reply to the pointer, not a widget leaving on its own: no calm exit.
    leaveScale: 1

    content: Item {
        id: box
        readonly property Item first: children.length > 0 ? children[0] : null
        implicitWidth: first ? first.width : 0
        implicitHeight: first ? first.height : 0
    }
}
