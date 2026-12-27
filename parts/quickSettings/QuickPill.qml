import QtQuick
import "../../kit/bar/draw.js" as Draw
import "../../kit/motion"
import "../../kit/motion/motion.js" as M
import "../../kit/bar"
import "../../kit/qs"
import "../../kit/services"

// drift · Quick Settings, drawn: one icon per group in the chosen order, a number where asked,
// the new output's name after a quick switch. Host-free: settings as `conf`, the data as
// `status` (Status.qml), the host's look as `look`; each icon is a FamilyIcon: drawn, or its Material symbol (look.iconFamily). Right click is the host's (the settings page) on every icon but the volume
// icon, which opens drift · Sound (its quick switch is set there); a middle click mutes (`quickAction()`): the microphone on its icon, the sound everywhere else.
Item {
    id: root

    property var conf: ({})
    property var look: ({})
    property Status status: null

    // Volume: left = next output (or the host's controls with no output at all), right = drift ·
    // Sound (the host opens it).
    signal controlsRequested
    signal soundSettingsRequested

    // The group under the pointer ("" when none), and what a middle click mutes there.
    property string pointed: ""
    readonly property string muteTarget: pointed === "microphone" ? "microphone" : "audio"

    // What a middle click runs with the target (the bar's test swaps it, so it mutes nothing).
    property var mute: target => target === "microphone" ? Audio.toggleMicMute() : Audio.toggleMute()

    function quickAction() {
        mute(muteTarget);
    }

    // The wheel over a group's icon: it changes the value that icon shows, the volume, the
    // microphone or the brightness; over any other icon (the battery) or the gaps, nothing. Returns
    // what it changed ("" for nothing).
    function wheelAt(group, delta) {
        if (group === "microphone") {
            status.wheelMic(delta);
            return "microphone";
        }
        if (group === "brightness") {
            status.wheelBrightness(delta);
            return "brightness";
        }
        if (group === "audio") {
            status.wheelVolume(delta);
            return "audio";
        }
        return "";
    }

    readonly property real drawSize: Draw.iconSize(look)
    readonly property real textSize: look.textSize

    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.PointingHandCursor
        // The wheel changes a value only over the icon that shows it (the groups below): over the
        // rest of the pill it does nothing (docs/WIDGETS.md, Scroll).
        onWheel: wheel => {
            root.wheelAt("", wheel.angleDelta.y);
            wheel.accepted = true;
        }
    }

    Row {
        id: row
        spacing: root.look.pillGapS

        // Keyed: a group that comes or goes leaves the others' delegates (and their
        // reveals) as they are.
        KeyedModel {
            id: groups
            source: root.status?.visibleGroups ?? []
            keepLeaving: false
        }
        Repeater {
            model: groups

            delegate: Item {
                id: group
                required property string key
                readonly property string modelData: key
                readonly property var g: root.status.glyph(modelData)
                readonly property string percentText: root.status.percentText(modelData)
                width: inner.implicitWidth
                height: inner.implicitHeight
                anchors.verticalCenter: parent.verticalCenter

                Row {
                    id: inner
                    spacing: root.look.pillGapXS

                    FamilyIcon {
                        id: groupIcon
                        look: root.look
                        materialName: root.status.materialName(group.modelData)
                        tone: group.g.warn ? "attention" : "normal"
                        width: root.drawSize
                        height: root.drawSize
                        anchors.verticalCenter: parent.verticalCenter

                        Glyph {
                            anchors.fill: parent
                            litColor: groupIcon.litColor
                            kind: group.g.kind
                            level: group.g.level ?? 0
                            value: group.g.value ?? 0
                            variant: group.g.variant ?? ""
                            flag: group.g.flag ?? false
                            busy: group.g.busy ?? false
                            warn: group.g.warn ?? false
                            still: M.reduced(root.look.motion)
                        }
                    }

                    BarText {
                        look: root.look
                        visible: group.percentText !== ""
                        text: group.percentText
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    DriftReveal {
                        visible: group.modelData === "audio" || group.modelData === "microphone"
                        shown: root.status.flashing && root.status.flashGroup === group.modelData
                        cfg: root.look.motion
                        anchors.verticalCenter: parent.verticalCenter

                        BarText {
                            look: root.look
                            text: root.status.flashText
                        }
                    }
                }

                // The volume icon takes the left button (the next output) and the right one
                // (Settings › Sound, where its quick switch is set: part.json exceptions); the
                // microphone icon the left one while inputs are picked to cycle. Every other click
                // goes through to the host. The rest only scroll.
                MouseArea {
                    objectName: "icon:" + group.modelData
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: group.modelData === "audio" || group.modelData === "microphone" || group.modelData === "brightness"
                    acceptedButtons: group.modelData === "audio" ? (Qt.LeftButton | Qt.RightButton) : (group.modelData === "microphone" && root.status.inputCycling ? Qt.LeftButton : Qt.NoButton)
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: {
                        if (containsMouse)
                            root.pointed = group.modelData;
                        else if (root.pointed === group.modelData)
                            root.pointed = "";
                    }
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton)
                            root.soundSettingsRequested();
                        else if (group.modelData === "microphone")
                            root.status.switchNextInput();
                        else if (!root.status.switchNext())
                            root.controlsRequested();
                    }
                    onWheel: wheel => {
                        root.wheelAt(group.modelData, wheel.angleDelta.y);
                        wheel.accepted = true;
                    }
                }
            }
        }
    }
}
