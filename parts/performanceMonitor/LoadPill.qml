import QtQuick
import "../../kit/motion"
import "../../kit/bar"
import "../../kit/bar/tone.js" as Tone

// drift · Performance Monitor, drawn: CPU, GPU (with VRAM) and RAM groups. Host-free: settings
// as `conf`, the data as `load` (Load.qml), the host's look as `look` (kit/qs/look.js). Groups
// come and go with the Drift motion; each carries its leading dot, so the dot leaves with the
// group it separates (`conf.dots` off: not drawn, a small gap stays). `coming` and `gone` tell the host to make room and to give it back.
// Hovering a group picks the popout's tab. The short form keeps each group's load (text labels
// drawn as icons); the temperatures and the VRAM value fold away (`display`, BarDetail).
DriftReveal {
    id: root

    property var conf: ({})
    property var look: ({})
    property Load load: null
    property bool expanded: true

    readonly property real textSize: look.textSize
    readonly property string labels: conf.labels
    // Compact and Expand on hover draw the text labels as icons, so the short form is narrower than
    // the full one and hovering only slides the extras in, the labels never swap.
    readonly property bool useIcons: labels === "icons" || (labels === "text" && conf.display !== "full")
    readonly property string vramStyle: conf.vramStyle
    readonly property bool showVram: load?.showVram ?? false
    // Items are tight (the load slot's spare digit gives the temperature its air), groups get the most.
    readonly property real innerGap: look.pillGapSM
    // Same text-to-dot gap as the dots in drift · Time and Update News.
    readonly property real dotGap: look.dotGap
    readonly property real loadSlot: loadProbe.implicitWidth
    readonly property real tempSlot: tempProbe.implicitWidth

    shown: load?.anyVisible ?? false
    cfg: look.motion

    // The groups in the pill. Once the last one calms down they stay as they were until the pill is
    // gone: it leaves in one piece, and is never empty while its popout holds it.
    readonly property var busy: load?.visibleGroups ?? []
    property var kept: []
    onBusyChanged: if (busy.length > 0)
        kept = busy
    readonly property var groups: busy.length > 0 || !present ? busy : kept

    component Probe: BarText {
        look: root.look
        visible: false
        font.features: { "tnum": 1 }
    }

    // Fixed slots sized to two tabular digits, so changing values don't resize the pill and shift the bar.
    component Value: BarText {
        look: root.look
        font.features: { "tnum": 1 }
        width: Math.max(implicitWidth, root.loadSlot)
        anchors.verticalCenter: parent.verticalCenter
    }

    // Temperatures are secondary: muted.
    component Temp: BarText {
        look: root.look
        font.features: { "tnum": 1 }
        tone: "quiet"
        width: Math.max(implicitWidth, root.tempSlot + leftPadding)
        anchors.verticalCenter: parent.verticalCenter
    }

    component Label: BarText {
        look: root.look
        tone: "quiet"
        anchors.verticalCenter: parent.verticalCenter
    }

    component Dot: BarDot {
        look: root.look
        leftPadding: root.dotGap
        rightPadding: root.dotGap - root.innerGap
        anchors.verticalCenter: parent.verticalCenter
    }

    // The room between two groups. With the dots off the mark is gone and one dot gap stays, so the groups
    // sit closer than with it but never touch.
    component Gap: Item {
        implicitWidth: root.conf.dots ? gapDot.implicitWidth : root.dotGap
        implicitHeight: gapDot.implicitHeight
        anchors.verticalCenter: parent.verticalCenter
        Dot {
            id: gapDot
            visible: root.conf.dots
        }
    }

    // The Material symbol of each hardware kind (Material has no VRAM chip: a memory card).
    readonly property var hwNames: ({ cpu: "memory", ram: "memory_alt", gpu: "developer_board", vram: "sd_card" })

    component Icon: FamilyIcon {
        id: hw
        look: root.look
        property string kind
        materialName: root.hwNames[kind] ?? "memory"
        anchors.verticalCenter: parent.verticalCenter

        HwIcon {
            anchors.fill: parent
            kind: hw.kind
            litColor: hw.litColor
        }
    }

    // The secondary numbers of a group: they fold away in Compact. Gone from the row once folded,
    // so the row's spacing does not stay behind.
    component Numbers: BarDetail {
        look: root.look
        expanded: root.expanded
        visible: present
        anchors.verticalCenter: parent.verticalCenter
    }

    component VramValue: Value {
        width: Math.max(implicitWidth, vramProbe.implicitWidth)
    }

    // The group's top app (setting `showTopApp`).
    component TopIcon: TopAppIcon {
        property string kind
        look: root.look
        app: LoadApps.top[kind].app
        visible: root.conf.showTopApp === true
        anchors.verticalCenter: parent.verticalCenter
    }

    component Head: Item {
        property string kind
        property string label
        visible: root.labels !== "none" || root.useIcons
        implicitWidth: root.useIcons ? hwIcon.width : headLabel.implicitWidth
        implicitHeight: Math.max(hwIcon.height, headLabel.implicitHeight)
        anchors.verticalCenter: parent.verticalCenter

        Icon {
            id: hwIcon
            visible: root.useIcons && parent.kind !== "vram"
            kind: parent.kind
        }

        FamilyIcon {
            id: vramIcon
            look: root.look
            materialName: root.hwNames.vram
            visible: root.useIcons && parent.kind === "vram"
            width: hwIcon.width
            height: hwIcon.height
            anchors.verticalCenter: parent.verticalCenter

            VramChip {
                anchors.fill: parent
                litColor: vramIcon.litColor
            }
        }

        Label {
            id: headLabel
            visible: !root.useIcons
            text: parent.label
        }
    }

    Row {
        spacing: 0

        DriftReveal {
            id: cpuR
            visible: present
            shown: root.groups.includes("cpu")
            cfg: root.look.motion
            anchors.verticalCenter: parent.verticalCenter
            HoverHandler {
                onHoveredChanged: if (hovered)
                    root.load.hoverTab = "cpu"
            }
            Row {
                spacing: root.innerGap
                Head {
                    kind: "cpu"
                    label: "CPU"
                }
                TopIcon {
                    kind: "cpu"
                }
                Value {
                    text: root.load.cpuText
                }
                // No sensor: no temperature, never "0°".
                Numbers {
                    visible: present && root.conf.showTemps && root.load.cpuTempText !== ""
                    Temp {
                        text: root.load.cpuTempText
                    }
                }
            }
        }

        DriftReveal {
            id: gpuR
            visible: present
            shown: root.groups.includes("gpu")
            cfg: root.look.motion
            anchors.verticalCenter: parent.verticalCenter
            HoverHandler {
                onHoveredChanged: if (hovered)
                    root.load.hoverTab = "gpu"
            }
            Row {
                spacing: root.innerGap
                Gap {
                    visible: cpuR.present
                }
                Item {
                    implicitWidth: gpuRow.implicitWidth
                    implicitHeight: gpuRow.implicitHeight
                    anchors.verticalCenter: parent.verticalCenter

                    Row {
                        id: gpuRow
                        spacing: root.innerGap

                        Head {
                            kind: "gpu"
                            label: "GPU"
                            visible: (root.labels !== "none" || root.useIcons) && !(root.showVram && root.vramStyle === "icon")
                        }
                        // Fills with the VRAM in use; Material has no gauge, so it shows the board.
                        FamilyIcon {
                            id: vramFill
                            look: root.look
                            materialName: root.hwNames.gpu
                            visible: root.showVram && root.vramStyle === "icon"
                            anchors.verticalCenter: parent.verticalCenter

                            GpuFill {
                                anchors.fill: parent
                                fraction: root.load.vramFraction
                                litColor: vramFill.litColor
                            }
                        }
                        TopIcon {
                            kind: "gpu"
                        }
                        Value {
                            text: root.load.gpuLoadText
                        }
                        Numbers {
                            visible: present && root.conf.showTemps && root.load.gpuTempText !== ""
                            Temp {
                                text: root.load.gpuTempText
                            }
                        }

                        // VRAM comes and goes inside the GPU group with the Drift motion.
                        DriftReveal {
                            visible: present
                            // Style "value" is only numbers: folded, it leaves with them.
                            shown: root.showVram && root.vramStyle !== "icon" && root.vramStyle !== "underline" && (root.expanded || root.vramStyle !== "value")
                            cfg: root.look.motion
                            anchors.verticalCenter: parent.verticalCenter
                            Row {
                                spacing: root.innerGap
                                RingGauge {
                                    visible: root.vramStyle === "ring" || root.vramStyle === "ringValue"
                                    fraction: root.load.vramFraction
                                    fillColor: Tone.color(root.look, "normal")
                                    width: root.look.gaugeSize
                                    height: width
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                MeterBar {
                                    visible: root.vramStyle === "level"
                                    vertical: true
                                    fraction: root.load.vramFraction
                                    fillColor: Tone.color(root.look, "normal")
                                    width: root.look.meterWidth
                                    height: root.look.gaugeSize
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Numbers {
                                    visible: present && (root.vramStyle === "value" || root.vramStyle === "ringValue")
                                    Row {
                                        spacing: root.innerGap
                                        // Style "value": a second labelled value, a little apart from load and temperature.
                                        Item {
                                            visible: root.vramStyle === "value" && root.labels !== "none"
                                            width: vramHead.implicitWidth + root.innerGap
                                            height: vramHead.implicitHeight
                                            anchors.verticalCenter: parent.verticalCenter

                                            Head {
                                                id: vramHead
                                                x: root.innerGap
                                                kind: "vram"
                                                label: "VRAM"
                                            }
                                        }
                                        VramValue {
                                            text: root.load.vramText
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Style "underline": VRAM fill as a line under the whole GPU group; fades with the motion.
                    Appear {
                        id: underAp
                        shown: root.showVram && root.vramStyle === "underline"
                        cfg: root.look.motion
                    }
                    MeterBar {
                        visible: underAp.present
                        opacity: underAp.o
                        transform: Scale {
                            origin.x: 0
                            xScale: Math.max(0, Math.min(1, underAp.room))
                        }
                        fraction: root.load.vramFraction
                        fillColor: Tone.color(root.look, "normal")
                        width: gpuRow.implicitWidth
                        height: root.look.lineWidth
                        y: gpuRow.implicitHeight - Math.round(height / 2)
                    }
                }
            }
        }

        DriftReveal {
            id: ramR
            visible: present
            shown: root.groups.includes("ram")
            cfg: root.look.motion
            anchors.verticalCenter: parent.verticalCenter
            HoverHandler {
                onHoveredChanged: if (hovered)
                    root.load.hoverTab = "ram"
            }
            Row {
                spacing: root.innerGap
                Gap {
                    visible: cpuR.present || gpuR.present
                }
                Head {
                    kind: "ram"
                    label: "RAM"
                }
                TopIcon {
                    kind: "ram"
                }
                Value {
                    text: root.load.ramText
                }
            }
        }
    }

    // After the row: DriftReveal sizes itself by its first child.
    Probe {
        id: loadProbe
        text: "00%"
    }
    Probe {
        id: vramProbe
        text: root.conf.unit === "gb" ? "00.0G" : "00%"
    }
    Probe {
        id: tempProbe
        // °F reaches three digits (100° = 38 °C).
        text: root.load?.fahrenheit ? "000°" : "00°"
    }
}
