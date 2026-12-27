import QtQuick

// A label and its value on one line in a popout: Weather's days, Work Time's figures. The
// label at the start, the value at the end (right-aligned, tabular figures), and `detail` (an icon,
// a figure) after a label column `labelWidth` wide (0: as wide as the label), so the details of a
// list line up. The value keeps its width; the label elides first.
Item {
    id: vrow

    property string label: ""
    property string value: ""
    property string labelRole: "body"
    property string valueRole: "body"
    property real labelWidth: 0
    property Component detail: null
    // The least height (a list of them at one height).
    property real minHeight: 0

    readonly property real labelColumn: labelWidth > 0 ? labelWidth : labelText.implicitWidth

    width: parent ? parent.width : 0
    implicitHeight: Math.max(labelText.implicitHeight, valueText.implicitHeight, detailLoader.height, minHeight)

    PopoutText {
        id: labelText
        role: vrow.labelRole
        width: Math.min(vrow.labelColumn, valueText.x - Sizes.spaceS)
        anchors.verticalCenter: parent.verticalCenter
        text: vrow.label
        elide: Text.ElideRight
        font.features: { "tnum": 1 }
    }
    Loader {
        id: detailLoader
        x: vrow.labelColumn + Sizes.spaceM
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: vrow.detail
    }
    PopoutText {
        id: valueText
        objectName: "value"
        role: vrow.valueRole
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, vrow.width - vrow.labelColumn - Sizes.spaceS)
        horizontalAlignment: Text.AlignRight
        text: vrow.value
        elide: Text.ElideRight
        font.features: { "tnum": 1 }
    }
}
