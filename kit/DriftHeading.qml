import QtQuick
import "qs"
import "motion/motion.js" as M

// A card's heading; with `collapsible` a caret folds the card (the heading is a button then).
Item {
    id: root

    property string text: ""
    property bool collapsible: false
    property bool expanded: true
    property real topGap: Ui.headingTopGap
    property real bottomGap: Ui.headingBottomGap
    signal toggleRequested

    width: parent?.width ?? 0
    height: Math.max(label.implicitHeight, collapsible ? caret.height : 0) + topGap + bottomGap
    activeFocusOnTab: collapsible && enabled
    Accessible.role: collapsible ? Accessible.Button : Accessible.StaticText
    Accessible.name: text
    Keys.onPressed: event => {
        if (collapsible && (Press.activates(event))) {
            toggleRequested();
            event.accepted = true;
        }
    }

    Text {
        id: label
        x: Ui.spaceS
        width: parent.width - 2 * Ui.spaceS - (root.collapsible ? caret.width : 0)
        anchors.verticalCenter: parent.verticalCenter
        anchors.verticalCenterOffset: (root.topGap - root.bottomGap) / 2
        text: root.text
        color: Ui.primary
        font.family: Ui.fontFamily
        font.pixelSize: Ui.textM
        font.weight: Ui.fontWeightMedium
        renderType: Text.NativeRendering
        wrapMode: Text.WordWrap
    }

    DriftIcon {
        id: caret
        visible: root.collapsible
        anchors.right: parent.right
        anchors.rightMargin: Ui.spaceS
        anchors.verticalCenter: label.verticalCenter
        name: "expand_more"
        color: Ui.surfaceVariantText
        rotation: root.expanded ? 180 : 0
        Behavior on rotation {
            NumberAnimation {
                duration: M.moveMs(Ui.motion)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: M.microCurve(Ui.motion)
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.collapsible
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggleRequested()
    }

    FocusRing {
        inside: true
        radius: Ui.radiusS
    }
}
