import QtQuick
import "../../kit/motion"
import "../../kit/bar"

// drift · Network Traffic, drawn: the pill content of the bar widget. Host-free: settings as
// `conf`, the data as `net` (Net.qml), the host's look as `look` (kit/qs/look.js). `coming` and
// `gone` tell the host to make room and to give it back. The short form is the arrows; the numbers
// fold away (`display`, BarDetail).
DriftReveal {
    id: root

    property var conf: ({})
    property var look: ({})
    property Net net: null
    property bool expanded: true

    readonly property real textSize: look.textSize
    readonly property real innerGap: look.pillGapSM
    readonly property real dotGap: look.dotGap

    // Drift motion: comes and goes with the shared style (Appearance page).
    shown: net?.active ?? false
    cfg: look.motion

    component Direction: Row {
        id: dir
        property string direction
        property real rate
        property bool above
        spacing: root.look.pillGapXS
        anchors.verticalCenter: parent.verticalCenter

        FamilyIcon {
            id: arrow
            look: root.look
            materialName: dir.direction === "down" ? "arrow_downward" : "arrow_upward"
            // During the hold-off after traffic drops, the arrow and number turn quiet; the number keeps the real value.
            tone: dir.above ? "normal" : "quiet"
            small: true
            anchors.verticalCenter: parent.verticalCenter

            NetArrow {
                anchors.fill: parent
                direction: dir.direction
                variant: root.conf.arrowStyle
                litColor: arrow.litColor
            }
        }

        BarDetail {
            look: root.look
            expanded: root.expanded
            anchors.verticalCenter: parent.verticalCenter

            Row {
                spacing: dir.spacing

                BarText {
                    look: root.look
                    text: root.net.fmt(dir.rate)
                    horizontalAlignment: Text.AlignRight
                    width: Math.max(implicitWidth, numProbe.implicitWidth)
                    font.features: { "tnum": 1 }
                    tone: dir.above ? "normal" : "quiet"
                    anchors.verticalCenter: parent.verticalCenter
                }

                BarText {
                    look: root.look
                    visible: root.conf.showUnit
                    text: root.net.unitText
                    tone: "quiet"
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }

    // Never empty, not even while hidden: a Row in a hidden slot does not measure again when a
    // child turns visible, so one measured at 0 would keep the pill at 0 for good. Before
    // the first traffic, the download side stands in.
    Row {
        spacing: root.dotGap

        // The top app's icon (setting `showTopApp`): it holds its place while the pill shows, so a
        // change of app swaps the picture and never moves the numbers; the previous one stays
        // while nothing moves.
        TopAppIcon {
            id: topSlot
            look: root.look
            readonly property var want: root.net.topApp
            onWantChanged: if (want !== null)
                app = want
            visible: root.conf.showTopApp === true && app !== null
            anchors.verticalCenter: parent.verticalCenter
        }

        // Down and up come and go with the motion, so the pill's width slides.
        DriftReveal {
            shown: root.net.active ? root.net.downVis : (root.net.downKeep || !root.net.upKeep)
            cfg: root.look.motion
            anchors.verticalCenter: parent.verticalCenter
            Direction {
                direction: "down"
                rate: root.net.downMbps
                above: root.net.downAbove
            }
        }
        DriftReveal {
            shown: root.net.active ? root.net.upVis : root.net.upKeep
            cfg: root.look.motion
            anchors.verticalCenter: parent.verticalCenter
            Direction {
                direction: "up"
                rate: root.net.upMbps
                above: root.net.upAbove
            }
        }
    }

    // After the row: DriftReveal sizes itself by its first child.
    BarText {
        id: numProbe
        look: root.look
        visible: false
        text: "000"
        font.features: { "tnum": 1 }
    }
}
