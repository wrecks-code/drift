import QtQuick
import Quickshell
import Quickshell.Io
import "kit/qs"
import "kit/qs/look.js" as L
import "kit/services" as Svc
import qs
import qs.bar
import "parts/bar/defaults.js" as BarD
import "parts/nextMeeting/defaults.js" as MeetD
import "parts/media/defaults.js" as MediaD
import "parts/voiceCall/defaults.js" as CallD
import "parts/quickSettings/defaults.js" as QuickD
import "parts/quickSettings/quick.js" as QuickQ
import "kit/qs/settings.js" as QuickDS
import qs.notifications

// Headless test: the Drift bar's content (BarStrip, Slot, PopoutCard) without its windows, so
// nothing appears on the desktop. `drift test` links every file of surfaces/bar in next to this
// folder's files and runs it with a layout without the tray (that would register on the session
// bus).
ShellRoot {

    TestRun {
        id: run
        // Each step waits for its condition; past this it runs anyway, so its checks fail.
        patience: 20000
    }
    Item {
        id: t
        property var editor: null
        property var mediaA: null
        property var mediaB: null
        // A popout's window on the headless sway, made at the end: its Binding sets popoutMapped.
        property var popLayer: null
        Component {
            id: popLayerComp
            PopoutLayer {}
        }

        // The power profiles' Segments alone, at Quick Settings' width and at a narrow one.
        Segments {
            id: segProbe
            width: Sizes.popoutWide - 2 * Sizes.popoutPad
            current: "balanced"
            model: [{ key: "power-saver", label: "Power saver", icon: "energy_savings_leaf" }, { key: "balanced", label: "Balanced", icon: "balance" }, { key: "performance", label: "Performance", icon: "speed" }]
        }
        // Each segment's space before its content and after it, rounded to 0.1 px.
        function segmentGaps(g) {
            const out = [];
            for (const c of g.children[g.children.length - 1].children) {
                const content = t.byName(c, "segmentContent");
                if (content)
                    out.push([Math.round(content.x * 10) / 10, Math.round((c.width - content.x - content.width) * 10) / 10]);
            }
            return out;
        }
        function gapsEven(gaps) {
            const all = [].concat(...gaps);
            return gaps.length > 0 && Math.max(...all) - Math.min(...all) <= 1.5; // the place and the label's width are each rounded, how much depends on the font
        }

        // What the stand-ins on PATH wrote ($HOME/calls.log), read with cat at most every 250 ms
        // while a step waits on it.
        property string calls: ""
        property real callsReadAt: 0
        Process {
            id: callsRead
            command: ["cat", Quickshell.env("HOME") + "/calls.log"]
            stdout: StdioCollector {
                onStreamFinished: t.calls = text
            }
        }
        function called(what) {
            if (!callsRead.running && Date.now() - callsReadAt >= 250) {
                callsReadAt = Date.now();
                callsRead.running = true;
            }
            return calls.includes(what);
        }

        // Quick Settings' tiles edited in the popout write what its settings page writes,
        // and the page (which reads the store with DS.value, Settings.qml) then shows the same.
        function tileEdit(cc) {
            const store = () => DriftSettings.store("driftQuickSettings");
            const page = () => QuickDS.read(store(), QuickD.defaults);
            // The widget's conf follows the store; here it was set by hand above.
            const sync = () => cc.status.conf = Object.assign({}, cc.status.conf, store());
            const edit = t.byName(cc, "tilesEdit");
            t.check("quick settings: the Edit tiles pencil sits in the top line and costs the tiles no row", !!edit && edit.text === "Edit tiles" && shows(cc, edit, 0) && !!t.byName(cc, "userLine").visible && !t.byName(cc, "tilesEditRow").visible, [!!edit && edit.visible, t.byName(cc, "tilesEditRow").visible]);
            edit.clicked();
            const wifi = t.byName(cc, "tileWifi");
            const mark = t.byName(wifi, "tileRemove");
            t.check("quick settings: edit mode reads by the remove marks and Done", !edit.visible && t.byName(cc, "tilesEditRow").visible && t.byName(cc, "tilesDone").visible && mark.visible && wifi.editing, [edit.visible, mark.visible]);
            let toggled = 0;
            wifi.toggled.connect(() => toggled++);
            wifi.tapAt(20);
            t.check("quick settings: in edit mode a tile switches nothing", toggled === 0);
            const w = DriftSettings.writes;
            mark.clicked();
            sync();
            t.check("quick settings: removing a tile writes its show key as the page does, in one write", store().showTileWifi === false && page().showTileWifi === false && DriftSettings.writes === w + 1 && cc.visibleTiles.indexOf("wifi") < 0, [store().showTileWifi, DriftSettings.writes - w]);
        }
        // Whether an item shows: it and every parent up to the card visible and not transparent, it
        // and its first `sized` parents with a size (this suite has no window, so positioners do
        // not lay out and places are not checked). A DriftReveal sizes itself from its content.
        function shows(cc, it, sized) {
            let n = 0;
            for (let p = it; p && p !== cc; p = p.parent, n++)
                if (!p.visible || p.opacity === 0 || (n <= sized && (p.width <= 0 || p.height <= 0)))
                    return false;
            return !!it;
        }
        function tileAddReady(cc) {
            const fold = t.byName(cc, "tilesAdd");
            const add = t.byName(cc, "tileAdd_wifi");
            return !!fold && !fold.moving && !!add && !cc.turning;
        }
        function tileEditAdd(cc) {
            const store = () => DriftSettings.store("driftQuickSettings");
            const page = () => QuickDS.read(store(), QuickD.defaults);
            const sync = () => cc.status.conf = Object.assign({}, cc.status.conf, store());
            const add = t.byName(cc, "tileAdd_wifi");
            // The chip, its holder, the clip and the DriftReveal the Flow places.
            const r = shows(cc, add, 3);
            // Pressed where it shows, as a pointer would: a chip with no size or outside the card fails here.
            t.check("quick settings: the tile just removed is offered as a chip that shows in the card", r && cc.offTiles.indexOf("wifi") >= 0, [add.width, add.height, add.parent.parent.parent.width, add.parent.parent.parent.height]);
            const w = DriftSettings.writes;
            if (r)
                add.clicked();
            sync();
            const order = QuickQ.tiles(page().tileOrder);
            t.check("quick settings: adding it back shows it at the end: its show key and the whole tileOrder, as the page writes them", page().showTileWifi === true && Array.isArray(store().tileOrder) && store().tileOrder.length === QuickQ.TILES.length && order[order.length - 1] === "wifi" && cc.visibleTiles[cc.visibleTiles.length - 1] === "wifi" && DriftSettings.writes === w + 1, [store().tileOrder, DriftSettings.writes - w]);
            const first = cc.visibleTiles[0], second = cc.visibleTiles[1];
            t.byName(cc, "tile" + first[0].toUpperCase() + first.slice(1)).moveRequested(1);
            sync();
            const moved = QuickQ.tiles(page().tileOrder);
            t.check("quick settings: moving a tile a place writes tileOrder, the page's order is the popout's", cc.visibleTiles[0] === second && cc.visibleTiles[1] === first && moved.filter(id => cc.visibleTiles.indexOf(id) >= 0).join() === cc.visibleTiles.join(), [first, second, cc.visibleTiles.join()]);
            t.byName(cc, "tilesDone").clicked();
            const edit = t.byName(cc, "tilesEdit");
            t.check("quick settings: Done leaves edit mode, the row under the tiles goes", !cc.editing && !t.byName(cc, "tileWifi").editing && edit.visible && !t.byName(cc, "tilesEditRow").visible);
            DriftSettings.setMany([["driftQuickSettings", "showTileWifi", undefined], ["driftQuickSettings", "tileOrder", undefined]]);
            cc.status.conf = Object.assign({}, cc.status.conf, { showTileWifi: true, tileOrder: "" });
        }

        // Time's timer and alarm, the one the bar's widgets share (parts/time/Timers.qml).
        function timers() {
            return t.slotOf(strip.sections[1], "time").pill.timers;
        }

        // Keep awake's hold, as Quick Settings' widget has it (parts/quickSettings/KeepAwake.qml).
        function keepAwake() {
            return t.slotOf(strip.sections[2], "quickSettings").pill.keepAwake;
        }

        // The heights of an item, one sample a frame or so while it runs (a page change).
        Timer {
            id: sampler
            property var item: null
            property var seen: []
            interval: 8
            repeat: true
            onTriggered: seen.push(item.implicitHeight)
        }
        // Whether a list of heights goes one way from a to b, through several values in between.
        function oneWay(hs, a, b) {
            const down = b < a;
            const inner = hs.filter(h => h !== a && h !== b);
            const steady = hs.every((h, i) => i === 0 || (down ? h <= hs[i - 1] : h >= hs[i - 1]));
            const within = hs.every(h => h <= Math.max(a, b) + 0.5 && h >= Math.min(a, b) - 0.5);
            return steady && within && new Set(inner).size >= 3;
        }
        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        // Each step: [ms, fn] runs fn after ms; [cond, fn] runs fn once cond() holds (checked every
        // 50 ms), or after 20 s so the check in fn fails. A fixed wait for an animation to end
        // flakes when other test runs load the machine; a pass goes on at once.

        // What the popouts' controls do with each key, to compare them.
        property var keyTables: ({})
        // A slider's steps for Right, Up, Left, Down as a share of its maximum, then Home and End.
        function sliderKeys(sl) {
            if (!sl || typeof sl.target !== "function")
                return null;
            const r = v => Math.round(v * 1000) / 1000;
            return JSON.stringify([Qt.Key_Right, Qt.Key_Up, Qt.Key_Left, Qt.Key_Down].map(k => r((sl.target(k) - sl.value) / sl.maximum)).concat([Qt.Key_Home, Qt.Key_End].map(k => r(sl.target(k) / sl.maximum))));
        }
        // "ok" when Left and Right step by one inside the row and Home and End go to its ends.
        function segmentKeys(g) {
            if (!g || typeof g.target !== "function" || g.model.length < 2)
                return null;
            const n = g.model.length;
            const got = [g.target(Qt.Key_Left, 0), g.target(Qt.Key_Right, 0), g.target(Qt.Key_Left, 1), g.target(Qt.Key_Right, n - 1), g.target(Qt.Key_Home, n - 1), g.target(Qt.Key_End, 0)];
            return JSON.stringify(got) === JSON.stringify([0, 1, 0, n - 1, 0, n - 1]) ? "ok" : JSON.stringify(got);
        }

        function byName(root, name) {
            const walk = it => {
                if (it.objectName === name)
                    return it;
                for (const c of it.children) {
                    const r = walk(c);
                    if (r)
                        return r;
                }
                return null;
            };
            return walk(root);
        }
        // The mouse area a click at (x, y) of `root` lands on: the last visible, enabled one under the
        // point in paint order (later siblings and children above earlier ones).
        function hitAt(root, x, y) {
            let hit = null;
            const walk = item => {
                if (!item.visible)
                    return;
                const p = item.mapFromItem(root, x, y);
                if (item instanceof MouseArea && item.enabled && p.x >= 0 && p.y >= 0 && p.x < item.width && p.y < item.height)
                    hit = item;
                for (const c of Array.from(item.children).map((c, i) => [c, i]).sort((a, b) => a[0].z - b[0].z || a[1] - b[1]).map(e => e[0]))
                    walk(c);
            };
            walk(root);
            return hit;
        }
        // What a step after a layout change waits for: `also()` holding and the strip still for
        // 600 ms (a change starts to move within that time). A fresh look per step.
        function still(also) {
            let since = 0;
            return () => {
                if (strip.moving || (also && !also())) {
                    since = 0;
                    return false;
                }
                since = since || Date.now();
                return Date.now() - since >= 600;
            };
        }
        function slotOf(section, id) {
            return Array.from(section.children).find(c => c.slotId === id) ?? null;
        }

        width: 2560
        height: 56

        // Burn-in protection with short times; BarWindow feeds it the same way.
        BarGuard {
            id: guard
            revealMs: 60
            hideMs: 120
            shiftMs: 40
            shiftPixels: 1
        }

        BarStrip {
            id: strip
            width: 2560
            height: 56
            screen: null
        }

        // A pill that comes and goes, in a slot of its own.
        Slot {
            id: revealSlot
            strip: strip
            slotId: "probe"
            def: ({ url: Qt.resolvedUrl("RevealProbe.qml") })
        }

        // The widget contract (docs/WIDGETS.md): one built-in probe per display mode, one that may
        // run activate() (part.json exceptions).
        Slot {
            id: fullSlot
            strip: strip
            slotId: "contractFull"
            def: ({ url: Qt.resolvedUrl("ContractProbe.qml"), store: "", defaults: {}, builtin: true })
        }
        Slot {
            id: compactSlot
            strip: strip
            slotId: "contractCompact"
            def: ({ url: Qt.resolvedUrl("ContractProbe.qml"), store: "", defaults: { display: "compact" }, builtin: true })
        }
        Slot {
            id: hoverSlot
            strip: strip
            slotId: "contractHover"
            def: ({ url: Qt.resolvedUrl("ContractProbe.qml"), store: "", defaults: { display: "hover" }, builtin: true, exceptions: { activate: "a test" } })
        }

        // drift · Keyboard Layout, the real widget: its state set here instead of read from Hyprland.
        Slot {
            id: kbSlot
            strip: strip
            slotId: "keyboardLayout"
            def: ({ url: Qt.resolvedUrl("parts/keyboardLayout/Widget.qml"), store: "driftKeyboardLayout", defaults: {}, builtin: true, exceptions: { popout: "a test", activate: "a test" } })
        }

        PopoutCard {
            id: card
        }

        // Show on: two monitors, DP-2 left of DP-1 (Hyprland's list), DP-1 focused.
        ShowOn {
            id: outputs
            value: Config.conf.monitors
            focused: "DP-1"
        }
        readonly property var monitors: [
            { name: "DP-1", description: "Larkin Group Limited L27q-35 EXMPL001 (DP-1)", model: "L27q-35", x: 2560, y: 0, focused: true },
            { name: "DP-2", description: "Zenit ZEN PZ270Q 0x1 (DP-2)", model: "ZEN PZ270Q", x: 0, y: 0, focused: false }
        ]
        readonly property var screens: [{ name: "DP-1" }, { name: "DP-2" }]
        // The colon's centre on the screen: the time's pill is centred on it (parts/time). Its
        // width is fractional, the pill sits on whole pixels: the colon is on the centre when it
        // is less than half a pixel from it.
        function timeCentre() {
            const pill = slotOf(strip.sections[1], "time").pill;
            return pill.mapToItem(strip, pill.implicitWidth / 2, 0).x;
        }
        function centred() {
            return Math.abs(timeCentre() - 1280) <= 0.5;
        }
        // The room between each two widgets shown in a zone, left to right: { from, to, px (from
        // one pill's frame to the next), mark (a separator shown between them), centred (its mark
        // in the middle of the room) }.
        function gaps(section) {
            const kids = Array.from(section.children).filter(c => c.visible && c.width > 0 && (c.slotId !== undefined || c.kind !== undefined)).sort((a, b) => a.x - b.x);
            const out = [];
            let prev = null, mark = null;
            for (const c of kids) {
                if (c.kind !== undefined) {
                    mark = c.kind === "separator" ? c : mark;
                    continue;
                }
                if (prev) {
                    const a = prev.x + prev.width, b = c.x + c.leadNow;
                    out.push({ from: prev.slotId, to: c.slotId, px: b - a, mark: !!mark, centred: !mark || Math.abs(mark.x + mark.width / 2 - (a + b) / 2) <= 0.5 });
                }
                prev = c;
                mark = null;
            }
            return out;
        }
        // Separators `px` wide with their mark in the middle, 2 px between widgets side by side.
        function gapsAre(px) {
            const g = gaps(strip.sections[2]);
            return g.some(x => x.mark) && g.some(x => !x.mark) && g.every(x => x.centred && x.px === (x.mark ? px : 2));
        }
        // Every text shown under `root`, depth first.
        function shownTexts(root) {
            const texts = [];
            const walk = i => {
                if (i.text !== undefined && i.visible)
                    texts.push(i.text);
                for (const c of i.children ?? [])
                    walk(c);
            };
            if (root)
                walk(root);
            return texts;
        }
        // The stats popouts' one heading icon: the system monitor, its name as the tooltip, which shows
        // while the pointer rests on it; a click closes the popout first.
        function checkMonitorIcon(which) {
            card.actionRow.forceLayout();
            const a = Array.from(card.actionRow.children).filter(c => c.modelData);
            const tip = a.length === 1 ? byName(a[0], "iconButtonTip") : null;
            check(which + " popout: one small icon top-right opens the system monitor, tooltip says so", a.length === 1 && a[0].modelData.icon === "monitoring" && a[0].Accessible.name === "Open system monitor" && a[0].width === 28 && card.actionRow.x + card.actionRow.width === card.width - 10 && !!tip && tip.text === "Open system monitor" && !tip.visible && tip.x + tip.width <= a[0].width, a.map(x => x.modelData.icon));
            // A click closes the popout; the monitor waits until the popout let go of the keyboard.
            strip.togglePopout({ key: "monitorCheck", anchor: strip.sections[2], content: null });
            strip.popoutMapped = true;
            a[0]?.modelData.run();
            check(which + " popout: the icon closes the popout first, the monitor waits for the keyboard", strip.popout === null && strip.waiting.length === 1, strip.waiting.length);
            strip.waiting = [];
            strip.popoutMapped = false;
        }
        function gapText() {
            return JSON.stringify(gaps(strip.sections[2]).map(x => x.from + ">" + x.to + ":" + x.px + (x.mark ? "•" : "")));
        }
        Component {
            id: tallContent
            Item {
                implicitHeight: 100
            }
        }
        // Taller than the test screen.
        Component {
            id: towerContent
            Item {
                implicitHeight: 1000
            }
        }
        // drift · Next Meeting, the real widget: its feed set here (Join).
        Slot {
            id: meetingSlot
            strip: strip
            slotId: "nextMeeting"
            def: ({ url: Qt.resolvedUrl("parts/nextMeeting/Widget.qml"), store: "driftNextMeeting", defaults: MeetD.defaults, builtin: true })
        }
        // drift · Media, the real widget, with stand-in players.
        Slot {
            id: mediaSlot
            strip: strip
            slotId: "media"
            def: ({ url: Qt.resolvedUrl("parts/media/Widget.qml"), store: "driftMedia", defaults: MediaD.defaults, builtin: true })
        }
        // drift · Voice Call, the real widget, with a stand-in for what Discord says.
        Slot {
            id: callSlot
            strip: strip
            slotId: "voiceCall"
            def: ({ url: Qt.resolvedUrl("parts/voiceCall/Widget.qml"), store: "driftVoiceCall", defaults: CallD.defaults, builtin: true })
        }
        QtObject {
            id: fakeCall
            property bool connected: true
            property bool mute: false
            property bool deaf: false
            property var call: null
            property var did: []
            function toggleMute() { did.push("mute"); }
            function toggleDeaf() { did.push("deafen"); }
            function leave() { did.push("leave"); }
            function setVolume(id, percent) { did.push(id + " " + percent); }
            function toggleSilence(id) { did.push("silence " + id); }
            function people(talking) {
                return { name: "Gaming", members: ["Nico", "Tami", "Me"].map(n => ({ id: n, name: n, avatar: "", me: n === "Me", mute: false, deaf: false, talking: n === talking, volume: 100 })) };
            }
        }
        Component {
            id: fakePlayer
            QtObject {
                property string dbusName: ""
                property string identity: ""
                property bool isPlaying: true
                property string trackTitle: ""
                property string trackArtist: ""
                property string trackArtUrl: ""
                property bool canTogglePlaying: true
                property bool canGoNext: true
                property bool canGoPrevious: true
                property bool canSeek: true
                property bool canControl: true
                property bool positionSupported: true
                property bool lengthSupported: true
                property bool volumeSupported: true
                property real position: 30
                property real length: 200
                property real volume: 0.5
                property int nexts: 0
                function togglePlaying() {
                    isPlaying = !isPlaying;
                }
                function next() {
                    nexts++;
                }
                function previous() {
                }
            }
        }
        function find(root, ok) {
            if (!root)
                return null;
            if (ok(root))
                return root;
            for (const c of root.children) {
                const r = find(c, ok);
                if (r)
                    return r;
            }
            return null;
        }

        // The first look once the bar has settled: every slot of the stored layout placed,
        // nothing moving; on a busy machine a fixed 1.5 s was not enough (the diskSpace gap missing).
        Component.onCompleted: run.steps([[() => run.layOut(strip) || t.gapText() === JSON.stringify(["diskSpace>performanceMonitor:2", "performanceMonitor>notificationBell:24•", "notificationBell>quickSettings:2", "quickSettings>hello:24•"]) && !strip.moving && t.slotOf(strip.sections[1], "time")?.width > 30, () => {
                        const bg = strip.background;
                        t.check("strip: 44 px, 12 px from the top and both ends, 56 px window", bg.x === 12 && bg.y === 12 && bg.width === 2536 && bg.height === 44 && strip.implicitHeight === 56, [bg.x, bg.y, bg.width, bg.height]);
                        const [left, center, right] = strip.sections;
                        t.check("layout: from the settings, left to right", left.ids.join() === "windowTitle" && center.ids.join() === "time,weatherMoon,date" && right.ids[right.ids.length - 1] === "hello", right.ids.join());
                        const time = t.slotOf(center, "time");
                        t.check("time: drawn, its colon on the screen centre (to the pixel), though first in the section", time.visible && time.width > 30 && t.centred(), t.timeCentre());
                        t.check("right section ends at the strip's inner padding", right.x + right.width === 12 + 2536 - 8, right.x + right.width);
                        t.check("left section starts at the strip's inner padding", left.x === 20, left.x);
                        t.check("a layout stored by an older version looks as it did: a separator where two groups met, widgets of one group close (hidden ones and a widget the bar doesn't know take no room)", t.gapText() === JSON.stringify(["diskSpace>performanceMonitor:2", "performanceMonitor>notificationBell:24•", "notificationBell>quickSettings:2", "quickSettings>hello:24•"]), t.gapText());
                        // The wheel on the strip: a notch is one step on this bar's monitor, small touchpad steps add up.
                        const sent = [];
                        strip.dispatch = c => sent.push(c);
                        strip.monitorName = "DP-1";
                        strip.wheel(-120);
                        strip.wheel(60);
                        strip.wheel(60);
                        t.check("wheel: down is next, up is previous, on this bar's monitor, small steps add up", sent.length === 2 && sent[0] === `drift.workspace_step("DP-1", 1)` && sent[1].endsWith(", -1)"), JSON.stringify(sent));
                        strip.monitorName = "";
                        // The Privacy Indicator reads a fake here: the sandbox has no PipeWire, so a call on the machine changes nothing.
                        const privacy = t.slotOf(right, "privacyIndicator");
                        t.check("privacy: hidden while nothing records in the sandbox, whatever the machine records", !!privacy?.pill && !privacy.pill.recording.shown && !privacy.visible);
                        privacy.pill.recording.source = { screen: [], camera: [], mic: ["Test call"] };
                        const date = t.slotOf(center, "date");
                        t.check("pills: 30 px tall, host padding 8 px each side", date.height === 30 && Math.abs(date.width - date.leadNow - date.pill.implicitWidth - 16) <= 0.5, [date.height, date.width, date.pill.implicitWidth]);
                        t.check("an unknown widget id takes no room", !t.slotOf(right, "nonsense").visible);
                        const own = t.slotOf(right, "hello");
                        t.check("a drop-in widget folder is drawn in the bar", own.visible && own.width > 16 && !!own.popout && own.popoutTitle === "Example", [own.visible, own.width]);
                        t.check("look: every key of kit/qs/look.js, the bar's sizes", Object.keys(L.defaults).every(k => k in BarLook.look) && BarLook.look.textSize === 20 && BarLook.look.pillPadding === 8);
                        t.check("slot: a hidden DriftReveal pill takes no room, padding included", revealSlot.implicitWidth === 0 && !revealSlot.visible);
                        revealSlot.pill.shown = true;
                        // A widget loaded from a file:// URL would hold a second Bluetooth of its own (two
                        // nmcli monitors in the bar): the one this file sees would have no reference.
                        t.check("one instance per singleton: the bar's widgets hold the services this file imports", Svc.Bluetooth.refCount > 0 && Svc.Audio.refCount > 0, [Svc.Bluetooth.refCount, Svc.Audio.refCount]);
                    }], [300, () => {
                        // A source that failed says so. The weather: a copy two hours old, the last fetch failed.
                        const W = Svc.Weather;
                        W.coordinates = "52.52,13.4";
                        W.weather = { available: true, loading: false, temp: 5, tempF: 41, feelsLike: 3, feelsLikeF: 37, wind: 10, humidity: 80, wCode: 3, isDay: true };
                        W.fetchedAt = Date.now() - 7200000;
                        W.now = Date.now();
                        W.lastError = "metno: HTTP 503";
                        card.spec = { title: "", width: 380, content: t.slotOf(strip.sections[1], "weatherMoon").popout };
                    }], [() => !!t.byName(card.content.item, "weatherProblem"), () => {
                        const W = Svc.Weather;
                        const p = t.byName(card.content.item, "weatherProblem");
                        t.check("weather: a failed fetch shows the reason and the age of the copy", !!p && p.visible && p.text === "Couldn't fetch the weather (metno: HTTP 503). Showing the copy from " + p.age(W.fetchedAt) + "." && p.age(W.fetchedAt) !== "", p?.text);
                        const wpill = t.slotOf(strip.sections[1], "weatherMoon").pill;
                        t.check("weather: two hours old, the pill is quiet", !wpill.weatherData.current && wpill.weatherData.available);
                        t.check("weather: a refresh in the popout's heading", wpill.popoutActions.length === 1 && wpill.popoutActions[0].icon === "refresh");
                        // Found automatically and not found: why, and a way to Region & Location.
                        DriftSettings.set("driftRegion", "autoLocation", true);
                        W.coordinates = "";
                        W.locationError = "your internet address is a private one (a VPN?)";
                        const loc = t.byName(card.content.item, "weatherLocation");
                        t.check("weather: without a location, the reason", !!loc && loc.visible && loc.text === "No location: your internet address is a private one (a VPN?)" && !p.visible, loc?.text);
                        W.locationError = "";
                        W.lastError = "";
                        W.fetchedAt = 0;
                        W.weather = { available: false, loading: true };
                        // The notifications: NotifLink is not connected here (no drift-notifications).
                        const bellSlot = t.slotOf(strip.sections[2], "notificationBell");
                        const bell = bellSlot.pill.bellData;
                        t.check("bell: drift-notifications not running is a state of its own", !NotifLink.connected && bell.away && bell.shown && !bell.muted && t.find(bellSlot.pill, i => i.materialName === "notification_important") !== null, JSON.stringify(bell.session));
                        // "Notifications shown at once" at 7: the list is that tall both ways.
                        DriftSettings.set("driftNotificationBell", "listShown", 7);
                        card.spec = { title: "", width: 420, content: bellSlot.popout };
                    }], [() => card.content.item?.shownAtOnce === 7, () => {
                        t.check("bell: its list is as tall as \"Notifications shown at once\"", card.content.item?.shownAtOnce === 7, card.content.item?.shownAtOnce);
                        const empty = t.byName(card.content.item, "notificationsEmpty");
                        t.check("bell: the list says the notifications are not running", !!empty && empty.visible && empty.text === "Notifications are not running", empty?.text);
                        card.spec = { title: "", width: 400, content: null };
                    }], [() => t.slotOf(strip.sections[2], "privacyIndicator")?.visible && revealSlot.reveal === 1, () => {
                        const privacy = t.slotOf(strip.sections[2], "privacyIndicator");
                        t.check("the bell's list: its heading actions are NotifLink.listActions, as on Super+N", t.slotOf(strip.sections[2], "notificationBell")?.popoutActions === NotifLink.listActions);
                        const bell = t.slotOf(strip.sections[2], "notificationBell").pill.bellData;
                        NotifLink.apply(JSON.stringify({ list: [{ key: "1", read: true }], unread: 0 }));
                        t.check("the bell gets the list's size and the unread count from NotifLink", bell.session.total === 1 && bell.count === 0, JSON.stringify(bell.session));
                        NotifLink.reset();
                        t.check("privacy: the fake set to \"mic in use\" shows the pill between Notification Bell and Quick Settings", privacy.visible && privacy.implicitWidth > 0 && t.gapText().includes("notificationBell>privacyIndicator") && t.gapText().includes("privacyIndicator>quickSettings"), t.gapText());
                        privacy.pill.recording.source = { screen: [], camera: [], mic: [] };
                        t.check("slot: a revealed pill gets its padding back", revealSlot.implicitWidth === 56 && revealSlot.reveal === 1, revealSlot.implicitWidth);
                        const weather = t.slotOf(strip.sections[1], "weatherMoon");
                        weather.openPopout();
                        t.check("popout: a pill opens its own, centred on it", strip.popout?.key === "weatherMoon" && weather.popoutOpen && Math.abs(strip.popoutCx - (strip.sections[1].x + weather.x + weather.leadNow + (weather.width - weather.leadNow) / 2)) < 1, strip.popoutCx);
                        const disk = t.slotOf(strip.sections[2], "diskSpace");
                        disk.openPopout();
                        t.check("popout: another pill switches it", strip.popout?.key === "diskSpace" && !weather.popoutOpen && disk.popoutOpen);
                        disk.openPopout();
                        t.check("popout: the same pill again closes it", strip.popout === null);
                        weather.openPopout();
                        strip.closePopout();
                        t.check("popout: closePopout closes it", strip.popout === null);
                        weather.openPopout();
                        const cx = strip.popoutCx;
                        weather.replacePopout({ width: 260 });
                        t.check("popout: replacePopout changes the open one in place", weather.popoutOpen && strip.popout.width === 260 && strip.popoutCx === cx);
                        strip.closePopout();
                        weather.replacePopout({ width: 260 });
                        t.check("popout: replacePopout opens nothing", strip.popout === null);
                        // A popout follows its pill while the bar moves, and holds it in the bar.
                        revealSlot.x = 200;
                        strip.togglePopout({ key: "probeMenu", anchor: revealSlot.body, content: tallContent });
                        const probeCentre = () => revealSlot.body.mapToItem(strip, revealSlot.body.width / 2, 0).x;
                        t.check("popout: centred on its pill", Math.abs(strip.popoutCx - probeCentre()) < 1, [strip.popoutCx, probeCentre()]);
                        revealSlot.x = 600;
                        t.check("popout: follows its pill when the bar moves", Math.abs(strip.popoutCx - probeCentre()) < 1, [strip.popoutCx, probeCentre()]);
                        revealSlot.pill.shown = false;
                        t.check("popout: a pill that would hide itself stays while a popout hangs under it, a second one too", strip.popout?.key === "probeMenu" && revealSlot.pill.stays && revealSlot.shows);
                        strip.closePopout();
                        t.check("popout: closed, its pill leaves by its own rule", !revealSlot.pill.stays);
                        strip.togglePopout({ key: "probeMenu", anchor: revealSlot.body, content: tallContent });
                        t.check("popout: opened under a pill on its way out, it brings the pill back", revealSlot.pill.stays && strip.popout?.key === "probeMenu");
                        revealSlot.dropped = true;
                        t.check("popout: a held pill a narrow bar drops still closes it", strip.popout === null);
                        revealSlot.dropped = false;
                        revealSlot.x = 0;
                        fullSlot.openPopout();
                        fullSlot.dropped = true;
                        t.check("popout: a pill a narrow bar drops closes its popout", strip.popout === null);
                        fullSlot.dropped = false;
                        const time = t.slotOf(strip.sections[1], "time");
                        time.openPopout();
                        t.check("time: a click opens the timer", strip.popout?.key === "time" && !!strip.popout.content);
                        t.slotOf(strip.sections[1], "date").openPopout();
                        t.check("date: a click opens the month", strip.popout?.key === "date" && !!strip.popout.content);
                        strip.closePopout();
                        t.timers().start(60000);
                        t.check("timer: runs while the popout is closed, a minute left", t.timers().timerState === "running" && Math.abs(t.timers().remaining(Date.now()) - 60000) < 1000);
                        t.timers().nudge(60000);
                        t.timers().pause();
                        t.check("timer: the wheel moves the end, pause keeps what is left", t.timers().timerState === "paused" && Math.abs(t.timers().leftMs - 120000) < 1000);
                        t.timers().reset();
                        const quick = t.slotOf(strip.sections[2], "quickSettings");
                        quick.openPopout();
                        t.check("quick settings: a click opens its popout", strip.popout?.key === "quickSettings" && quick.popoutOpen);
                        strip.closePopout();
                        const volIcon = t.byName(quick.pill, "icon:audio");
                        t.check("quick settings: the volume icon takes the left and the right button (volume per app), the middle one reaches the slot", !!volIcon && volIcon.acceptedButtons === (Qt.LeftButton | Qt.RightButton), volIcon?.acceptedButtons);
                        const micIcon = t.byName(quick.pill, "icon:microphone");
                        t.check("quick settings: with no inputs picked on Sound, the microphone icon leaves the left button to the pill", !micIcon || micIcon.acceptedButtons === Qt.NoButton, micIcon?.acceptedButtons);
                        const qsLaunched = [];
                        const qsLaunch = strip.start;
                        strip.start = cmd => qsLaunched.push(cmd);
                        quick.pill.pointed = "network";
                        quick.click(Qt.RightButton);
                        t.check("quick settings: a right click elsewhere on the pill opens its settings page", qsLaunched.length === 1 && qsLaunched[0][2] === "driftQuickSettings" && strip.popout === null, JSON.stringify(qsLaunched));
                        quick.openPopout();
                        quick.pill.volumesRequested(volIcon.parent);
                        t.check("quick settings: the volume icon's right click opens the volume per app", strip.popout?.key === "quickSettings:volumes", strip.popout?.key);
                        const volumes = strip.popout.content.createObject(quick, { width: strip.popout.width });
                        volumes.settingsRequested();
                        volumes.destroy();
                        t.check("quick settings: its settings button opens Sound and closes the popout", qsLaunched.length === 2 && qsLaunched[1][0].endsWith("/.local/bin/drift") && qsLaunched[1].slice(1).join(" ") === "settings driftSound" && strip.popout === null, JSON.stringify(qsLaunched));
                        strip.start = qsLaunch;
                        const muted = [];
                        const realMute = quick.pill.mute;
                        quick.pill.mute = target => muted.push(target);
                        quick.click(Qt.MiddleButton);
                        quick.pill.pointed = "microphone";
                        quick.click(Qt.MiddleButton);
                        t.check("quick settings: a middle click mutes the sound, on the mic icon the mic", muted.join() === "audio,microphone" && strip.popout === null, muted.join());
                        quick.pill.mute = realMute;
                        quick.pill.pointed = "";
                        // The wheel changes only the value an icon shows; over the battery or a gap, nothing.
                        t.check("quick settings: the wheel over the battery or a gap changes nothing, over the volume icon the volume", quick.pill.wheelAt("battery", 120) === "" && quick.pill.wheelAt("network", 120) === "" && quick.pill.wheelAt("", 120) === "" && quick.pill.wheelAt("audio", 0) === "audio");
                        card.spec = { title: "", width: 400, content: quick.popout };
                    }], [() => !!card.content.item && card.content.item.page === "main" && card.content.item.implicitHeight > 200, () => {
                        const cc = card.content.item;
                        t.check("quick settings: drawn on its tiles page, then a page of its own", !!cc && cc.page === "main" && cc.implicitHeight > 200, cc?.implicitHeight);
                        const pageLaunched = [];
                        const realLaunch = strip.start;
                        strip.start = cmd => pageLaunched.push(cmd);
                        for (const [page, store] of [["Wi-Fi", "driftWifi"], ["Bluetooth", "driftBluetooth"], ["Sound", "driftSound"]]) {
                            cc.settings(store);
                            t.check("quick settings: the " + page + " settings button opens its own page", pageLaunched.length > 0 && pageLaunched[pageLaunched.length - 1].slice(1).join(" ") === "settings " + store, JSON.stringify(pageLaunched));
                        }
                        strip.start = realLaunch;
                        const sl = ["sliderVolume", "sliderMic", "sliderBrightness"].map(n => t.byName(cc, n));
                        t.keyTables.volume = t.sliderKeys(sl[0].bar);
                        sl[2].visible = true;
                        const edge = x => x.valueLabel.mapToItem(cc, x.valueLabel.width, 0).x;
                        t.check("quick settings: the three slider values end in one column, chevron or not", sl.every(x => !!x) && sl[0].more && !sl[2].more && edge(sl[0]) === edge(sl[1]) && edge(sl[1]) === edge(sl[2]), sl.map(edge).join());
                        const tile = n => t.byName(cc, n);
                        const taps = { toggled: 0, opened: 0 };
                        const bt = tile("tileBluetooth");
                        bt.toggled.connect(() => taps.toggled++);
                        bt.opened.connect(() => taps.opened++);
                        bt.tapAt(bt.width - 10);
                        t.check("quick settings: a tap on a tile's chevron opens its page and does not switch the tile", taps.opened === 1 && taps.toggled === 0, JSON.stringify(taps));
                        bt.tapAt(60);
                        t.check("quick settings: a tap on the rest of the tile switches it", taps.opened === 1 && taps.toggled === 1, JSON.stringify(taps));
                        const night = tile("tileNightLight");
                        let nightOpened = 0;
                        night.opened.connect(() => nightOpened++);
                        night.tapAt(night.width - 10);
                        t.check("quick settings: a tile without a page has no chevron to hit", nightOpened === 0);
                        const keep = tile("tileKeepAwake"), dnd = tile("tileDoNotDisturb");
                        t.check("quick settings: every tile shows by default", keep.visible && dnd.visible && tile("tileWifi").visible);
                        cc.status.conf = Object.assign({}, cc.status.conf, { showTileKeepAwake: false, showTileDoNotDisturb: false });
                        t.check("quick settings: a tile switched off in the settings is gone", !keep.visible && !dnd.visible && tile("tileWifi").visible);
                    }], [() => {
                        const grid = card.content.item.tileGrid;
                        return grid.height < 64 * 3 + 16;
                    }, () => {
                        const cc = card.content.item;
                        t.check("quick settings: the tile grid closes up when tiles are hidden", cc.tileGrid.height < 64 * 3 + 16, cc.tileGrid.height);
                        // Back from the page the chevron tap above opened, however far its fade got; the
                        // tiles come in once that page has left.
                        cc.page = "main";
                    }], [() => !card.content.item.turning, () => {
                        const cc = card.content.item;
                        const disks = t.byName(cc, "drives");
                        const drive = (id, mount) => ({ id: id, mount: mount, fstype: "ext4", label: "", model: "", kind: "ssd", size: 1e12, used: 5e11, avail: 5e11, fraction: 0.5 });
                        disks.found = [drive("a", "/"), drive("b", "/mnt/data")];
                        t.check("quick settings: only the system drive by default", disks.drives.length === 1 && disks.visible, disks.drives.length);
                        cc.status.conf = Object.assign({}, cc.status.conf, { drives: '["a","b"]' });
                    }], [() => {
                        // The drive picked now grows in: once both lines stand at their height.
                        const disks = t.byName(card.content.item, "drives");
                        const rows = disks.lines();
                        run.layOut(disks);
                        return rows.length === 2 && disks.implicitHeight === rows[0].height + rows[1].height;
                    }, () => {
                        const cc = card.content.item;
                        const disks = t.byName(cc, "drives");
                        const drive = (id, mount) => ({ id: id, mount: mount, fstype: "ext4", label: "", model: "", kind: "ssd", size: 1e12, used: 5e11, avail: 5e11, fraction: 0.5 });
                        // Each drive is one line, the rest in its tooltip.
                        const driveRows = disks.lines();
                        t.check("quick settings: one line per picked drive", disks.drives.length === 2 && driveRows.length === 2 && driveRows.every(r => r.height <= Sizes.buttonM && r.value === "50%"), [disks.implicitHeight, driveRows.map(r => r.height + "/" + r.value)]);
                        t.check("quick settings: a drive's free space and mount are in its tooltip", driveRows.every(r => r.details.includes("free of") && r.details.endsWith("\n" + r.drive.mount)), driveRows.map(r => r.details));
                        t.check("quick settings: the drives' names take one width, the meters line up", driveRows.every(r => r.nameWidth === driveRows[0].nameWidth && r.nameWidth > 0), driveRows.map(r => r.nameWidth));
                        const full = Object.assign(drive("a", "/"), { fraction: 0.95 });
                        disks.found = [full, drive("b", "/mnt/data")];
                        const bold = disks.lines();
                        t.check("quick settings: from Disk Space's warning on the figure is bold", bold.length === 2 && bold[0].full && !bold[1].full, bold.map(r => r.full));
                        bold[0].drive = Object.assign({}, full, { mounted: false });
                        t.check("quick settings: a drive that is not mounted says so in words", bold[0].value === "Not mounted" && !bold[0].full, bold[0].value);
                        cc.status.conf = Object.assign({}, cc.status.conf, { showDrives: false });
                        t.check("quick settings: drives off, no line (an empty pick is the system drive)", !disks.visible);
                        const user = t.byName(cc, "userLine"), sliders = t.byName(cc, "sliders"), grid = t.byName(cc, "tiles");
                        t.check("quick settings: user row on top, the tiles below the sliders", user.y === 0 && sliders.y > user.y && grid.y > sliders.y, [user.y, sliders.y, grid.y].join());
                        cc.status.conf = Object.assign({}, cc.status.conf, { sectionOrder: "tiles,sliders", showUser: false, showMicSlider: false, showTileMicrophone: true, tileOrder: "microphone,nightLight,wifi" });
                        t.check("quick settings: sections in the saved order, a hidden one leaves no gap", !user.visible && grid.y === 0 && sliders.y > 0 && !t.byName(cc, "sliderMic").visible && t.byName(cc, "sliderVolume").visible, [user.visible, grid.y, sliders.y].join());
                        const at = n => t.byName(cc, n).parent;
                        t.check("quick settings: tiles in the saved order, a new tile once switched on", at("tileMicrophone").x === 0 && at("tileMicrophone").y === 0 && at("tileNightLight").x > 0 && at("tileWifi").y > 0 && !at("tileScreenshot").visible && !at("tileAirplane").visible, ["tileMicrophone", "tileNightLight", "tileWifi"].map(n => at(n).x + "/" + at(n).y).join());
                        // A tile that runs another part's action hides while that part is off.
                        const onBefore = ["screenshot", "recording", "clipboard", "wallpaper"].every(id => cc.tileAvailable(id));
                        Svc.PartsOff.ids = ["screenshots", "clipboard"];
                        t.check("quick settings: tiles of a part switched off are not offered", onBefore && !cc.tileAvailable("screenshot") && !cc.tileAvailable("recording") && !cc.tileAvailable("clipboard") && cc.tileAvailable("wallpaper"), onBefore);
                        Svc.PartsOff.ids = [];
                        // No drift-displays in this HOME, so the Displays tile stays hidden even switched on.
                        cc.status.conf = Object.assign({}, cc.status.conf, { showTileDisplays: true });
                        const disp = t.byName(cc, "tileDisplays");
                        t.check("quick settings: the Displays tile hides without drift-displays", !!disp && !cc.displaysThere && !disp.parent.visible);
                        t.check("quick settings: the Displays tile says Standard until drift-displays answers", !!disp && disp.status === "Standard" && !disp.on && disp.iconName === "monitor");
                        disp.read('{"in_use": "Laptop only", "label": "Laptop only", "choices": []}');
                        disp.read("not json");
                        t.check("quick settings: the Displays tile shows the profile in use", disp.status === "Laptop only" && disp.on && disp.iconName === "laptop", disp.status);
                        // The audio output and input tiles, off until switched on; a right click opens a tile's page.
                        t.check("quick settings: the audio tiles are off by default", !t.byName(cc, "tileAudioOutput").parent.visible && !t.byName(cc, "tileAudioInput").parent.visible);
                        cc.status.conf = Object.assign({}, cc.status.conf, { showTileAudioOutput: true, showTileAudioInput: true });
                        const outTile = t.byName(cc, "tileAudioOutput"), inTile = t.byName(cc, "tileAudioInput");
                        t.check("quick settings: switched on, the audio output and input tiles show, each with its list", outTile.parent.visible && inTile.parent.visible && outTile.more && inTile.more && outTile.title === "Audio output" && inTile.title === "Audio input" && outTile.status !== "" && inTile.status !== "", [outTile.status, inTile.status]);
                        outTile.opened();
                        t.check("quick settings: the output tile's arrow opens the outputs", cc.page === "output", cc.page);
                        const modes = t.byName(cc, "headsetModes");
                        t.check("quick settings: the headset's Music or Calls is a Segments", !!modes && modes.keys.join() === "music,calls" && typeof modes.target === "function", modes && modes.keys);
                        cc.page = "main";
                        const pages = [];
                        const realStart = strip.start;
                        strip.start = (cmd, name) => pages.push(cmd[cmd.length - 1]);
                        for (const n of ["tileWifi", "tileNightLight", "tileAudioOutput", "tileAudioInput", "tileLock"])
                            t.byName(cc, n).settingsRequested();
                        strip.popoutLeft();
                        strip.start = realStart;
                        t.check("quick settings: a right click on a tile opens its settings page", pages.join() === "driftWifi,driftNightLight,driftSound,driftSound,driftIdle", pages.join());
                        const noPage = Array.from(cc.tileGrid.children).filter(l => l.item && l.item.settingsPage === "").map(l => l.item.objectName);
                        t.check("quick settings: every tile has a settings page", noPage.length === 0, noPage.join());
                        cc.status.conf = Object.assign({}, cc.status.conf, { sectionOrder: "", showUser: true, showMicSlider: true, showTileMicrophone: false, showTileDisplays: false, showTileAudioOutput: false, showTileAudioInput: false, tileOrder: "" });
                    }], [() => !card.content.item.turning, () => {
                        t.tileEdit(card.content.item);
                    }], [() => t.tileAddReady(card.content.item), () => {
                        t.tileEditAdd(card.content.item);
                    }], [() => !card.content.item.turning, () => {
                        // From the tiles to the power page the card's height slides, one way.
                        const cc = card.content.item;
                        sampler.item = cc;
                        sampler.seen = [cc.implicitHeight];
                        sampler.start();
                        cc.page = "power";
                    }], [() => !card.content.item.turning, () => {
                        sampler.stop();
                        const cc = card.content.item;
                        const hs = sampler.seen.concat([cc.implicitHeight]);
                        t.check("quick settings: the power page replaces the tiles, the card follows its height", cc.subPage === "power" && cc.shownPage !== null && cc.implicitHeight > 100 && cc.implicitHeight < 400, cc.implicitHeight);
                        t.check("quick settings: a page change slides the card's height, only down, through the values between", t.oneWay(hs, hs[0], cc.implicitHeight), hs.map(Math.round).join());
                        t.check("quick settings: the tiles left before the power page came", !cc.leavingPage, cc.leavingPage);
                        const perf = t.slotOf(strip.sections[2], "performanceMonitor");
                        card.spec = { title: perf.popoutTitle, width: perf.popoutWidth, content: perf.popout, actions: perf.popoutActions };
                    }], [() => !!card.content.item && card.content.item.page === undefined && t.shownTexts(card.content.item).length > 0, () => {
                        const p = card.content.item;
                        const texts = t.shownTexts(p);
                        t.check("performance popout: no number of the pill, no text button", !texts.some(x => /^(CPU|Load|Memory) \d/.test(x)) && !texts.includes("Open system monitor"), texts.join("|"));
                        t.check("performance popout: nothing wider than the card", p.width === card.width - 2 * card.pad && p.children.every(c => c.x + c.width <= p.width + 0.5), p.children.map(c => c.x + c.width).join());
                        t.checkMonitorIcon("performance");
                        const perfLoad = t.slotOf(strip.sections[2], "performanceMonitor").pill.loadData;
                        const tabs = p.children.find(c => c.model !== undefined && c.current !== undefined);
                        t.keyTables.tabs = t.segmentKeys(tabs);
                        const list = p.children.find(c => c.settleMs > 0);
                        // Without an NVIDIA card (or once its watch ended) no GPU tab and no GPU in the pill.
                        Svc.SystemLoad.clearGpu();
                        t.check("performance without a GPU: no GPU tab in the popout, no GPU group in the pill", !tabs.model.includes("gpu") && tabs.model.join() === "cpu,ram" && !perfLoad.gpuVisible && perfLoad.gpuTempText === "", JSON.stringify([tabs.model, perfLoad.gpuVisible]));
                        for (const k of tabs.model) {
                            perfLoad.tab = k;
                            t.check("performance popout (" + k + "): the list right under the tabs, no empty band", !!tabs && !!list && list.y - (tabs.y + tabs.height) <= Sizes.popoutSection + 0.5, [k, tabs?.y, tabs?.height, list?.y]);
                        }
                        t.check("performance popout: no VRAM line", !texts.some(x => x.startsWith("VRAM")) && perfLoad.vramLine === undefined, texts.join("|"));
                        const net = t.slotOf(strip.sections[2], "networkTraffic");
                        card.spec = { title: net.popoutTitle, width: net.popoutWidth, content: net.popout, actions: net.popoutActions };
                    }], [() => card.content.item?.list?.settleMs !== undefined, () => {
                        const p = card.content.item;
                        const texts = t.shownTexts(p);
                        t.check("network popout: the app list alone, no total rates, no text button", !!p && p.list?.settleMs !== undefined && !texts.some(x => /^↓ .*↑ /.test(x)) && !texts.includes("Open system monitor"), texts.join("|"));
                        t.checkMonitorIcon("network");
                        t.slotOf(strip.sections[2], "performanceMonitor").pill.loadData.tab = "cpu";
                        t.timers().reset();
                        t.timers().durationMs = 5 * 60000;
                        const time = t.slotOf(strip.sections[1], "time");
                        card.spec = { title: time.popoutTitle, width: time.popoutWidth, content: time.popout };
                    }], [() => card.content.item?.readoutText === "05:00", () => {
                        const p = card.content.item;
                        t.check("timer popout: one number between − and +, no status line, Start at its foot", !!p && p.readoutText === "05:00" && p.statusText === "" && !t.shownTexts(p).some(x => /scroll|click/i.test(x)) && p.footText === "Start" && !!t.byName(p, "timerLess")?.visible && !!t.byName(p, "timerMore")?.visible && card.spec.title === "Time", [p?.readoutText, p?.statusText, p?.footText]);
                        // Without a wheel. − and + a minute; the value typed, Enter starts it.
                        t.byName(p, "timerMore").clicked();
                        t.byName(p, "timerLess").clicked();
                        t.byName(p, "timerLess").clicked();
                        t.check("timer popout: − and + set it a minute at a time", t.timers().durationMs === 4 * 60000, t.timers().durationMs);
                        p.readoutClicked();
                        t.check("timer popout: a click on the idle timer opens a field to type it", p.editing === "timer" && t.byName(p, "timerField").visible);
                        t.check("timer popout: nonsense is not taken", p.commit("timer", "abc") === false && p.editing === "timer" && t.timers().timerState === "idle");
                        t.check("timer popout: \"1:30\" typed starts a minute and a half", p.commit("timer", "1:30") === true && t.timers().timerState === "running" && t.timers().durationMs === 90000 && p.editing === "", [t.timers().timerState, t.timers().durationMs]);
                        t.timers().reset();
                        t.timers().durationMs = 5 * 60000;
                        t.check("timer popout: no tabs, presets or stopwatch", p.children.length === 4 && t.timers().watchState === undefined && t.timers().tab === undefined);
                        p.scroll(true, false);
                        p.scroll(true, true);
                        p.scroll(false, false);
                        p.scroll(false, false);
                        t.check("timer popout: the wheel sets it, a minute a notch, Shift ten seconds", t.timers().durationMs === 4 * 60000 + 10000 && p.readoutText === "04:10", p.readoutText);
                        p.toggle();
                        t.check("timer popout: a click starts it, Reset at the foot", t.timers().timerState === "running" && p.footText === "Reset" && p.statusText.startsWith("Ends at "), [t.timers().timerState, p.footText, p.statusText]);
                        t.check("timer popout: the time left is water in the readout, no meter", p.water.visible && !t.byName(p, "timerMeter") && p.timeLeft > 0.9 && Math.abs(p.water.level - p.timeLeft) < 1e-6, [p.water.visible, p.timeLeft]);
                        p.scroll(true, false);
                        t.check("timer popout: the wheel while it runs moves the end", Math.abs(t.timers().remaining(Date.now()) - 5 * 60000 - 10000) < 1000);
                        p.toggle();
                        t.check("timer popout: another click pauses it", t.timers().timerState === "paused" && p.statusText === "Paused");
                        p.toggle();
                        t.check("timer popout: and resumes it", t.timers().timerState === "running");
                        t.timers().timerState = "ringing";
                        t.check("timer popout: ringing says so, Dismiss at the foot, the wheel does nothing", p.readoutText === "Time's up" && p.footText === "Dismiss" && (p.scroll(true, false), t.timers().timerState === "ringing"), [p.readoutText, p.footText]);
                        p.toggle();
                        t.check("timer popout: a click on it dismisses", t.timers().timerState === "idle" && p.footText === "Start");
                        t.check("alarm: on again after a bar restart", t.timers().alarmDue > Date.now() && p.alarmText.startsWith("06:15 in "), p.alarmText);
                        t.timers().toggleAlarm();
                        t.check("alarm: one click turns it off", t.timers().alarmDue === 0 && p.alarmText === "06:15", p.alarmText);
                        p.scrollAlarm(true, true, false);
                        p.scrollAlarm(false, false, true);
                        t.check("alarm: the wheel turns the hour or the minute, Shift five minutes", t.timers().alarmAt === 7 * 60 + 10 && p.alarmText === "07:10", p.alarmText);
                        t.timers().toggleAlarm();
                        t.check("alarm: another click turns it on for the next such time", new Date(t.timers().alarmDue).getHours() === 7 && new Date(t.timers().alarmDue).getMinutes() === 10 && t.timers().alarmDue - Date.now() <= 24 * 3600000 + 3600000);
                        // The alarm without a wheel: − and + five minutes, its icon on and off, its time typed.
                        t.byName(p, "alarmMore").clicked();
                        t.check("alarm: + is five minutes later", t.timers().alarmAt === 7 * 60 + 15, t.timers().alarmAt);
                        t.byName(p, "alarmLess").clicked();
                        t.byName(p, "alarmSwitch").clicked();
                        t.check("alarm: its icon turns it off", t.timers().alarmDue === 0 && t.timers().alarmAt === 7 * 60 + 10);
                        p.edit("alarm");
                        t.check("alarm: typed \"6:45 pm\" sets it and turns it on", p.commit("alarm", "6:45 pm") === true && t.timers().alarmAt === 18 * 60 + 45 && t.timers().alarmDue > Date.now() && p.alarmText.startsWith("18:45 in "), p.alarmText);
                        t.timers().turnAlarm(true, -11);
                        t.timers().turnAlarm(false, -35);
                        t.timers().alarmDue = Date.now();
                        t.timers().armAlarm();
                    }], [() => t.timers().alarmRinging, () => {
                        const p = card.content.item;
                        t.check("alarm: rings when due, takes over the popout, off afterwards", t.timers().alarmRinging && t.timers().alarmDue === 0 && p.readoutText === "07:10" && p.statusText === "Alarm" && p.footText === "Dismiss" && p.alarmText === "", [p.readoutText, p.statusText, p.footText]);
                        // Dismissed once its sound reached the pw-play stand-in: dismissing stops
                        // the player, which under load had not written its call yet.
                    }], [() => t.called("alarm-clock-elapsed.oga"), () => {
                        const p = card.content.item;
                        p.toggle();
                        t.check("alarm: a click dismisses it", !t.timers().alarmRinging && p.footText === "Start" && p.alarmText === "07:10");
                        t.timers().alarmDue = Date.now() - 11 * 60000;
                        t.timers().armAlarm();
                    }], [() => t.timers().alarmDue === 0, () => {
                        t.check("alarm: more than ten minutes late it stays quiet", !t.timers().alarmRinging && t.timers().alarmDue === 0);
                        // The privacy pill holds a moment after "free" (set far above): waited for, not assumed.
                    }], [t.still(() => !t.slotOf(strip.sections[2], "privacyIndicator").visible && !t.gapText().includes("privacyIndicator")), () => {
                        t.check("privacy: the fake set to \"free\" hides it again, the layout as before", !t.slotOf(strip.sections[2], "privacyIndicator").visible && !t.gapText().includes("privacyIndicator"), t.gapText());
                        // Join closes the popout before the browser starts.
                        const soon = new Date(Date.now() + 10 * 60000), later = new Date(Date.now() + 40 * 60000);
                        meetingSlot.pill.meetings.feed = [{ title: "Standup", start: soon.toISOString(), end: later.toISOString(), meetingUrl: "https://meet.example.org/abc" }];
                        meetingSlot.openPopout();
                        card.spec = strip.popout;
                    }], [() => !!t.find(card.content.item, i => i.text === "Join" && i.clicked !== undefined && i.visible), () => {
                        const join = t.find(card.content.item, i => i.text === "Join" && i.clicked !== undefined && i.visible);
                        const started = [];
                        const realStart = strip.start;
                        strip.start = (cmd, name) => started.push([cmd.join(" "), name]);
                        // The popout's window is on screen (PopoutLayer sets it while mapped).
                        strip.popoutMapped = true;
                        join?.clicked();
                        t.check("Join: the popout closes, the browser waits for it to let go of the keyboard", !!join && strip.popout === null && started.length === 0, JSON.stringify(started));
                        // PopoutLayer: the window is gone.
                        strip.popoutLeft();
                        t.check("Join: then the browser opens the meeting link", started.length === 1 && started[0][0] === "xdg-open https://meet.example.org/abc" && started[0][1] === "event", JSON.stringify(started));
                        strip.popoutMapped = false;
                        meetingSlot.openPopout();
                        strip.popoutMapped = true;
                        strip.togglePopout({ key: "other", anchor: strip.sections[2], content: tallContent });
                        meetingSlot.launch(["true"], "x");
                        meetingSlot.openPopout();
                        strip.popoutLeft();
                        t.check("launch: opening another popout meanwhile drops what waited", started.length === 1, JSON.stringify(started));
                        strip.closePopout();
                        strip.popoutMapped = false;
                        strip.start = realStart;
                        // A running meeting's time left, a third of it gone. From the widget's own
                        // "now" (Now.ms, on the minute), not Date.now(): the level is then 2/3 at any second.
                        const at = meetingSlot.pill.meetings.now;
                        const began = new Date(at - 10 * 60000), ends = new Date(at + 20 * 60000);
                        meetingSlot.pill.meetings.feed = [{ title: "Planning", start: began.toISOString(), end: ends.toISOString() }];
                        meetingSlot.openPopout();
                        card.spec = strip.popout;
                    }], [() => !!t.find(card.content.item, i => i.rollMs !== undefined && i.level > 0), () => {
                        const water = t.find(card.content.item, i => i.rollMs !== undefined && i.level > 0);
                        const row = t.find(card.content.item, i => typeof i.text === "string" && i.text.startsWith("Now · ") && i.selected !== undefined);
                        t.check("meeting popout: its time left is water in its row and words in its line", water.visible && !row.selected && water.level > 0.6 && water.level < 0.72 && /(19|20|21) min left/.test(row.description), [water.visible, row?.selected, water.level, row?.description]);
                        strip.closePopout();
                        meetingSlot.openPopout();
                        meetingSlot.pill.meetings.feed = [];
                        t.check("popout: Next Meeting's stays once no meeting is left to count down to, its pill leaves after it", meetingSlot.popoutOpen && meetingSlot.pill.stays && !meetingSlot.pill.shown);
                        strip.closePopout();
                        t.check("popout: closed, Next Meeting leaves without a meeting", !meetingSlot.pill.stays);
                        card.maxHeight = 300;
                        card.spec = { title: "Tall", width: 300, content: towerContent };
                    }], [() => card.height <= 300 && card.height > 200, () => {
                        t.check("popout card: taller than the screen, it stops at its maxHeight and scrolls its content", card.height <= 300 && card.height > 200 && card.scroller.flickable.interactive && card.scroller.flickable.clip && card.content.item.height === 1000, [card.height, card.scroller.flickable.interactive, card.content.item?.height]);
                        card.maxHeight = Infinity;
                        card.spec = { title: "Disk space", width: 380, content: tallContent };
                    }], [() => card.width === 380, () => {
                        t.check("popout card: short content does not scroll or cut", !card.scroller.flickable.interactive && !card.scroller.flickable.clip);
                        t.check("popout card: its width, title, content sized to the card", card.width === 380 && card.implicitHeight > 100 + 2 * 16 + 12 && card.content.width === 380 - 32, card.implicitHeight);
                        card.spec = { title: "", width: 260, content: tallContent };
                    }], [() => card.implicitHeight === 100 + 2 * 16, () => {
                        t.check("popout card: no title, no room for one", card.implicitHeight === 100 + 2 * 16, card.implicitHeight);
                        card.spec = { title: "", width: 260, content: tallContent, hint: "Do not disturb" };
                        // At rest: once what the steps above started (a pill that hid itself, popouts
                        // closed) has finished moving; one that never stops fails after 20 s.
                    }], [() => card.implicitHeight === 100 + 2 * 16 && !strip.moving, () => {
                        t.check("popout card: no \"Middle click: …\" line at its foot, whatever the spec carries", !t.shownTexts(card).some(x => /middle click/i.test(x)) && card.implicitHeight === 100 + 2 * 16, [t.shownTexts(card).join("|"), card.implicitHeight]);
                        t.check("bar at rest: nothing asks for frames", !strip.moving, strip.sections.reduce((a, r) => a.concat(Array.from(r.children).filter(c => c.moving).map(c => c.slotId + ":" + c.reveal + ":" + (c.pill?.moving ?? ""))), []).join());
                        // The pill's column of the strip, down to the screen edge, is its hit area.
                        const edgeSlot = t.slotOf(strip.sections[2], "performanceMonitor");
                        const edgeX = edgeSlot.body.mapToItem(strip, edgeSlot.body.width / 2, 0).x;
                        const atEdge = t.hitAt(strip, edgeX, 0);
                        const atFoot = t.hitAt(strip, edgeX, strip.height - 1);
                        t.check("edge: a click at y = 0 above a pill lands on that pill", !!atEdge && atEdge.parent === edgeSlot && atFoot === atEdge && (atEdge.acceptedButtons & Qt.LeftButton), [atEdge?.parent?.slotId, atFoot?.parent?.slotId]);
                        strip.closePopout();
                        edgeSlot.click(Qt.LeftButton);
                        t.check("edge: that click opens its popout, headed with the widget's name, no middle-click line", strip.popout?.key === "performanceMonitor" && strip.popout.title === "Performance Monitor" && strip.popout.hint === undefined, [strip.popout?.key, strip.popout?.title, strip.popout?.hint]);
                        strip.closePopout();
                        const headings = ["time", "diskSpace", "networkTraffic", "notificationBell", "privacyIndicator", "nextMeeting"].map(i => [i, strip.widget(i)?.name, strip.sections.map(s => t.slotOf(s, i)).find(s => s)?.popoutTitle]);
                        // The bell's popout is the notification list: headed "Notifications", as on Super+N without a bell.
                        t.check("every popout heading is the widget's name, the bell's the list's", headings.every(h => h[2] === undefined || h[2] === h[1] || (h[0] === "notificationBell" && h[2] === "Notifications")), JSON.stringify(headings));
                        const digits = ["00:00", "11:11", "18:41"].map(s => Qt.createQmlObject('import "kit/bar"; BarText { look: ({ fontFamily: "Manrope", textSize: 13 }); text: "' + s + '" }', t, Qt.resolvedUrl("digits.qml")));
                        t.check("BarText: tabular digits, a number that changes keeps its width", digits.every(d => d.font.features.tnum === 1 && d.implicitWidth === digits[0].implicitWidth), digits.map(d => d.implicitWidth).join());
                        digits.forEach(d => d.destroy());
                        const launched = [];
                        strip.start = cmd => launched.push(cmd);
                        t.slotOf(strip.sections[1], "time").rightClick();
                        t.slotOf(strip.sections[2], "performanceMonitor").rightClick();
                        strip.openSettings("");
                        t.check("right-click: the widget's own page through `drift settings`", launched.length === 3 && launched[0][0].endsWith("/.local/bin/drift") && launched[0].slice(1).join(" ") === "settings driftTime" && launched[1][2] === "driftPerformanceMonitor", JSON.stringify(launched));
                        t.check("right-click on the empty strip: the bar's page", launched[2][2] === "driftBar");
                        const ids = ["weatherMoon", "time", "date", "updateNews", "networkTraffic", "diskSpace", "performanceMonitor", "notificationBell", "privacyIndicator", "quickSettings", "windowTitle"];
                        t.check("every widget part names its page", ids.every(i => Quickshell.env("DRIFT_PLUGINS").split(",").indexOf(strip.settingsPage(i)) >= 0), ids.map(i => strip.settingsPage(i)).join());
                        t.check("keyboard layout: its right click opens Keyboard & Mouse", strip.settingsPage("keyboardLayout") === "driftInput", strip.settingsPage("keyboardLayout"));
                        const kb = kbSlot.pill;
                        const ran = [];
                        kb.layouts.run = cmd => ran.push(cmd.join(" "));
                        kb.layouts.state = { codes: ["de"], active: 0 };
                        t.check("keyboard layout: one layout set, no pill", !kb.shown && kb.layouts.code === "");
                        kb.layouts.state = { codes: ["de", "us"], active: 1 };
                        t.check("keyboard layout: two layouts, the active code shows", kb.shown && kb.layouts.code === "us");
                        kbSlot.click(Qt.LeftButton);
                        t.check("keyboard layout: a click switches to the next layout, no popout", ran.join() === "hyprctl switchxkblayout all next" && strip.popout === null, ran.join());
                        t.check("keep awake: off at start, nothing held", !t.keepAwake().on && !t.keepAwake().holding);
                        t.keepAwake().toggle();

                        launched.length = 0;
                        const probe = fullSlot.pill;
                        fullSlot.click(Qt.RightButton);
                        t.check("contract: right click opens the settings page, also when the widget declares secondary()", launched.length === 1 && launched[0][1] === "settings" && probe.calls.secondary === 0, JSON.stringify([launched, probe.calls]));
                        fullSlot.click(Qt.MiddleButton);
                        t.check("contract: middle click runs the widget's quickAction()", probe.calls.quick === 1 && strip.popout === null, JSON.stringify(probe.calls));
                        fullSlot.click(Qt.LeftButton);
                        t.check("contract: left click opens the popout; activate() only with an exception in part.json", strip.popout?.key === "contractFull" && probe.calls.activate === 0, JSON.stringify(probe.calls));
                        t.check("contract: the popout carries the widget's heading actions", strip.popout.actions.length === 1 && strip.popout.actions[0].icon === "refresh");
                        strip.popout.actions[0].run();
                        t.check("contract: a heading action runs in the widget", probe.calls.refresh === 1);
                        strip.closePopout();
                        hoverSlot.click(Qt.LeftButton);
                        t.check("contract: with exceptions.activate a left click runs activate()", hoverSlot.pill.calls.activate === 1 && strip.popout === null);
                        t.check("display: full (the default) shows the detail", fullSlot.conf.display === "full" && fullSlot.expanded && probe.expanded && probe.detail.shown);
                        t.check("display: compact keeps it folded", compactSlot.conf.display === "compact" && !compactSlot.pill.expanded && !compactSlot.pill.detail.shown);
                        t.check("display: hover is folded at rest", !hoverSlot.pill.expanded);
                        hoverSlot.hovered = true;
                        compactSlot.hovered = true;
                        t.check("display: hover opens it under the pointer, compact stays folded", hoverSlot.pill.expanded && !compactSlot.pill.expanded);
                        hoverSlot.openPopout();
                        t.check("display: hover folds while its popout is open, pointer on it or not", !hoverSlot.pill.expanded);
                        hoverSlot.hovered = false;
                        strip.closePopout();
                        t.check("display: hover stays folded once both are gone", !hoverSlot.pill.expanded);
                        hoverSlot.click(Qt.LeftButton, true);
                        t.check("touch: a tap on a folded pill unfolds it and runs nothing else", hoverSlot.pill.expanded && hoverSlot.pill.calls.activate === 1 && strip.popout === null, hoverSlot.pill.calls.activate);
                        hoverSlot.click(Qt.LeftButton, true);
                        t.check("touch: a tap on the unfolded pill is the left click", hoverSlot.pill.calls.activate === 2);
                        hoverSlot.hovered = false;
                        launched.length = 0;
                        const press = fullSlot.children.find(c => c.pressAndHold !== undefined && c.acceptedButtons === (Qt.LeftButton | Qt.RightButton | Qt.MiddleButton));
                        press.pressAndHold(null);
                        t.check("touch: a press-and-hold on a slot opens its settings page, like the right click", launched.length === 1 && launched[0][1] === "settings" && strip.popout === null, JSON.stringify(launched));
                    }], [() => compactSlot.pill.detail.implicitWidth === 0 && fullSlot.pill.detail.implicitWidth === 40, () => {
                        t.check("display: a folded detail takes no room", compactSlot.pill.detail.implicitWidth === 0 && fullSlot.pill.detail.implicitWidth === 40, [compactSlot.pill.detail.implicitWidth, fullSlot.pill.detail.implicitWidth]);
                        card.spec = { title: "Agenda", width: 300, content: tallContent, actions: [{ icon: "refresh", text: "Refresh", run: () => {} }] };
                    }], [() => {
                        card.actionRow.forceLayout();
                        return card.actionRow.width === 28;
                    }, () => {
                        card.actionRow.forceLayout();
                        t.check("popout card: heading actions sit right of the title, which gives way", card.actionRow.width === 28 && card.actionRow.x + card.actionRow.width === 300 - 10, [card.actionRow.x, card.actionRow.width]);
                        card.spec = { title: "", width: 300, content: tallContent, actions: [{ icon: "refresh", text: "Refresh", run: () => {} }] };
                    }], [() => card.implicitHeight > 100 + 2 * 16 + 12, () => {
                        t.check("popout card: actions without a title keep the heading row", card.implicitHeight > 100 + 2 * 16 + 12, card.implicitHeight);
                    }], [() => t.keepAwake().holding, () => {
                        t.check("keep awake: on holds an idle inhibitor (systemd-inhibit, a stand-in here)", t.keepAwake().on && t.keepAwake().holding);
                        t.keepAwake().toggle();
                    }], [() => !t.keepAwake().holding, () => {
                        t.check("keep awake: off lets it go", !t.keepAwake().on && !t.keepAwake().holding);
                        // The window types exist only on a Wayland connection: drift test's own headless sway.
                        const bar = Qt.createComponent("bar/Bar.qml");
                        t.check("the bar with its windows compiles", bar.status === Component.Ready, bar.errorString());
                        // Privacy's repaint window on a captured monitor, loaded only while one is captured.
                        const frames = Qt.createComponent("kit/services/CaptureFrames.qml");
                        const made = frames.status === Component.Ready ? frames.createObject(t, { monitors: Quickshell.screens.map(x => x.name) }) : null;
                        t.check("privacy: the capture repaint window compiles and is made", !!made, frames.errorString());
                        made?.destroy();
                        const names = s => outputs.pick(s).map(x => x.name).join();
                        t.check("show on: before Hyprland answers, All monitors is every screen", outputs.value === "all" && names(t.screens) === "DP-1,DP-2", names(t.screens));
                        outputs.value = ["Zenit ZEN PZ270Q 0x1"];
                        t.check("show on: before Hyprland answers, a list of monitors is no screen yet", names(t.screens) === "");
                        outputs.monitors = [];
                        t.check("show on: Hyprland's list unreadable, every screen", names(t.screens) === "DP-1,DP-2");
                        outputs.monitors = t.monitors;
                        t.check("show on: only the chosen monitor", JSON.stringify(outputs.names) === '["DP-2"]' && names(t.screens) === "DP-2", names(t.screens));
                        outputs.value = ["Gone Monitor 0x9"];
                        t.check("show on: the chosen monitor not connected, the focused one", names(t.screens) === "DP-1");
                        outputs.value = Qt.binding(() => Config.conf.monitors);
                        t.check("show on: All monitors (the default) is both, left to right", JSON.stringify(outputs.names) === '["DP-2","DP-1"]' && names(t.screens) === "DP-1,DP-2");
                        DriftSettings.set("driftBar", "monitors", ["Larkin Group Limited L27q-35 EXMPL001"]);
                        t.check("show on: follows the setting live", Config.conf.monitors.length === 1 && names(t.screens) === "DP-1", JSON.stringify(Config.conf.monitors));
                        t.check("size: Normal, 44 px strip, 30 px pills, the time on the centre", Config.size === "normal" && strip.background.height === 44 && t.slotOf(strip.sections[1], "date").height === 30 && t.centred(), t.timeCentre());
                        DriftSettings.set("driftBar", "size", "large");
                    }], [t.still(() => strip.background.height === 52 && strip.implicitHeight === 64), () => {
                        const date = t.slotOf(strip.sections[1], "date");
                        t.check("size: Large, a taller strip and pills, larger text and icons", strip.background.height === 52 && strip.implicitHeight === 64 && date.height === 36 && BarLook.look.textSize === 24 && BarLook.look.iconSize === 31 && BarLook.popoutTop === 52 + 23, [strip.background.height, date.height, BarLook.look.textSize]);
                        t.check("size: Large, pills centred in the strip", strip.sections.every(s => s.y + s.height / 2 === strip.background.y + strip.background.height / 2));
                        t.check("size: Large, the bar's app icons grow, popout rows keep the icon step", BarLook.look.barIcon > Sizes.iconL && BarLook.look.iconL === Sizes.iconL, [BarLook.look.barIcon, BarLook.look.iconL]);
                        t.check("size: Large, the time's colon on the screen centre", t.centred(), t.timeCentre());
                        t.check("spacing: Normal, a separator 24 px with its dot in the middle, 2 px between widgets side by side", Config.groupGap === 24 && t.gapsAre(24), t.gapText());
                        DriftSettings.set("driftBar", "groupGap", "large");
                    }], [t.still(() => t.gapsAre(32)), () => {
                        t.check("spacing: Large, a separator 32 px", t.gapsAre(32), t.gapText());
                        t.check("spacing: Large, the colon stays on the centre", t.centred(), t.timeCentre());
                        DriftSettings.set("driftBar", "size", "small");
                    }], [600, () => {
                        DriftSettings.set("driftBar", "groupGap", "small");
                    }], [t.still(() => strip.background.height === 38 && t.gapsAre(12)), () => {
                        t.check("size: Small, a lower strip, smaller text", strip.background.height === 38 && t.slotOf(strip.sections[1], "date").height === 26 && BarLook.look.textSize === 17, [strip.background.height, BarLook.look.textSize]);
                        t.check("spacing: Small, a separator 12 px", t.gapsAre(12), t.gapText());
                        t.check("size and spacing Small: the colon on the centre", t.centred(), t.timeCentre());
                        DriftSettings.set("driftBar", "groupGap", 40);
                        // A pixel value from before the segments is migrated (part.json); one written by hand
                        // is not one of the declared options: the default.
                        t.check("spacing: a value that is not one of its options is the default", Config.spacing === "normal" && Config.groupGap === 24, Config.spacing);
                        DriftSettings.set("driftBar", "groupGap", "normal");
                        DriftSettings.set("driftBar", "size", "normal");
                        // Several writes in a row all land (a reset, a move between zones).
                        // Centre without Time: the zone's middle on the screen centre.
                        DriftSettings.set("driftBar", "centerItems", "weatherMoon,separator,date");
                    }], [t.still(() => Config.size === "normal" && Config.groupGap === 24 && strip.sections[1].ids.join() === "weatherMoon,separator,date"), () => {
                        const c = strip.sections[1];
                        t.check("settings: three writes in a row all land", Config.size === "normal" && Config.groupGap === 24, [Config.size, Config.groupGap]);
                        t.check("centre without Time: the middle of the centre zone on the screen centre", Math.abs(c.x + c.width / 2 - 1280) <= 0.5 && t.gaps(c).length === 1 && t.gaps(c)[0].mark, [c.x, c.width]);
                        // Time not alone, with a separator and a spacer around it: its colon stays.
                        DriftSettings.set("driftBar", "centerItems", "weatherMoon,separator,time,spacer,date");
                        // A spacer on each side pushes the rest against the centre zone.
                        DriftSettings.set("driftBar", "leftItems", "spacer,windowTitle,hello");
                        DriftSettings.set("driftBar", "rightItems", "diskSpace,spacer,quickSettings");
                    }], [t.still(() => strip.sections[0].ids.join() === "spacer,windowTitle,hello" && strip.sections[2].ids.join() === "diskSpace,spacer,quickSettings"), () => {
                        const [left, center, right] = strip.sections;
                        t.check("centre with Time not alone: its colon on the screen centre", t.centred(), t.timeCentre());
                        const spacer = Array.from(center.children).find(c => c.kind === "spacer");
                        t.check("a spacer in the centre zone is as wide as a separator", spacer && spacer.width === Config.groupGap, spacer?.width);
                        const hello = t.slotOf(left, "hello");
                        t.check("a spacer in the left zone: its last widget a spacing away from the centre zone", Math.abs(left.x + hello.x + hello.width - (center.x - Config.groupGap)) <= 1, [left.x + hello.x + hello.width, center.x]);
                        const disk = t.slotOf(right, "diskSpace"), quick = t.slotOf(right, "quickSettings");
                        t.check("a spacer in the right zone: its first widget a spacing after the centre zone, its last at the end", Math.abs(right.x + disk.x - (center.x + center.width + Config.groupGap)) <= 1 && right.x + quick.x + quick.width === 12 + 2536 - 8, [right.x + disk.x, center.x + center.width]);
                        // Settings → Bar's editor on this bar's settings: one drag, and the bar follows.
                        DriftSettings.set("driftBar", "leftItems", "windowTitle");
                        DriftSettings.set("driftBar", "centerItems", "weatherMoon,time,date");
                        const page = {
                            defaults: BarD.defaults,
                            v: k => Config.conf[k],
                            set: (k, v) => DriftSettings.set("driftBar", k, v),
                            setMany: kv => DriftSettings.setMany(Object.keys(kv).map(k => ["driftBar", k, kv[k]]))
                        };
                        t.editor = Qt.createComponent(Qt.resolvedUrl("parts/bar/BarLayoutEditor.qml")).createObject(t, { page: page, width: 880 });
                    }], [t.still(() => t.slotOf(strip.sections[0], "windowTitle") && !strip.sections.some(s => Array.from(s.children).some(c => c.slotId === "notificationBell" && c.visible))), () => {
                        // Super+N without a bell in the bar: the list under the right end, with the
                        // bell's heading, Clear all included.
                        t.check("Super+N without a bell: no bell in the bar", !strip.sections.some(s => Array.from(s.children).some(c => c.slotId === "notificationBell" && c.visible)));
                        strip.toggleNotifications();
                        t.check("Super+N without a bell: the list under the right end, titled, with the bell's heading actions", strip.popout?.key === "notifications" && strip.popout.anchor === strip.sections[2] && strip.popout.title === "Notifications" && JSON.stringify(strip.popout.actions) === JSON.stringify(NotifLink.listActions) && strip.popout.actions[0].run === NotifLink.listActions[0].run, [strip.popout?.anchor === strip.sections[2], JSON.stringify(strip.popout?.actions), strip.popout?.actions?.[0]?.run === NotifLink.listActions[0].run]);
                        card.spec = strip.popout;
                    }], [() => card.content.item?.shownAtOnce === 7, () => {
                        t.check("Super+N without a bell: the list as tall as \"Notifications shown at once\" too", card.content.item?.shownAtOnce === 7, card.content.item?.shownAtOnce);
                        DriftSettings.set("driftNotificationBell", "listShown", 5);
                        const a = Array.from(card.actionRow.children).filter(c => c.modelData);
                        t.check("Super+N without a bell: the heading draws the Clear all icon right of the title", card.heading && a.length === 1 && a[0].modelData.icon === "clear_all" && a[0].Accessible.name === "Clear all" && a[0].visible && card.actionRow.width === 28, a.map(x => x.modelData.icon));
                        t.check("Clear all is NotifLink's clearAll", NotifLink.listActions.length === 1 && typeof NotifLink.listActions[0].run === "function");
                        strip.toggleNotifications();
                        t.check("Super+N again closes it", strip.popout === null);
                        card.spec = null;
                    }], [() => !!t.editor && Array.from(t.editor.children).some(c => c.lifted !== undefined), () => {
                        const ed = t.editor;
                        const rows = Array.from(ed.children).filter(c => c.lifted !== undefined);
                        t.check("editor: a chip per item of each zone, in order", rows.filter(r => r.zone === "center").sort((x, y) => x.x - y.x).map(r => r.itemId).join() === "weatherMoon,time,date" && ed.addable.some(w => w.id === "separator"), rows.map(r => r.zone + ":" + r.itemId).join());
                        // A separator added to the centre, then moved between the weather and the time.
                        ed.add("separator", "center");
                        ed.move("separator", { zone: "center", index: 3 }, { zone: "center", index: 1 });
                    }], [t.still(() => Array.isArray(Config.conf.centerItems) && Config.conf.centerItems.join() === "weatherMoon,separator,time,date"), () => {
                        t.check("editor: the move is stored", Array.isArray(Config.conf.centerItems) && Config.conf.centerItems.join() === "weatherMoon,separator,time,date", Config.conf.centerItems);
                        const g = t.gaps(strip.sections[1]);
                        t.check("editor: the bar follows, a separator between the weather and the time", g.length === 2 && g[0].from === "weatherMoon" && g[0].mark && g[0].px === Config.groupGap && !g[1].mark, JSON.stringify(g));
                        t.check("editor: the colon stays on the centre", t.centred(), t.timeCentre());
                        // A move between zones is one write.
                        const w = DriftSettings.writes;
                        t.editor.move("separator", { zone: "center", index: 1 }, { zone: "left", index: 1 });
                        t.check("editor: a move between zones is one write", DriftSettings.writes === w + 1 && Config.conf.leftItems.join() === "windowTitle,separator", [DriftSettings.writes - w, Config.conf.leftItems]);
                        t.editor.move("separator", { zone: "left", index: 1 }, { zone: "center", index: 1 });
                        // Taken off, the date leaves the bar.
                        t.editor.remove("date", { zone: "center", index: 3 });
                        t.check("editor: taken off, a widget leaves the bar", Config.conf.centerItems.join() === "weatherMoon,separator,time" && !t.slotOf(strip.sections[1], "date"), Config.conf.centerItems);
                        // the Calendar button opens the app of Default Apps; a typed command goes first.
                        const cal = meetingSlot.pill.meetings.calendar;
                        cal.stored = {};
                        cal.appId = "";
                        t.check("calendar: no app and no command, no button", !cal.hasApp && cal.appCommand === null);
                        cal.appId = "cal.desktop";
                        const started = [];
                        const realStart = strip.start;
                        strip.start = (cmd, name) => started.push([cmd, name]);
                        meetingSlot.pill.bar.launch(cal.appCommand, "calendar");
                        strip.popoutLeft();
                        t.check("calendar: with an app chosen in Default Apps, the button starts it by its desktop id", cal.hasApp && started.length === 1 && started[0][0] === "cal.desktop" && started[0][1] === "calendar", JSON.stringify(started));
                        cal.stored = { calendarCommand: "xdg-open https://c.example" };
                        t.check("calendar: a typed command goes before the app", cal.appCommand.join("|") === "sh|-c|xdg-open https://c.example", JSON.stringify(cal.appCommand));
                        strip.start = realStart;
                        cal.stored = Qt.binding(() => DriftSettings.store("driftCalendar"));
                        // drift · Media: no player, no pill.
                        mediaSlot.pill.media.players = [];
                        mediaSlot.pill.media.player = null;
                    }], [() => !mediaSlot.pill.shown && mediaSlot.implicitWidth === 0, () => {
                        t.check("media: with no player the pill is gone and takes no room", !mediaSlot.pill.shown && mediaSlot.implicitWidth === 0, [mediaSlot.pill.shown, mediaSlot.implicitWidth]);
                        t.mediaA = fakePlayer.createObject(t, { dbusName: "org.mpris.MediaPlayer2.a", identity: "Player A", trackTitle: "Song A", trackArtist: "Band A" });
                        t.mediaB = fakePlayer.createObject(t, { dbusName: "org.mpris.MediaPlayer2.b", identity: "Player B", trackTitle: "Song B", isPlaying: false });
                        mediaSlot.pill.media.players = [t.mediaA, t.mediaB];
                        mediaSlot.pill.media.player = t.mediaA;
                    }], [() => mediaSlot.pill.shown && mediaSlot.implicitWidth > 0, () => {
                        t.check("media: while a player plays the pill shows", mediaSlot.pill.shown && mediaSlot.implicitWidth > 0, mediaSlot.implicitWidth);
                        mediaSlot.openPopout();
                        card.spec = strip.popout;
                    }], [() => t.byName(card.content.item, "title")?.text === "Song A", () => {
                        const p = card.content.item;
                        t.check("media popout: the followed player's title, its position and length", t.byName(p, "title")?.text === "Song A" && p.position === 30 && p.length === 200, [t.byName(p, "title")?.text, p.position, p.length]);
                        const rows = [];
                        const walk = it => {
                            if (it.clicked !== undefined && it.name !== undefined && it.selected !== undefined)
                                rows.push(it);
                            for (const c of it.children)
                                walk(c);
                        };
                        walk(p);
                        t.check("media popout: a row per player, the followed one selected", rows.length === 2 && rows.filter(r => r.selected).map(r => r.name).join() === "Player A", rows.map(r => r.name + ":" + r.selected).join());
                        rows.find(r => r.name === "Player B")?.clicked();
                        t.check("media popout: picking the other player switches to it", t.byName(p, "title")?.text === "Song B" && mediaSlot.pill.media.picked === "org.mpris.MediaPlayer2.b" && rows.find(r => r.name === "Player B").selected, t.byName(p, "title")?.text);
                        t.byName(p, "playPause").clicked();
                        t.check("media popout: play on the picked player", t.mediaB.isPlaying && t.mediaA.isPlaying);
                        t.keyTables.position = t.sliderKeys(t.byName(p, "position"));
                        // One key table: the power profiles and the Performance tabs, the volume and the media position.
                        const kt = t.keyTables;
                        // The power profiles are the same Segments (no daemon here: tests/qml/powerprofiles checks their keys).
                        t.check("popout controls: the Performance tabs step with Left and Right and go to the ends with Home and End, as the power profiles", kt.tabs === "ok", JSON.stringify(kt));
                        const wide = t.segmentGaps(segProbe);
                        segProbe.width = Sizes.popoutNarrow - 2 * Sizes.popoutPad;
                        const narrow = t.segmentGaps(segProbe);
                        t.check("popout controls: the power profiles' labels have the same space before the icon and after the name, wide and narrow", wide.length === 3 && t.gapsEven(wide) && t.gapsEven(narrow) && wide[0][0] >= Sizes.spaceXS + Sizes.spaceSM, JSON.stringify([wide, narrow]));
                        // A segment's focus is the kit's FocusRing (no window here: read how it is wired).
                        const focusSeg = segProbe.children[segProbe.children.length - 1].children.find(c => c.key === "balanced");
                        const segRing = t.byName(focusSeg, "focusRing");
                        t.check("popout controls: a segment's focus is the focus ring", !!segRing && segRing.parent.target === focusSeg, !!segRing);
                        t.check("popout controls: Quick Settings' volume and the media position take the same keys and wheel step", kt.volume !== null && kt.volume === kt.position && kt.volume === "[0.05,0.05,-0.05,-0.05,0,1]", JSON.stringify(kt));
                        t.byName(p, "position").moved(0.5);
                        t.check("media popout: seek sets the picked player's position", t.mediaB.position === 100, t.mediaB.position);
                        t.byName(p, "volume").moved(0.2);
                        t.check("media popout: its volume is the player's own", Math.abs(t.mediaB.volume - 0.2) < 1e-9, t.mediaB.volume);
                        strip.closePopout();
                        card.spec = null;
                        t.byName(mediaSlot.pill, "playPause").clicked(null);
                        t.check("media: the pill's icon pauses the followed player", !t.mediaA.isPlaying);
                    }],
                    // step-exempt: paused, the pill must stay this long
                    [300, () => {
                        t.check("media: paused, the pill stays for a while", mediaSlot.pill.shown);
                        mediaSlot.pill.media.players = [];
                        mediaSlot.pill.media.player = null;
                    }], [() => !mediaSlot.pill.shown && mediaSlot.implicitWidth === 0, () => {
                        t.check("media: the players gone, the pill goes", !mediaSlot.pill.shown && mediaSlot.implicitWidth === 0, mediaSlot.implicitWidth);
                        // drift · Voice Call: no call, no pill.
                        callSlot.pill.source = fakeCall;
                    }], [() => !callSlot.pill.shown && callSlot.implicitWidth === 0, () => {
                        t.check("voice call: without a call there is no pill", !callSlot.pill.shown && callSlot.implicitWidth === 0, callSlot.implicitWidth);
                        fakeCall.call = fakeCall.people("Tami");
                    }], [() => callSlot.implicitWidth > 0 && t.byName(callSlot.pill, "face") !== null, () => {
                        t.check("voice call: everybody's face, the user's first, with who talks", callSlot.pill.list.faces.map(m => m.id + m.talking).join() === "Mefalse,Nicofalse,Tamitrue", JSON.stringify(callSlot.pill.list));
                        const face = t.byName(callSlot.pill, "face");
                        fakeCall.call = fakeCall.people("Me");
                        t.check("voice call: somebody starts to talk and the face is the same item, now ringed", t.byName(callSlot.pill, "face") === face && face.talking);
                        t.check("voice call: not muted, no microphone", !t.byName(callSlot.pill, "own").shown);
                        fakeCall.mute = true;
                        t.check("voice call: muted, the struck-out microphone", t.byName(callSlot.pill, "own").shown && callSlot.pill.silence === "mute");
                        fakeCall.deaf = true;
                        t.check("voice call: deafened, the struck-out headphones", callSlot.pill.silence === "deaf");
                        callSlot.pill.quickAction();
                        callSlot.openPopout();
                        card.spec = strip.popout;
                    }], [() => t.byName(card.content.item, "volume") !== null, () => {
                        const p = card.content.item;
                        t.check("voice call popout: the channel, without a card", strip.popout.bare && t.byName(p, "channel").text === "Gaming", t.byName(p, "channel").text);
                        const row = t.byName(p, "Nico");
                        t.check("voice call popout: no pill for oneself", t.byName(p, "Me") === null);
                        t.check("voice call popout: 100% is half a pill", t.byName(row, "volume").wanted === 0 || t.byName(row, "volume").wanted === 0.5);
                        t.byName(row, "volume").moved(0.6);
                        t.byName(row, "volume").moved(t.byName(row, "volume").snap(1.03));
                        t.byName(row, "volume").muteTapped();
                        for (const b of ["mute", "deafen", "leave"])
                            t.byName(p, b).clicked();
                        t.check("voice call popout: volume, mute, deafen and leave reach Discord", fakeCall.did.join() === "mute,Nico 60,Nico 100,silence Nico,mute,deafen,leave", fakeCall.did.join());
                        fakeCall.call = null;
                        strip.closePopout();
                    }], [() => !callSlot.pill.shown && callSlot.implicitWidth === 0, () => {
                        t.check("voice call: hung up, the pill goes", !callSlot.pill.shown && callSlot.implicitWidth === 0, callSlot.implicitWidth);
                        // Everything off by default: shown, in place, full opacity.
                        t.check("burn-in: off by default", BarD.defaults.hideMode === "never" && !BarD.defaults.pixelShift && !BarD.defaults.dimIdle && guard.shown && guard.offset.x === 0 && guard.offset.y === 0 && guard.opacity === 1);
                        // The delays keep today's times.
                        t.check("hide the bar: shows after 250 ms and hides after 800 ms by default", BarD.defaults.showAfterMs === 250 && BarD.defaults.hideAfterMs === 800);
                        // Smart: shown and reserving like Never while no window reaches into the strip.
                        guard.hideMode = "smart";
                        t.check("hide the bar: smart, no window in the strip, it stays and keeps its strip", guard.shown && guard.reserves && guard.hiding);
                        guard.covered = true;
                        t.check("hide the bar: smart, a window in the strip hides it at once and gives the strip back", !guard.shown && !guard.reserves);
                        guard.covered = false;
                        t.check("hide the bar: smart, the window gone, it is back", guard.shown && guard.reserves);
                        guard.hovered = true;
                        guard.covered = true;
                        t.check("hide the bar: smart, a window coming while the pointer is on the bar keeps it until the pointer leaves", guard.shown && guard.revealed);
                        guard.hovered = false;
                        guard.covered = false;
                        guard.hideMode = "always";
                        t.check("burn-in: auto-hide hides the bar at once", !guard.shown);
                        // The reserved strip: "Make room" is the default; away, neither mode reserves.
                        t.check("burn-in: make room is the default, and the hidden bar reserves nothing in either mode", BarD.defaults.autoHideMode === "room" && BarD.defaults.autoHideOpacity === 100 && guard.makeRoom && !guard.reserves && (guard.makeRoom = false) === false && !guard.reserves);
                        guard.makeRoom = true;
                        // A pointer passing over the edge: on and off before the reveal delay.
                        guard.hovered = true;
                        t.check("burn-in: a touch of the edge does not show it at once", !guard.shown);
                        guard.hovered = false;
                        t.check("burn-in: a pointer passing by shows nothing: its reveal is called off", !guard.shown && !guard.revealTimer.running);
                        guard.hovered = true;
                    }], [() => guard.shown, () => {
                        t.check("burn-in: resting on the edge shows it", guard.shown);
                        t.check("burn-in: shown, 'Make room' reserves the strip", guard.reserves);
                        guard.makeRoom = false;
                        t.check("burn-in: shown, 'Over windows' reserves nothing", !guard.reserves);
                        guard.makeRoom = true;
                        guard.popoutOpen = true;
                        guard.hovered = false;
                    }],
                    // step-exempt: the guard must stay shown while a popout is open
                    [250, () => {
                        t.check("burn-in: it stays while a popout is open", guard.shown && guard.reserves);
                        guard.popoutOpen = false;
                        t.check("burn-in: the popout closed, it waits a moment", guard.shown);
                    }], [() => !guard.shown, () => {
                        t.check("burn-in: then it hides and gives the strip back", !guard.shown && !guard.reserves);
                        guard.hideMode = "never";
                        t.check("burn-in: auto-hide off shows it again, reserving its strip in either mode", guard.shown && guard.reserves && (guard.makeRoom = false) === false && guard.reserves);
                        guard.makeRoom = true;
                        guard.pixelShift = true;
                        t.check("burn-in: the shift starts where the path starts", guard.offset.x === -1 && guard.offset.y === -1, JSON.stringify(guard.offset));
                    }], [() => guard.step > 0, () => {
                        t.check("burn-in: the shift moves one pixel at a time", guard.step > 0 && Math.abs(guard.offset.x) <= 1 && Math.abs(guard.offset.y) <= 1, JSON.stringify([guard.step, guard.offset]));
                        guard.pixelShift = false;
                        t.check("burn-in: shift off puts it back", guard.offset.x === 0 && guard.offset.y === 0);
                        guard.dim = true;
                        guard.dimOpacity = 0.3;
                        guard.idle = true;
                        t.check("burn-in: idle dims it", guard.opacity === 0.3);
                        guard.popoutOpen = true;
                        t.check("burn-in: not while a popout is open", guard.opacity === 1);
                        guard.popoutOpen = false;
                        guard.idle = false;
                        t.check("burn-in: input brings it back", guard.opacity === 1);
                        guard.dim = false;
                        // A popout opened and closed again in one event round never showed;
                        // its window must not stay mapped (it would take every click below the bar).
                        strip.closePopout();
                        t.popLayer = popLayerComp.createObject(t, { strip: strip });
                        const p = { key: "twice", anchor: strip.sections[2], content: null };
                        strip.togglePopout(p);
                        t.check("popout window: maps as the popout opens", !!t.popLayer && t.popLayer.mapped);
                        strip.togglePopout(p);
                    }], [() => !t.popLayer.mapped && !t.popLayer.shown, () => {
                        t.check("popout window: opened and closed in one event round, unmapped", !t.popLayer.mapped && !t.popLayer.shown && strip.popout === null, [t.popLayer.mapped, t.popLayer.shown]);
                        strip.togglePopout({ key: "once", anchor: strip.sections[2], content: null });
                    }], [() => t.popLayer.shown, () => {
                        t.check("popout window: opened, it shows", t.popLayer.mapped && t.popLayer.shown);
                        strip.closePopout();
                    }], [() => !t.popLayer.mapped, () => {
                        t.check("popout window: closed, unmapped once the card has left", !t.popLayer.mapped && !t.popLayer.shown);
                        t.popLayer.destroy();
                        // Workspace dots on a monitor of their own: Hyprland's workspaces as they come and go.
                        t.wsSet([1, 2], 1);
                    }], [() => t.wsCells().length === 2 && dotsTest.present && !t.wsMoving(), () => {
                        t.wsBefore = t.wsCells();
                        t.wsSet([1, 2, 3], 3);
                    }], [() => t.wsCells().length === 3 && !t.wsMoving(), () => {
                        const now = t.wsCells();
                        t.check("workspace dots: a new workspace keeps the dots that were there (same delegates)", now[0] === t.wsBefore[0] && now[1] === t.wsBefore[1], now.map(c => c.key).join());
                        t.check("workspace dots: the new one grew in and is the active pill", now[2].width === 30 && now[0].width === 16, now.map(c => c.width).join());
                        t.wsSet([1, 3], 1);
                    }], [() => t.wsCells().some(c => c.leaving), () => {
                        const leaving = t.wsCells().find(c => c.leaving);
                        t.check("workspace dots: one that goes is still there, shrinking", leaving.key === "2" && leaving.width > 0, leaving.key + " " + leaving.width);
                    }], [() => t.wsCells().length === 2 && !t.wsMoving(), () => {
                        const now = t.wsCells();
                        t.check("workspace dots: then it is gone and the others are the same delegates", now[0] === t.wsBefore[0] && now.map(c => c.key).join() === "1,3", now.map(c => c.key).join());
                        Workspaces.workspaces = [];
                        Workspaces.monitors = [];
                    }]])

        // Workspace dots (WorkspaceDots.qml) on a made-up monitor, fed through the shared Workspaces.
        property var wsBefore: []
        function wsSet(ids, active) {
            Workspaces.workspaces = ids.map(id => ({ id: id, monitor: "DP-9" }));
            Workspaces.monitors = [{ name: "DP-9", activeWorkspace: { id: active } }];
        }
        function wsCells() {
            const out = [];
            const walk = item => {
                for (const c of item.children) {
                    if (c.key !== undefined && c.leaving !== undefined)
                        out.push(c);
                    else
                        walk(c);
                }
            };
            walk(dotsTest);
            return out;
        }
        function wsMoving() {
            // A DriftReveal per dot: its width is its dot's room once it stands, none once it
            // left; the dot itself is 8 px, the active pill 22 (each with spaceS around).
            return wsCells().some(c => c.width !== Math.round(c.shown ? c.natW : 0) || (c.natW !== 16 && c.natW !== 30));
        }
        WorkspaceDots {
            id: dotsTest
            bar: ({ screen: { name: "DP-9" } })
        }
    }
}
