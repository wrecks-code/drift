import QtQuick
import Quickshell.Widgets
import "scale.js" as S

// The icon in a thumbnail's place: centred in its parent at a share of the parent's
// shorter side (S.thumbIcon): `alone` on an empty thumbnail, `over` a badge on a picture, `row`
// filling a row's small picture. Used by the switcher, the overview, the launcher's side card and
// the clipboard's files.
IconImage {
    property string share: "alone"

    anchors.centerIn: parent
    implicitSize: Math.min(parent?.width ?? 0, parent?.height ?? 0) * (S.thumbIcon[share] ?? S.thumbIcon.alone)
}
