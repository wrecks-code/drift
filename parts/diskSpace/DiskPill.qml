import QtQuick
import "../../kit/motion"
import "../../kit/bar"
import "../../kit/qs"
import "../../kit/bar/tone.js" as Tone

// drift · Disk Space, drawn: the pill content of the bar widget. Host-free: settings as `conf`,
// the data as `disks` (Disks.qml), the host's look as `look` (kit/qs/look.js). `coming` and
// `gone` tell the host to make room and to give it back. The short form is a drive icon per drive;
// name and value fold away (`display`, BarDetail).
DriftReveal {
    id: root

    property var conf: ({})
    property var look: ({})
    property Disks disks: null
    property bool expanded: true

    readonly property real textSize: look.textSize
    // value | ringValue | ring | underline | level
    readonly property string barStyle: conf.style
    // name | iconName | icon
    readonly property string labels: conf.labels
    readonly property real innerGap: look.pillGapSM
    // Same text-to-dot gap as Performance Monitor, Time and Update News.
    readonly property real dotGap: look.dotGap

    shown: disks?.anyVisible ?? false
    cfg: look.motion

    // The drives in the pill. Once the last one goes (below its threshold, unmounted) they stay as
    // they were until the pill is gone, so it is never empty while its popout holds it.
    readonly property var slotIds: disks?.slotIds ?? []
    readonly property var due: slotIds.filter(id => disks.shownFor(disks.byId[id]))
    property var kept: []
    onDueChanged: if (due.length > 0)
        kept = due
    readonly property var drives: due.length > 0 || !present ? due : kept

    component Dot: BarDot {
        look: root.look
        leftPadding: root.dotGap
        rightPadding: root.dotGap - root.innerGap
        anchors.verticalCenter: parent.verticalCenter
    }

    Row {
        spacing: 0

        Repeater {
            id: slots
            // Keyed: a drive that comes or goes leaves the others' reveals as they are.
            model: KeyedModel {
                source: root.slotIds.concat(root.drives.filter(id => !root.slotIds.includes(id)))
                keepLeaving: false
            }

            DriftReveal {
                id: slot
                required property string key
                readonly property string modelData: key
                required property int index
                readonly property var d: root.disks.byId[modelData] ?? null
                visible: present
                shown: root.drives.includes(key)
                cfg: root.look.motion
                anchors.verticalCenter: parent.verticalCenter

                // A dot only when a drive before this one is on screen, so it leaves with the group it separates.
                readonly property bool afterOther: {
                    slots.count;
                    for (let i = 0; i < index; i++) {
                        const it = slots.itemAt(i);
                        if (it && it.present)
                            return true;
                    }
                    return false;
                }

                Row {
                    spacing: root.innerGap

                    Dot {
                        visible: slot.afterOther
                    }

                    Item {
                        implicitWidth: driveRow.implicitWidth
                        implicitHeight: driveRow.implicitHeight
                        anchors.verticalCenter: parent.verticalCenter

                        Row {
                            id: driveRow
                            spacing: root.innerGap

                            // Folded, the icon stands for the drive whatever the labels.
                            FamilyIcon {
                                id: driveIcon
                                look: root.look
                                materialName: ({ hdd: "hard_drive", usb: "usb" })[slot.d?.kind] ?? "storage"
                                tone: root.labels === "icon" ? "normal" : "quiet"
                                visible: root.labels !== "name" || !root.expanded
                                anchors.verticalCenter: parent.verticalCenter

                                DriveIcon {
                                    anchors.fill: parent
                                    kind: slot.d?.kind ?? "ssd"
                                    litColor: driveIcon.litColor
                                }
                            }
                            BarDetail {
                                look: root.look
                                expanded: root.expanded
                                visible: present
                                anchors.verticalCenter: parent.verticalCenter

                                Row {
                                    spacing: root.innerGap

                                    BarText {
                                        look: root.look
                                        visible: root.labels !== "icon"
                                        text: slot.d?.title ?? ""
                                        tone: "quiet"
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    RingGauge {
                                        visible: root.barStyle === "ring" || root.barStyle === "ringValue"
                                        fraction: slot.d?.fraction ?? 0
                                        fillColor: Tone.color(root.look, "normal")
                                        width: root.look.gaugeSize
                                        height: width
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    MeterBar {
                                        visible: root.barStyle === "level"
                                        vertical: true
                                        fraction: slot.d?.fraction ?? 0
                                        fillColor: Tone.color(root.look, "normal")
                                        width: root.look.meterWidth
                                        height: root.look.gaugeSize
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    // Fixed slot, so a changing number doesn't shift the bar.
                                    BarText {
                                        look: root.look
                                        visible: root.barStyle !== "ring"
                                        text: slot.d ? root.disks.valueText(slot.d) : ""
                                        font.features: { "tnum": 1 }
                                        width: Math.max(implicitWidth, slotProbe.implicitWidth)
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }
                        }

                        MeterBar {
                            visible: root.barStyle === "underline" && root.expanded
                            fraction: slot.d?.fraction ?? 0
                            fillColor: Tone.color(root.look, "normal")
                            width: driveRow.implicitWidth
                            height: root.look.lineWidth
                            y: driveRow.implicitHeight - Math.round(height / 2)
                        }
                    }
                }
            }
        }
    }

    // After the row: DriftReveal sizes itself by its first child.
    BarText {
        id: slotProbe
        look: root.look
        visible: false
        text: root.conf.unit === "free" ? "000G" : "00%"
        font.features: { "tnum": 1 }
    }
}
