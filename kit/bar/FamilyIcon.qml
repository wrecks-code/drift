import QtQuick
import "draw.js" as Draw
import "tone.js" as Tone

// One icon of a bar pill in both families, so Settings → Bar → "Icons" changes every pill at once
// (docs/WIDGETS.md, "Icons"). The drawn icon goes in as the child, sized to this item
// (`anchors.fill: parent`, `litColor: icon.litColor`); `materialName` is the Material Symbols name
// for the same thing. Only the chosen family is visible (`look.iconFamily`: "drawn" or "material").
// The width and height are the drawn icon's, in both families, so the pill does not change size:
// the bar's drawn icon size from `look` (Draw.iconSize), `small` for a second icon beside
// a first; set width and height only for an icon outside the bar.
//   FamilyIcon {
//       id: icon
//       look: root.look
//       materialName: "notifications"
//       BellIcon { anchors.fill: parent; litColor: icon.litColor }
//   }
Item {
    id: fi

    property var look: ({})
    property string tone: "normal"
    property string materialName: ""
    property bool small: false

    implicitWidth: Draw.iconSize(look, small)
    implicitHeight: implicitWidth

    readonly property bool material: (look.iconFamily ?? "drawn") === "material"
    // The colour of the tone, for the drawn child.
    readonly property color litColor: Tone.color(look, tone)

    default property alias drawn: holder.data

    Item {
        id: holder
        anchors.fill: parent
        visible: !fi.material
    }

    BarIcon {
        objectName: "material"
        anchors.centerIn: parent
        visible: fi.material
        look: fi.look
        name: fi.materialName
        tone: fi.tone
    }
}
