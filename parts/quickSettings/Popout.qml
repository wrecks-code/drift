import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit/bar"
import "../../kit/motion"
import "../../kit/motion/motion.js" as M
import "../../kit/qs"
import "../../kit/launch"
import "../../kit/services" as K
import "../nightLight"
import "quick.js" as Q
import "airplane.js" as AP

// drift · Quick Settings' popout in the Drift bar (left click on the pill): who is logged
// in with settings and power, volume, microphone and brightness, the power profile, the tiles and
// how full the chosen drives are, each section and tile shown and ordered as Quick Settings' page
// says (Status: sections, tiles). Wi-Fi, Bluetooth, the outputs, the inputs and power open their
// own page in the same card; the arrow goes back.
Item {
    id: popout

    // Quick Settings' Status, handed in by its widget. Not typed: the widget is loaded by file://
    // URL, so its Status is a different type from any these files could import.
    property QtObject status: null
    property var strip: null
    // The bar's do not disturb (NotifLink) and keep awake (KeepAwake), handed in by the widget:
    // only its Widget.qml takes the bar's own modules.
    property var notifications: null
    property var keepAwake: null
    // The widget's PowerActions: runs Lock and Suspend, and reports a refusal.
    property var powerRun: null
    // "main" | "wifi" | "bluetooth" | "output" | "input" | "power"
    property string page: "main"

    readonly property alias tileGrid: tiles
    // Edit mode: the tiles switch nothing, each has a remove mark and moves by drag or
    // Ctrl+arrow, the tiles that are off are offered below. Left by "Done" or another page.
    property bool editing: false
    readonly property Item shownPage: page === "main" ? main : sub.item

    // A page change: the leaving page fades out before the next one fades in, and the card
    // keeps the larger of the two heights until the leaving one is gone (nothing is cut); then it
    // slides to the shown page's height. Outside a page change the height follows at once.
    readonly property Item leavingPage: page === "main" ? (subAp.present ? sub.item : null) : (mainAp.present ? main : null)
    // (A page still loading counts as the leaving one's height, not 0.)
    readonly property real targetHeight: Math.max(shownPage ? shownPage.implicitHeight : 0, leavingPage ? leavingPage.implicitHeight : 0)
    // The page the card last came to rest on: a page change is under way while it differs.
    property string settledPage: "main"
    readonly property bool turning: page !== settledPage || leavingPage !== null || heightAnim.running
    property real shownHeight: 0
    onTargetHeightChanged: {
        if (page !== settledPage || leavingPage !== null || heightAnim.running) {
            heightAnim.to = targetHeight;
            heightAnim.restart();
        } else {
            shownHeight = targetHeight;
        }
    }
    onLeavingPageChanged: settle()
    function settle() {
        if (leavingPage === null && !heightAnim.running)
            settledPage = page;
    }
    Component.onCompleted: shownHeight = targetHeight
    NumberAnimation {
        id: heightAnim
        target: popout
        property: "shownHeight"
        duration: M.moveMs(DriftSettings.motion)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: M.sizeCurve(DriftSettings.motion)
        onFinished: popout.settle()
    }

    implicitHeight: shownHeight
    clip: true

    // A command once the popout has gone and let go of the keyboard (the bar's launch): an app gets
    // the keyboard, a screenshot does not catch the popout, a surface can take the keyboard.
    function launch(cmd) {
        if (cmd)
            strip.launch(cmd, "controlcentre");
        else
            strip.closePopout();
    }
    // A page of drift · Settings by its store id ("driftWifi" -> drift · Network), or the app
    // as it was left ("").
    function settings(page) {
        if (page === "")
            strip.launch([Paths.tool("drift"), "settings"], "settings");
        else
            strip.openPage(page);
    }

    // The services Quick Settings shows, held while it is open.
    K.ServiceRef {
        service: K.Network
    }
    K.ServiceRef {
        service: K.Bluetooth
    }
    K.ServiceRef {
        service: K.Audio
    }
    K.ServiceRef {
        service: K.Brightness
    }
    K.ServiceRef {
        service: K.Power
    }
    K.ServiceRef {
        service: K.Peripherals
        active: popout.sectionShown("devices")
    }

    NightLight {
        id: night
    }

    // ---- the tiles page ----

    Appear {
        id: mainAp
        // After the leaving page is gone, not over it.
        shown: popout.page === "main" && !subAp.present
        cfg: DriftSettings.motion
    }

    // The sections in their order (Quick Settings' sectionOrder), each at the height of the shown ones
    // above it; a hidden one leaves no gap. Only a changed order rebuilds anything.
    readonly property string sectionKey: (popout.status?.sections ?? Q.SECTIONS).map(s => s.id).join(",")
    readonly property string tileKey: (popout.status?.tiles ?? Q.TILES).map(t => t.id).join(",")
    function sectionShown(id) {
        const s = (popout.status?.sections ?? []).find(x => x.id === id);
        return !s || s.shown;
    }
    function tileShown(id) {
        const t = (popout.status?.tiles ?? []).find(x => x.id === id);
        return !t || t.shown;
    }
    function opt(key) {
        return popout.status?.conf?.[key] !== false;
    }
    // Whether a tile has something to do on this machine (a VPN profile, a profile daemon, a locker,
    // the part whose action it runs switched on).
    function tileAvailable(id) {
        switch (id) {
        case "vpn":
            return K.Network.vpnProfiles.length > 0;
        case "powerSaver":
            return K.Power.profiles.indexOf("power-saver") >= 0;
        case "lock":
            return !!popout.lockAction;
        case "screenshot":
        case "recording":
            return K.PartsOff.on("screenshots");
        case "clipboard":
        case "wallpaper":
            return K.PartsOff.on(id);
        case "displays":
            return popout.displaysThere && K.PartsOff.on("displays");
        case "streaming":
            return !!popout.streaming.sunshine && popout.streaming.sunshine !== "missing";
        default:
            return true;
        }
    }
    // The tiles shown here, in their order, and the ones that are off but could show (the Add row,
    // in TILES' order).
    readonly property var visibleTiles: popout.tileKey.split(",").filter(id => popout.tileShown(id) && popout.tileAvailable(id))
    readonly property var offTiles: Q.TILES.map(t => t.id).filter(id => !popout.tileShown(id) && popout.tileAvailable(id))
    // Tiles come, go and move with the motion only while they are edited; a change from the
    // settings page lands at once, as before.
    readonly property var tileMotion: editing ? DriftSettings.motion : Object.assign({}, DriftSettings.motion, { instant: true })

    // Edits write what Quick Settings' page writes (`show…`, `tileOrder`), through the one writer
    // and in one write each (quick.js removeTile, addTile, moveTile).
    function writeTiles(pairs) {
        if (pairs.length > 0)
            DriftSettings.setMany(pairs.map(p => ["driftQuickSettings", p[0], p[1]]));
    }
    function removeTile(id) {
        writeTiles(Q.removeTile(id));
    }
    function addTile(id) {
        writeTiles(Q.addTile(popout.status?.conf?.tileOrder, id));
    }
    function moveTile(id, by) {
        writeTiles(Q.moveTile(popout.status?.conf?.tileOrder, visibleTiles, id, by));
    }
    // A tile dropped with its centre at (x, y) in the grid: it takes the place of the shown tile
    // in the cell under that point (the last one past the end).
    function dropTile(id, x, y) {
        const col = x < tiles.cell + Sizes.spaceS / 2 ? 0 : 1;
        const row = Math.max(0, Math.floor(y / tiles.pitch));
        const best = visibleTiles[Math.min(row * 2 + col, visibleTiles.length - 1)];
        if (best === undefined || best === id)
            return;
        const after = visibleTiles.indexOf(id) < visibleTiles.indexOf(best);
        writeTiles([["tileOrder", Q.placeTile(popout.status?.conf?.tileOrder, id, best, after)]]);
    }

    // Airplane mode: which radios were on, kept in ~/.local/state/drift/quickSettings so
    // switching it off after a restart still brings back exactly those.
    readonly property var radios: ({
            wifi: K.Network.wifiEnabled,
            bluetooth: K.Bluetooth.enabled,
            setWifi: on => K.Network.setWifiEnabled(on),
            setBluetooth: on => K.Bluetooth.setEnabled(on)
        })
    property var airplaneSaved: ({})
    readonly property bool airplane: AP.active(airplaneSaved, radios)
    function toggleAirplane() {
        airplaneSaved = AP.toggle(airplaneSaved, radios);
        airplaneFile.setText(JSON.stringify(airplaneSaved) + "\n");
    }
    readonly property StateDir airplaneDir: StateDir {
        part: "quickSettings"
    }
    readonly property FileView airplaneFile: FileView {
        path: popout.airplaneDir.file("airplane.json")
        printErrors: false
        onLoaded: {
            try {
                popout.airplaneSaved = JSON.parse(text()) ?? {};
            } catch (e) {
                popout.airplaneSaved = {};
            }
        }
    }
    // drift-displays is there (the Displays part installed): the Displays tile shows.
    property bool displaysThere: false
    readonly property FileView displaysTool: FileView {
        path: popout.bin("drift-displays")
        printErrors: false
        onLoaded: popout.displaysThere = true
        onLoadFailed: popout.displaysThere = false
    }
    // What drift-streaming sees (the Game Streaming part): {sunshine, clients}; {} while it
    // does not run (the part off), which hides the tile like a missing Sunshine.
    readonly property var streaming: K.StreamingStatus.status
    readonly property var lockAction: (popout.powerRun?.actions ?? []).find(a => a.id === "lock") ?? null

    function global(shortcut) {
        launch(["hyprctl", "dispatch", 'hl.dsp.global("' + shortcut + '")']);
    }
    function bin(name) {
        return Paths.tool(name);
    }

    Item {
        id: main
        width: popout.width
        visible: mainAp.present
        opacity: mainAp.o
        enabled: popout.page === "main"

        readonly property var order: popout.sectionKey.split(",")
        readonly property var items: ({
                user: user,
                sliders: sliders,
                powerProfile: profile,
                tiles: tileSection,
                drives: disks,
                devices: devices
            })
        function yOf(id) {
            let y = 0;
            for (const o of order) {
                if (o === id)
                    return y;
                const it = items[o];
                if (it && it.visible)
                    y += it.height + Sizes.popoutSection;
            }
            return y;
        }
        implicitHeight: {
            let y = 0;
            for (const o of order) {
                const it = items[o];
                if (it && it.visible)
                    y += it.height + Sizes.popoutSection;
            }
            return Math.max(0, y - Sizes.popoutSection);
        }

        UserLine {
            id: user
            objectName: "userLine"
            y: main.yOf("user")
            width: parent.width
            visible: popout.sectionShown("user")
            onSettingsRequested: popout.settings("")
            onPowerRequested: popout.page = "power"
            tilesEditable: tileSection.visible && !popout.editing
            onEditTilesRequested: popout.editing = true
        }

        Column {
            id: sliders
            objectName: "sliders"
            y: main.yOf("sliders")
            width: parent.width
            spacing: Sizes.spaceSM
            readonly property bool brightnessReady: !!popout.status && popout.status.brightnessDevice !== "" && popout.status.brightnessPercent >= 0
            visible: popout.sectionShown("sliders") && (popout.opt("showVolumeSlider") || popout.opt("showMicSlider") || (popout.opt("showBrightnessSlider") && brightnessReady))

            QuickSlider {
                objectName: "sliderVolume"
                width: parent.width
                visible: popout.opt("showVolumeSlider")
                iconName: K.Audio.muted || K.Audio.volume === 0 ? "volume_off" : K.Audio.volume < 0.4 ? "volume_down" : "volume_up"
                value: K.Audio.volume
                maximum: K.Audio.sinkMaxPercent / 100
                muted: K.Audio.muted
                more: true
                accessibleName: "Volume"
                buttonName: K.Audio.muted ? "Unmute" : "Mute"
                enabled: !!K.Audio.sink?.audio
                onMoved: v => K.Audio.setVolume(v * 100)
                onIconTapped: K.Audio.toggleMute()
                onOpened: popout.page = "output"
            }
            QuickSlider {
                objectName: "sliderMic"
                width: parent.width
                visible: popout.opt("showMicSlider")
                iconName: K.Audio.micMuted ? "mic_off" : "mic"
                value: K.Audio.micVolume
                muted: K.Audio.micMuted
                more: true
                accessibleName: "Microphone"
                buttonName: K.Audio.micMuted ? "Unmute microphone" : "Mute microphone"
                enabled: !!K.Audio.source?.audio
                onMoved: v => K.Audio.setMicVolume(v * 100)
                onIconTapped: K.Audio.toggleMicMute()
                onOpened: popout.page = "input"
            }
            QuickSlider {
                objectName: "sliderBrightness"
                width: parent.width
                // DDC answers slowly: shown once the monitor has told its brightness.
                visible: popout.opt("showBrightnessSlider") && sliders.brightnessReady
                iconName: "brightness_medium"
                accessibleName: "Brightness"
                value: Math.max(0, popout.status?.brightnessPercent ?? 0) / 100
                onMoved: v => K.Brightness.setPercent(popout.status.brightnessDevice, Math.max(1, Math.round(v * 100)))
            }
        }

        // Power saver / balanced / performance; only where power-profiles-daemon runs.
        ProfileSwitch {
            id: profile
            objectName: "powerProfile"
            y: main.yOf("powerProfile")
            width: parent.width
            visible: popout.sectionShown("powerProfile") && K.Power.profilesAvailable
            profiles: K.Power.profiles
            profile: K.Power.profile
            holdLine: K.Power.holdLine
            onPicked: p => K.Power.setProfile(p)
        }

        // The tiles in their order (tileOrder), two to a row. The pencil that edits them sits in the
        // top line (UserLine); only in edit mode a row under them holds the hint, "Done" and the
        // tiles that are off, or the pencil when the top line is hidden.
        Column {
            id: tileSection
            objectName: "tiles"
            y: main.yOf("tiles")
            width: parent.width
            spacing: Sizes.spaceS
            visible: popout.sectionShown("tiles") && (tiles.any || popout.offTiles.length > 0)

            // Two to a row, each tile at the cell of its place among the shown ones (a tile that
            // leaves keeps its cell while it fades). In edit mode tiles slide to a new cell and the
            // grid's height follows; otherwise both land at once.
            Item {
                id: tiles
                objectName: "tileGrid"
                readonly property real cell: (popout.width - Sizes.spaceS) / 2
                readonly property real pitch: Sizes.rowL + Sizes.spaceS
                readonly property int lines: Math.ceil(popout.visibleTiles.length / 2)
                readonly property bool any: lines > 0
                width: parent.width
                height: Math.max(0, lines * pitch - Sizes.spaceS)
                visible: any

                Behavior on height {
                    enabled: popout.editing
                    NumberAnimation {
                        duration: M.moveMs(DriftSettings.motion)
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: M.sizeCurve(DriftSettings.motion)
                    }
                }

                // Keyed: a move in edit mode moves the tile, it is not built again.
                Repeater {
                    model: KeyedModel {
                        source: popout.tileKey.split(",")
                        keepLeaving: false
                    }
                    delegate: Loader {
                        id: tileLoader
                        required property string key
                        readonly property string modelData: key
                        // Its place among the shown tiles; -1 while it is off.
                        readonly property int slot: popout.visibleTiles.indexOf(modelData)
                        property int place: 0
                        // Not placed since it was last off: it comes in at its cell, it does not slide there.
                        property bool placed: false
                        property bool jump: false
                        onSlotChanged: {
                            if (slot < 0) {
                                placed = false;
                                return;
                            }
                            jump = !placed;
                            place = slot;
                            placed = true;
                            jump = false;
                        }
                        Component.onCompleted: if (slot >= 0) {
                            place = slot;
                            placed = true;
                        }
                        // Where a drag has taken it, from its cell; back to 0 as it lands in its new one.
                        property point shift: Qt.point(0, 0)
                        x: place % 2 * (tiles.cell + Sizes.spaceS)
                        y: Math.floor(place / 2) * tiles.pitch
                        width: tiles.cell
                        Behavior on x {
                            enabled: popout.editing && !tileLoader.jump
                            NumberAnimation {
                                duration: M.moveMs(DriftSettings.motion)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: M.sizeCurve(DriftSettings.motion)
                            }
                        }
                        Behavior on y {
                            enabled: popout.editing && !tileLoader.jump
                            NumberAnimation {
                                duration: M.moveMs(DriftSettings.motion)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: M.sizeCurve(DriftSettings.motion)
                            }
                        }
                        Behavior on shift {
                            enabled: popout.editing && !tileDrag.active
                            PropertyAnimation {
                                duration: M.moveMs(DriftSettings.motion)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: M.sizeCurve(DriftSettings.motion)
                            }
                        }
                        visible: tileAp.present
                        opacity: tileAp.o
                        scale: tileAp.s
                        z: tileDrag.active ? 1 : 0
                        transform: Translate {
                            x: tileLoader.shift.x
                            y: tileLoader.shift.y
                        }
                        sourceComponent: tileComponents[modelData] ?? null

                        Appear {
                            id: tileAp
                            shown: popout.tileShown(tileLoader.modelData) && popout.tileAvailable(tileLoader.modelData)
                            cfg: popout.tileMotion
                        }
                        Binding {
                            target: tileLoader.item
                            property: "editing"
                            value: popout.editing
                            when: !!tileLoader.item
                        }
                        // A tile that can't be used now can still be removed or moved.
                        Binding {
                            target: tileLoader.item
                            property: "enabled"
                            value: true
                            when: !!tileLoader.item && popout.editing
                        }
                        DragHandler {
                            id: tileDrag
                            target: null
                            enabled: popout.editing
                            onActiveTranslationChanged: if (active)
                                tileLoader.shift = activeTranslation
                            onActiveChanged: {
                                if (active)
                                    return;
                                const s = tileLoader.shift;
                                popout.dropTile(tileLoader.modelData, tileLoader.x + tileLoader.width / 2 + s.x, tileLoader.y + tileLoader.height / 2 + s.y);
                                tileLoader.shift = Qt.point(0, 0);
                            }
                        }
                        // A right click on a tile: its page in drift · Settings.
                        Connections {
                            target: tileLoader.item
                            ignoreUnknownSignals: true
                            function onSettingsRequested() {
                                popout.settings(tileLoader.item.settingsPage);
                            }
                            function onRemoveRequested() {
                                popout.removeTile(tileLoader.modelData);
                            }
                            function onMoveRequested(by) {
                                popout.moveTile(tileLoader.modelData, by);
                            }
                        }
                    }
                }
            }

            Item {
                objectName: "tilesEditRow"
                width: parent.width
                height: Sizes.buttonS
                visible: popout.editing || !popout.sectionShown("user")

                PopoutText {
                    role: "quiet"
                    visible: popout.editing
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - done.width - Sizes.spaceS
                    elide: Text.ElideRight
                    text: "Drag to move · Ctrl+arrow"
                }
                IconButton {
                    objectName: "tilesEditBelow"
                    visible: !popout.editing
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    size: "s"
                    iconName: "edit"
                    text: "Edit tiles"
                    tipAlign: Qt.AlignRight
                    onClicked: popout.editing = true
                }
                PillButton {
                    id: done
                    objectName: "tilesDone"
                    visible: popout.editing
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    size: "s"
                    iconName: "check"
                    text: "Done"
                    onClicked: popout.editing = false
                }
            }

            // The tiles that are off: a click adds one at the end.
            Fold {
                objectName: "tilesAdd"
                width: parent.width
                open: popout.editing
                cfg: DriftSettings.motion
                spacing: Sizes.spaceXS

                PopoutText {
                    role: "quiet"
                    text: popout.offTiles.length > 0 ? "Add" : "Every tile is shown"
                }
                Flow {
                    width: parent.width
                    spacing: Sizes.spaceS

                    Repeater {
                        model: KeyedModel {
                            id: offModel
                            source: popout.offTiles
                        }
                        delegate: DriftReveal {
                            id: offChip
                            required property string key
                            required property bool leaving
                            readonly property var entry: Q.TILES.find(t => t.id === key)
                            shown: !leaving
                            cfg: popout.tileMotion
                            onGone: offModel.done(key)

                            // DriftReveal sizes itself from its content's implicit size, which a
                            // PillButton leaves at 0 (it sets width and height): without these the
                            // chips had no size and the Flow no height.
                            PillButton {
                                objectName: "tileAdd_" + offChip.key
                                implicitWidth: fits
                                implicitHeight: tall
                                size: "s"
                                iconName: offChip.entry?.icon ?? "add"
                                text: offChip.entry?.title ?? offChip.key
                                Accessible.name: "Add " + text
                                enabled: !offChip.leaving
                                onClicked: popout.addTile(offChip.key)
                            }
                        }
                    }
                }
            }
        }

        DriveLine {
            id: disks
            objectName: "drives"
            y: main.yOf("drives")
            width: parent.width
            chosen: popout.status?.disks ?? ""
            threshold: popout.status?.diskThreshold ?? 101
            shown: popout.sectionShown("drives")
        }

        DeviceRows {
            id: devices
            objectName: "devices"
            y: main.yOf("devices")
            width: parent.width
            visible: popout.sectionShown("devices") && K.Peripherals.devices.length > 0
            devices: K.Peripherals.devices
        }
    }

    // ---- the tiles ----

    readonly property var tileComponents: ({
            wifi: wifiTile,
            bluetooth: bluetoothTile,
            vpn: vpnTile,
            nightLight: nightLightTile,
            doNotDisturb: dndTile,
            keepAwake: keepAwakeTile,
            microphone: micTile,
            powerSaver: powerSaverTile,
            screenshot: screenshotTile,
            recording: recordingTile,
            clipboard: clipboardTile,
            wallpaper: wallpaperTile,
            displays: displaysTile,
            streaming: streamingTile,
            lock: lockTile,
            audioOutput: audioOutputTile,
            audioInput: audioInputTile,
            airplane: airplaneTile
        })

    // The output and the input in use: a click switches to the next one (the outputs and
    // inputs picked in drift · Sound, as the pill's icons do), the arrow opens the list.
    Component {
        id: audioOutputTile
        Tile {
            objectName: "tileAudioOutput"
            settingsPage: "driftSound"
            readonly property var node: K.Audio.sink
            iconName: !node ? "volume_off" : K.Audio.muted ? "volume_off" : "volume_up"
            title: "Audio output"
            status: !node ? "No output" : K.Audio.displayName(node) + (K.Audio.muted ? " · Muted" : "")
            on: !!node && !K.Audio.muted
            more: true
            onToggled: {
                if (!popout.status?.switchNext())
                    popout.page = "output";
            }
            onOpened: popout.page = "output"
        }
    }
    Component {
        id: audioInputTile
        Tile {
            objectName: "tileAudioInput"
            settingsPage: "driftSound"
            readonly property var node: K.Audio.source
            iconName: !node || K.Audio.micMuted ? "mic_off" : "mic"
            title: "Audio input"
            status: !node ? "No input" : K.Audio.displayName(node) + (K.Audio.micMuted ? " · Muted" : "")
            on: !!node && !K.Audio.micMuted
            more: true
            onToggled: {
                if (!popout.status?.switchNextInput())
                    popout.page = "input";
            }
            onOpened: popout.page = "input"
        }
    }

    Component {
        id: wifiTile
        Tile {
            objectName: "tileWifi"
            settingsPage: "driftWifi"
            iconName: !K.Network.wifiEnabled ? "wifi_off" : K.Network.wifiIconName
            title: "Wi-Fi"
            status: !K.Network.wifiDevice ? "No adapter" : !K.Network.wifiEnabled ? (popout.airplane ? "Off · Airplane mode" : "Off") : K.Network.wifiConnecting ? "Connecting…" : K.Network.wifiConnected ? K.Network.ssid : K.Network.ethernetConnected ? "On · cable in use" : "Not connected"
            on: K.Network.wifiEnabled
            more: true
            enabled: !!K.Network.wifiDevice && K.Network.wifiHardwareEnabled
            onToggled: K.Network.setWifiEnabled(!K.Network.wifiEnabled)
            onOpened: popout.page = "wifi"
        }
    }
    Component {
        id: bluetoothTile
        Tile {
            objectName: "tileBluetooth"
            settingsPage: "driftBluetooth"
            iconName: !K.Bluetooth.enabled ? "bluetooth_disabled" : K.Bluetooth.connected ? "bluetooth_connected" : "bluetooth"
            title: "Bluetooth"
            status: !K.Bluetooth.available ? "No adapter" : !K.Bluetooth.enabled ? (popout.airplane ? "Off · Airplane mode" : "Off") : K.Bluetooth.connectedDevices.length === 1 ? K.Bluetooth.connectedDevices[0].name : K.Bluetooth.connected ? K.Bluetooth.connectedDevices.length + " connected" : "On"
            on: K.Bluetooth.enabled
            more: true
            enabled: K.Bluetooth.available && K.Bluetooth.adapterState !== "blocked"
            onToggled: K.Bluetooth.setEnabled(!K.Bluetooth.enabled)
            onOpened: popout.page = "bluetooth"
        }
    }
    Component {
        id: vpnTile
        Tile {
            objectName: "tileVpn"
            settingsPage: "driftWifi"
            iconName: K.Network.vpnConnected ? "vpn_lock" : "vpn_key_off"
            title: "VPN"
            status: K.Network.vpnStatus
            on: K.Network.vpnConnected
            more: K.Network.vpnProfiles.length > 1
            enabled: !K.Network.vpnBusy
            // Several profiles: the arrow opens drift · Network, which lists them.
            onToggled: K.Network.vpnConnected ? K.Network.disconnectVpn("") : K.Network.connectVpn(K.Network.vpnTarget.uuid)
            onOpened: popout.settings("driftWifi")
        }
    }
    Component {
        id: nightLightTile
        Tile {
            objectName: "tileNightLight"
            settingsPage: "driftNightLight"
            iconName: "nightlight"
            title: "Night light"
            status: night.active ? "On" : "Off"
            on: night.active
            onToggled: night.toggle()
        }
    }
    Component {
        id: dndTile
        Tile {
            objectName: "tileDoNotDisturb"
            settingsPage: "driftNotifications"
            iconName: popout.notifications?.dndActive ? "do_not_disturb_on" : "notifications"
            title: "Do not disturb"
            status: popout.notifications?.dndStatus ?? ""
            on: popout.notifications?.dndActive ?? false
            // While the screen is shared it is on by itself; the tile then switches it on for good.
            onToggled: popout.notifications?.toggleDnd()
        }
    }
    Component {
        id: airplaneTile
        Tile {
            objectName: "tileAirplane"
            settingsPage: "driftWifi"
            iconName: popout.airplane ? "airplanemode_active" : "airplanemode_inactive"
            title: "Airplane mode"
            status: popout.airplane ? "On · Wi-Fi and Bluetooth off" : "Off"
            on: popout.airplane
            onToggled: popout.toggleAirplane()
        }
    }
    Component {
        id: keepAwakeTile
        Tile {
            objectName: "tileKeepAwake"
            settingsPage: "driftIdle"
            iconName: "coffee"
            title: "Keep awake"
            status: popout.keepAwake?.on ? "On · screens stay on" : "Off"
            on: popout.keepAwake?.on ?? false
            onToggled: popout.keepAwake?.toggle()
        }
    }
    Component {
        id: micTile
        Tile {
            objectName: "tileMicrophone"
            settingsPage: "driftSound"
            readonly property bool present: !!K.Audio.source?.audio
            iconName: K.Audio.micMuted || !present ? "mic_off" : "mic"
            title: "Microphone"
            status: !present ? "No input" : K.Audio.micMuted ? "Muted" : "On"
            on: present && !K.Audio.micMuted
            more: true
            enabled: present
            onToggled: K.Audio.toggleMicMute()
            onOpened: popout.page = "input"
        }
    }
    Component {
        id: powerSaverTile
        Tile {
            objectName: "tilePowerSaver"
            settingsPage: "driftPower"
            iconName: "energy_savings_leaf"
            title: "Power saver"
            status: on ? "On" : "Off"
            on: K.Power.profile === "power-saver"
            onToggled: K.Power.setProfile(on ? "balanced" : "power-saver")
        }
    }
    Component {
        id: screenshotTile
        Tile {
            objectName: "tileScreenshot"
            settingsPage: "driftScreenshots"
            iconName: "screenshot_region"
            title: "Screenshot"
            status: "Region"
            onToggled: popout.launch([popout.bin("drift-screenshot"), "area"])
        }
    }
    Component {
        id: recordingTile
        Tile {
            objectName: "tileRecording"
            settingsPage: "driftScreenshots"
            // Drift's own recording (kit Recorder): its pid while one runs.
            readonly property int pid: K.Recorder.pid
            iconName: on ? "stop_circle" : "screen_record"
            title: "Screen recording"
            status: on ? "Recording" : "Region"
            on: pid > 0
            onToggled: {
                if (on)
                    K.Recorder.stop();
                else
                    popout.launch([popout.bin("drift-record"), "area"]);
            }
        }
    }
    Component {
        id: clipboardTile
        Tile {
            objectName: "tileClipboard"
            settingsPage: "driftClipboard"
            iconName: "content_paste"
            title: "Clipboard"
            status: "History"
            onToggled: popout.global("driftclipboard:toggle-" + (popout.status?.screenName ?? ""))
        }
    }
    Component {
        id: wallpaperTile
        Tile {
            objectName: "tileWallpaper"
            settingsPage: "driftWallpaper"
            iconName: "wallpaper"
            title: "Wallpaper"
            status: "Next picture"
            onToggled: Launch.app([popout.bin("drift-wallpaper"), "next"], "controlcentre")
        }
    }
    Component {
        id: displaysTile
        Tile {
            id: shown
            objectName: "tileDisplays"
            settingsPage: "driftDisplays"
            // drift-displays profiles: the profile in use of the monitors there are. Asked
            // again whenever drift-displays writes what is in effect (a switch kept, a dock).
            property var profiles: ({ in_use: "", label: "Standard", choices: [] })
            iconName: profiles.in_use === "Laptop only" ? "laptop" : "monitor"
            title: "Displays"
            status: profiles.label
            on: profiles.in_use !== ""
            onToggled: Launch.app([popout.bin("drift-displays"), "next"], "controlcentre")

            function read(text) {
                try {
                    const p = JSON.parse(text);
                    if (p && typeof p.label === "string")
                        shown.profiles = p;
                } catch (e) {}
            }
            readonly property bool there: popout.displaysThere
            onThereChanged: if (there)
                ask.running = true
            Component.onCompleted: if (there)
                ask.running = true
            Process {
                id: ask
                command: [popout.bin("drift-displays"), "profiles"]
                stdout: StdioCollector {
                    onStreamFinished: shown.read(text)
                }
            }
            RuntimeDir {
                id: displaysRun
                name: "displays"
            }
            LiveFile {
                path: displaysRun.file("current.lua")
                onRead: if (shown.there)
                    ask.running = true
            }
        }
    }
    // Game streaming: Sunshine on or off, and whether a client is connected; a click starts
    // or stops Sunshine's unit (drift-streaming toggle).
    Component {
        id: streamingTile
        Tile {
            objectName: "tileStreaming"
            settingsPage: "driftStreaming"
            readonly property string sunshine: popout.streaming.sunshine ?? ""
            readonly property int clients: popout.streaming.clients ?? 0
            iconName: clients > 0 ? "cast_connected" : "cast"
            title: "Game streaming"
            status: clients > 0 ? "Client connected" : sunshine === "running" ? "On, waiting" : sunshine === "starting" ? "Starting" : "Off"
            on: sunshine === "running" || sunshine === "starting"
            onToggled: Launch.app([popout.bin("drift-streaming"), "toggle"], "controlcentre")
        }
    }
    Component {
        id: lockTile
        Tile {
            objectName: "tileLock"
            settingsPage: "driftIdle"
            iconName: "lock"
            title: "Lock"
            status: "Screen"
            onToggled: strip.afterClose(() => popout.powerRun?.run(popout.lockAction))
        }
    }

    // ---- a page: loaded while it shows (and while it leaves) ----

    property string subPage: ""
    onPageChanged: {
        if (page !== "main") {
            subPage = page;
            editing = false;
        }
        // From one page to another of the same height (output to input) nothing leaves and
        // nothing slides: it has come to rest at once.
        Qt.callLater(() => {
            if (Math.abs(shownHeight - targetHeight) < 0.5)
                settle();
        });
    }

    Appear {
        id: subAp
        shown: popout.page !== "main" && !mainAp.present
        cfg: DriftSettings.motion
        onPresentChanged: if (!present)
            popout.subPage = ""
    }

    Loader {
        id: sub
        width: popout.width
        active: popout.subPage !== ""
        visible: subAp.present
        opacity: subAp.o
        enabled: popout.page !== "main"
        sourceComponent: ({
                wifi: wifiPage,
                bluetooth: bluetoothPage,
                output: audioPage,
                input: audioPage,
                power: powerPage
            })[popout.subPage] ?? null
    }

    Component {
        id: wifiPage
        WifiPage {
            onBack: popout.page = "main"
            onSettingsRequested: popout.settings("driftWifi")
            onRun: cmd => popout.launch(cmd)
        }
    }
    Component {
        id: bluetoothPage
        BluetoothPage {
            onBack: popout.page = "main"
            onSettingsRequested: popout.settings("driftBluetooth")
        }
    }
    Component {
        id: audioPage
        AudioPage {
            input: popout.subPage === "input"
            onBack: popout.page = "main"
            onSettingsRequested: popout.settings("driftSound")
        }
    }
    Component {
        id: powerPage
        PowerPage {
            screenName: popout.status?.screenName ?? ""
            onBack: popout.page = "main"
            onCloseRequested: strip.closePopout()
            onRunRequested: a => popout.powerRun?.run(a)
            // The popout is gone with its card: a detached command asks for the menu a moment later,
            // once it let go of the keyboard (as the launcher does).
            onMenuRequested: shortcut => popout.global(shortcut)
        }
    }
}
