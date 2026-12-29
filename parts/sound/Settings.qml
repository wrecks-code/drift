import QtQuick
import "../../kit"
import "../../kit/qs"
import "../../kit/services"
import "../../kit/services/audio.js" as A
import "../../kit/services/outputs.js" as Outputs
import "defaults.js" as D
import "quickSwitch.js" as QS
import "quietMics.js" as Q
import "../../kit/qs/settings.js" as DS
import "../quickSettings/defaults.js" as QD

// Sound: which output and input play and how loud (PipeWire), which
// devices Drift's lists offer, and the quick switch of Quick Settings' volume and microphone icons
// (quickSwitch.js). The hidden list is hiddenOutputDeviceNames and
// hiddenInputDeviceNames in Drift's session.json (DriftSession).
DriftPage {
    id: page
    store: "driftSound"
    defaults: D.defaults

    // The quick switch has only two users, both of Quick Settings and both off by default: its
    // microphone icon and the audio input tile. The card shows while one of them is on.
    readonly property var quickConf: DS.read(DriftSettings.store("driftQuickSettings"), QD.defaults)
    readonly property bool micSwitchUsed: quickConf.showMicIcon || (quickConf.showTiles && quickConf.showTileAudioInput)

    // A property: children of the page are laid out as rows.
    readonly property ServiceRef audioRef: ServiceRef {
        service: Audio
    }

    component DeviceList: Repeater {
        id: list
        required property bool outputs
        readonly property string hiddenKey: outputs ? "hiddenOutputDeviceNames" : "hiddenInputDeviceNames"
        readonly property var hidden: DriftSession.value(hiddenKey, [])
        readonly property var current: outputs ? Audio.sink : Audio.source

        model: {
            Audio.deviceRevision;
            return A.devices(Audio.nodes, outputs, [], false);
        }

        delegate: DriftRow {
            id: row
            required property var modelData
            readonly property bool inUse: modelData === list.current
            readonly property bool listed: !list.hidden.includes(modelData.name)

            width: parent?.width ?? 0
            iconName: list.outputs ? Outputs.materialIcon(Outputs.kind(modelData, Audio.deviceForms)) : "mic"
            iconColor: inUse ? Ui.primary : Ui.surfaceVariantText
            text: A.displayName(modelData)
            description: inUse ? "In use" : listed ? "" : "Left out of Drift's lists (Advanced)"
            clickable: !inUse
            onClicked: list.outputs ? Audio.setSink(modelData) : Audio.setSource(modelData)

            DriftIcon {
                visible: row.inUse
                name: "check"
                size: Ui.iconL
                color: Ui.primary
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    // Which devices Quick Settings and the quick switch offer.
    component OfferList: Repeater {
        id: offers
        required property bool outputs
        readonly property string hiddenKey: outputs ? "hiddenOutputDeviceNames" : "hiddenInputDeviceNames"
        readonly property var hidden: DriftSession.value(hiddenKey, [])

        model: {
            Audio.deviceRevision;
            return A.devices(Audio.nodes, outputs, [], false);
        }

        delegate: DriftToggleRow {
            required property var modelData
            width: parent?.width ?? 0
            iconName: offers.outputs ? Outputs.materialIcon(Outputs.kind(modelData, Audio.deviceForms)) : "mic"
            iconColor: Ui.surfaceVariantText
            text: "Offer " + A.displayName(modelData)
            checked: !offers.hidden.includes(modelData.name)
            enabled: DriftSession.writable
            onEdited: on => DriftSession.set(offers.hiddenKey, on ? offers.hidden.filter(n => n !== modelData.name) : offers.hidden.concat([modelData.name]))
        }
    }

    // The quick switch's lists (quickSwitch.js): picked first, in their order, then every other
    // device Drift's lists offer.
    function live(nodes) {
        return nodes.map(n => ({ name: n.name, label: A.displayName(n) }));
    }
    readonly property var outputRows: {
        Audio.deviceRevision;
        return QS.rows(v("outputSwitch"), live(Audio.sinks));
    }
    readonly property var inputRows: {
        Audio.deviceRevision;
        return QS.rows(v("inputSwitch"), live(Audio.sources));
    }
    function saveRows(outputs, rows) {
        set(outputs ? "outputSwitch" : "inputSwitch", QS.save(rows, outputs));
    }

    readonly property var quietRows: Q.rows(v("whileRecording"), DriftSession.value("recordingApps", []), Audio.recordingApps)

    // "Stay as it is" and every input; a stored one that is not connected keeps its place.
    function micOptions(input) {
        const list = inputRows.map(r => ({ label: r.label, value: r.name }));
        if (input !== "" && !list.some(r => r.value === input))
            list.push({ label: input + " (not connected)", value: input });
        return [{ label: "Stays as it is", value: "" }].concat(list);
    }

    component SwitchList: DriftReorderList {
        id: switchList
        required property bool outputs
        required property DriftCard card
        readonly property var rows: outputs ? page.outputRows : page.inputRows

        width: parent?.width ?? 0
        model: rows
        resets: page.resets
        resetKeys: [outputs ? "outputSwitch" : "inputSwitch"]
        onReordered: indices => page.saveRows(outputs, indices.map(i => rows[i]))

        delegate: DriftReorderRow {
            id: switchRow
            required property var modelData
            readonly property var node: (switchList.outputs ? Audio.sinks : Audio.sources).find(n => n.name === modelData.name) ?? null

            reorderList: switchList
            rowColor: switchList.card.rowColor
            text: modelData.label
            description: !modelData.connected ? "Not connected right now" : (node && node === (switchList.outputs ? Audio.sink : Audio.source) ? "In use" : "Connected")
            iconName: switchList.outputs ? Outputs.materialIcon(Outputs.kind(node ?? modelData, Audio.deviceForms)) : "mic"
            iconColor: modelData.on ? Ui.primary : Ui.surfaceVariantText
            textColor: modelData.on ? Ui.surfaceText : Ui.surfaceVariantText
            toggle: rowSwitch

            DriftSwitch {
                id: rowSwitch
                anchors.verticalCenter: parent.verticalCenter
                text: switchRow.modelData.label
                checked: switchRow.modelData.on
                onToggled: isChecked => switchRow.store({ on: isChecked })
            }
            function store(what) {
                page.saveRows(switchList.outputs, switchList.rows.map(r => r.name === modelData.name ? Object.assign({}, r, what) : r));
            }

            // The microphone that comes along with this output.
            below: DriftSelectRow {
                objectName: "outputMic"
                visible: switchList.outputs && switchRow.modelData.on
                width: parent.width
                paddingH: 0
                iconName: "mic"
                iconColor: Ui.surfaceVariantText
                text: "Microphone"
                options: page.micOptions(switchRow.modelData.input)
                value: switchRow.modelData.input
                fallbackValue: ""
                onEdited: v => switchRow.store({ input: v })
            }
        }
    }

    component Level: DriftSliderRow {
        id: level
        required property bool outputs
        readonly property var node: outputs ? Audio.sink : Audio.source

        width: parent?.width ?? 0
        visible: !!node?.audio
        text: outputs ? "Volume" : "Microphone level"
        maximum: outputs ? Audio.sinkMaxPercent : 100
        unit: "%"
        value: Math.round((outputs ? Audio.volume : Audio.micVolume) * 100)
        onEdited: v => outputs ? Audio.setVolume(v) : Audio.setMicVolume(v)
    }

    DriftCard {
        title: "Output"
        description: "Click one to play through it"

        Level { outputs: true }
        DriftSegmentsRow {
            id: headsetMode
            readonly property var card: Audio.headset
            readonly property string codec: card ? (card.active === "music" ? (card.activeCodec || card.music.codec) : card.music.codec) : ""

            width: parent?.width ?? 0
            visible: !!card
            text: "Headset"
            description: card?.active === "calls" ? "Calls: the headset's microphone is on, sound is in call quality" : "Music: best sound" + (codec ? " (" + codec + ")" : "") + ", the microphone is off"
            model: ["Music", "Calls"]
            values: ["music", "calls"]
            value: card?.active ?? "music"
            onEdited: v => Audio.setHeadsetMode(v)
        }
        DeviceList { id: outputDevices; outputs: true }
        DriftEmpty {
            visible: outputDevices.count === 0
            iconName: "volume_off"
            text: "No speaker or headphones found"
        }
        DriftToggle {
            page: page
            key: "switchToBluetooth"
            text: "Switch to Bluetooth headphones when they connect"
            description: "And back when they disconnect, unless you picked another meanwhile"
        }
    }

    DriftCard {
        title: "Input"
        description: "Click one to record from it"

        Level { outputs: false }
        DeviceList { id: inputDevices; outputs: false }
        DriftEmpty {
            visible: inputDevices.count === 0
            iconName: "mic_off"
            text: "No microphone found"
        }
    }

    DriftCard {
        id: outputSwitchCard
        title: "Quick switch"
        description: "A click on the volume icon goes to the next one switched on"

        SwitchList {
            outputs: true
            card: outputSwitchCard
        }
    }

    DriftCard {
        id: inputSwitchCard
        visible: page.micSwitchUsed
        title: "Microphone quick switch"
        description: "A click on the microphone icon goes to the next input switched on"

        SwitchList {
            outputs: false
            card: inputSwitchCard
        }
    }

    // The system sounds, and the apps that play or record now, each with its own volume; Quick
    // Settings' sound pages have the apps too. Streams of one app are one row.
    DriftCard {
        title: "Apps"
        description: "System sounds, and what plays or records right now"

        DriftSystemSounds {
            text: "System sounds"
            description: "Notifications and other programs' alerts"
        }
        Repeater {
            model: Audio.playingApps.concat(Audio.recordingApps)
            delegate: DriftSliderRow {
                id: appRow
                required property var modelData
                readonly property bool muted: Audio.appMuted(modelData)
                objectName: "app-" + modelData.key
                width: parent?.width ?? 0
                text: modelData.name
                description: (modelData.input ? "Recording" : "Playing") + (muted ? "  ·  Muted" : "")
                maximum: 100
                unit: "%"
                value: Math.round(Audio.appVolume(modelData) * 100)
                onEdited: v => Audio.setAppVolume(modelData, v)

                DriftIconButton {
                    iconName: appRow.muted ? (appRow.modelData.input ? "mic_off" : "volume_off") : (appRow.modelData.input ? "mic" : "volume_up")
                    text: appRow.muted ? "Unmute" : "Mute"
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: Audio.toggleAppMute(appRow.modelData)
                }
            }
        }
    }

    // One row per app that records now or did lately; the rules are quietMics.js.
    DriftCard {
        title: "While an app records"
        description: "Dictate in one app without your call hearing it"

        Repeater {
            model: page.quietRows
            delegate: DriftSelectRow {
                required property var modelData
                objectName: "quiet-" + modelData.key
                width: parent?.width ?? 0
                iconName: modelData.role === "leads" ? "mic" : modelData.role === "quiet" ? "mic_off" : "mic_none"
                iconColor: modelData.role !== "" ? Ui.primary : Ui.surfaceVariantText
                text: modelData.name
                options: [
                    { label: "Nothing changes", value: "" },
                    { label: "Silences others", value: "leads" },
                    { label: "Goes silent", value: "quiet" }
                ]
                value: modelData.role
                fallbackValue: ""
                onEdited: role => page.set("whileRecording", Q.withRole(page.v("whileRecording"), modelData, role))
            }
        }
        DriftEmpty {
            visible: page.quietRows.length === 0
            iconName: "mic"
            text: "Apps show here once they have used the microphone"
        }
        DriftNote {
            readonly property bool leads: page.quietRows.some(r => r.role === "leads")
            readonly property bool quiet: page.quietRows.some(r => r.role === "quiet")
            visible: leads !== quiet
            text: leads ? "Pick the apps that go silent" : "Pick the app that silences the others"
        }
    }

    DriftCard {
        title: "More"
        DriftAction {
            iconName: "tune"
            text: "Volume Control"
            description: "Per-app volume, every device profile and level (pavucontrol)"
            command: ["pavucontrol"]
        }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false
        description: "The devices Quick Settings and the quick switch offer"

        OfferList { outputs: true }
        OfferList { outputs: false }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftQuickSettings"; description: "The quick switch of outputs and inputs" }
        DriftLink { to: "driftOsd" }
        DriftLink { to: "driftPrivacyIndicator" }
        DriftLink { to: "driftScreenshots"; description: "Record sound with a screen recording" }
    }
}
