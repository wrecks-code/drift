import QtQuick
import Quickshell
import "kit/qs"
import "player.js" as Player

// Headless test: the OSD's card in every style, state and size, without its window. Checks
// that what it shows is centred, that the card keeps its size while the value changes, that each
// style shows what it should and holds still with "Reduce motion", that a player is named with its
// icon (or "Player volume" and the speaker when it cannot be), and that one change shows one card.
// `drift test` links every file of surfaces/osd in next to this one.
ShellRoot {
    Item {
        id: t

        TestRun {
            id: run
        }
        function check(name, ok, info) {
            run.check(name, ok, info);
        }
        function near(a, b) {
            return Math.abs(a - b) <= 1;
        }
        // What the card shows: its visible texts and icons, and the box around them.
        function shown(item, out) {
            for (const ch of item.children) {
                if (!ch.visible)
                    continue;
                // Card.qml names its icons, texts and bar "ink".
                if (ch.objectName === "ink")
                    out.push(ch);
                else
                    t.shown(ch, out);
            }
            return out;
        }
        function texts() {
            return t.shown(card, []).filter(x => x.font !== undefined && x.text !== "").map(x => x.text);
        }
        function shownApp() {
            return t.shown(card, []).some(x => x.px !== undefined && x.children.some(a => a.visible && a.source !== undefined && a.kind === undefined));
        }
        function ink() {
            const items = t.shown(card, []).filter(x => !(x.font !== undefined && x.text === ""));
            let l = 1e9, r = -1e9, top = 1e9, b = -1e9;
            for (const x of items) {
                const p = x.mapToItem(card, 0, 0);
                const w = x.font !== undefined ? Math.min(x.width, x.contentWidth) : x.width;
                const left = x.font !== undefined && x.horizontalAlignment === Text.AlignHCenter ? p.x + (x.width - w) / 2 : p.x;
                l = Math.min(l, left);
                r = Math.max(r, left + w);
                top = Math.min(top, p.y);
                b = Math.max(b, p.y + x.height);
            }
            return { x: l, y: top, w: r - l, h: b - top };
        }

        readonly property var heights: ({ small: 48, normal: 56, large: 67 })

        readonly property var bars: [
            { name: "volume", kind: "speaker", level: 2, value: 0.82, label: "Volume", text: "82%" },
            { name: "app name", kind: "speaker", level: 2, value: 0.82, label: "Player volume", title: "Jellyfin Desktop", text: "82%" },
            { name: "app icon", kind: "speaker", level: 2, value: 0.82, label: "Player volume", title: "Jellyfin Desktop", app: "drift-test-app", text: "82%" },
            { name: "muted", kind: "speaker", level: 0, value: 0.82, label: "Volume", text: "Muted", flag: true },
            { name: "0%", kind: "speaker", level: 0, value: 0, label: "Volume", text: "0%" },
            { name: "100%", kind: "speaker", level: 2, value: 1, label: "Volume", text: "100%" },
            { name: "brightness", kind: "sun", level: 2, value: 0.55, label: "Brightness", text: "55%" }
        ]

        // Two outputs, DP-2 left of DP-1 (Hyprland's list), DP-1 focused.
        readonly property var outputs: [
            { name: "DP-1", description: "Larkin Group Limited L27q-35 EXMPL001 (DP-1)", model: "L27q-35", x: 2560, y: 0, focused: true },
            { name: "DP-2", description: "Zenit ZEN PZ270Q 0x1 (DP-2)", model: "ZEN PZ270Q", x: 0, y: 0, focused: false }
        ]

        ShowOn {
            id: showOn
            monitors: t.outputs
            focused: "DP-1"
        }

        Card {
            id: card
            // The desktop entries load on the first lookup: make it before the checks run.
            info: ({ app: "drift-test-app" })
        }

        // Waits for the desktop entries (the player by its app needs them), not a fixed time.
        property var osd: null
        // step-exempt: the 300 ms step checks that no window comes in that time
        Component.onCompleted: run.steps([[() => DesktopEntries.applications.values.some(e => e.id === "drift-test-app"), () => t.cards()], [300, () => {
                    // Only that nothing happens in that time.
                    t.check("the monitors answer after the hold: still no window a moment later", !t.osd.mapped && !t.osd.shown);
                    t.osd.destroy();
                    // A track change through the OSD's own sources, with a stand-in player.
                    t.events = Qt.createComponent("Events.qml").createObject(t, { player: null });
                    t.events.popup.connect(d => t.popups.push(d));
                    t.mediaA = fakePlayer.createObject(t, { dbusName: "org.mpris.MediaPlayer2.drift-test-app.instance_1", identity: "Drift Test", trackTitle: "Song A", trackArtist: "Band A" });
                    t.events.player = t.mediaA;
                }], [() => t.events.playerArmed, () => {
                    t.check("track: the player's first track shows nothing", t.popups.length === 0, JSON.stringify(t.popups));
                    t.mediaA.trackTitle = "Song B";
                    t.check("track: a new track shows the media card once, with the player's icon, title and artist", t.popups.length === 1 && t.popups[0].kind === "track" && t.popups[0].title === "Song B" && t.popups[0].artist === "Band A" && t.popups[0].app === "drift-test-app", JSON.stringify(t.popups));
                    t.mediaA.trackTitle = "Song B";
                    t.mediaA.isPlaying = false;
                    t.mediaA.trackTitle = "Song C";
                    t.check("track: the same track again, or a change while paused, shows nothing more", t.popups.length === 1, JSON.stringify(t.popups));
                    t.mediaB = fakePlayer.createObject(t, { dbusName: "org.mpris.MediaPlayer2.other", identity: "Other", trackTitle: "Song D" });
                    t.events.player = t.mediaB;
                    t.check("track: another player's first track shows nothing", t.popups.length === 1, JSON.stringify(t.popups));
                }], [() => t.events.armed && t.events.playerArmed, () => {
                    t.volumeEnds();
                    t.events.destroy();
                }]])
        // A step at the end of the range changes nothing, its card comes from the key or the wheel.
        function volumeEnds() {
            const shown = (what, act) => {
                t.popups = [];
                t.events.lastVolume = null;
                act();
                return t.popups.map(p => p[what]).join("|");
            };
            t.events.percent = 100;
            t.check("volume: up at 100 % shows its card, each time", shown("text", () => {
                t.events.volumeStep(1);
                t.events.volumeStep(1);
            }) === "100%|100%", JSON.stringify(t.popups));
            t.check("volume: its water stands still there", t.popups[0]?.from === 1 && t.popups[0]?.value === 1, JSON.stringify(t.popups));
            t.check("volume: down from 100 % shows one card, with the new value", shown("text", () => {
                t.events.volumeStep(-1);
                t.events.percent = 97;
            }) === "97%", JSON.stringify(t.popups));
            t.events.percent = 0;
            t.check("volume: down at 0 % shows its card, up nothing before the change", shown("text", () => {
                t.events.volumeStep(-1);
                t.events.volumeStep(1);
            }) === "0%", JSON.stringify(t.popups));
            t.events.muted = true;
            t.check("volume: muted at 0 %, the step unmutes: one card, from the change", shown("text", () => {
                t.events.volumeStep(-1);
                t.events.muted = false;
            }) === "0%", JSON.stringify(t.popups));
            t.mediaB.volumeSupported = true;
            t.mediaB.volume = 1;
            t.check("player volume: up at 100 % shows the player's card, down nothing before the change", shown("title", () => {
                t.events.playerVolumeStep(1);
                t.events.playerVolumeStep(-1);
            }) === "Other" && t.popups[0].text === "100%", JSON.stringify(t.popups));
            t.mediaB.volumeSupported = false;
            t.check("player volume: a player without one shows nothing", shown("text", () => t.events.playerVolumeStep(-1)) === "", JSON.stringify(t.popups));
        }
        property var events: null
        property var popups: []
        property var mediaA: null
        property var mediaB: null
        Component {
            id: fakePlayer
            QtObject {
                property string dbusName: ""
                property string identity: ""
                property string desktopEntry: ""
                property bool isPlaying: true
                property string trackTitle: ""
                property string trackArtist: ""
                property bool volumeSupported: false
                property real volume: 0
            }
        }
        function cards() {
            // When a track change shows: switch, player, playing, fullscreen, title, a new track.
            const k = (who, title) => who + "\n" + title + "\nBand";
            const base = { enabled: true, armed: true, playing: true, fullscreen: false, title: "B", key: k("a", "B"), last: k("a", "A") };
            const cases = [["a new track", {}, true], ["switched off", { enabled: false }, false], ["a new player", { armed: false }, false],
                           ["another player's key", { last: k("b", "A") }, false], ["paused", { playing: false }, false],
                           ["over fullscreen", { fullscreen: true }, false], ["no title", { title: "" }, false], ["the same track", { last: k("a", "B") }, false]];
            for (const [name, o, want] of cases)
                t.check("track shows: " + name, Player.showsTrack(Object.assign({}, base, o)) === want);
            t.check("track key: player, title, artist; none without a player", Player.trackKey({ dbusName: "x", trackTitle: "T", trackArtist: "A" }) === "x\nT\nA" && Player.trackKey(null) === "");
            // The window types exist only on a Wayland connection: drift test's own headless sway.
            const win = Qt.createComponent("Osd.qml");
            t.check("the surface with its window compiles", win.status === Component.Ready, win.errorString());
            const want = [
                ["focused", ["DP-1"]],
                ["all", ["DP-2", "DP-1"]],
                [["Larkin Group Limited L27q-35 EXMPL001"], ["DP-1"]],
                [["Zenit ZEN PZ270Q 0x1", "Larkin Group Limited L27q-35 EXMPL001"], ["DP-2", "DP-1"]],
                [["Gone Monitor 0x9"], ["DP-1"]],
                [undefined, ["DP-1"]]
            ];
            for (const [value, names] of want) {
                showOn.value = value;
                t.check("show on " + JSON.stringify(value ?? "unset"), JSON.stringify(showOn.names) === JSON.stringify(names), JSON.stringify(showOn.names));
            }
            // A player: named by itself, by its D-Bus name when it gave no name (Jellyfin's
            // Flatpak), or not at all.
            const entries = DesktopEntries.applications.values;
            const jellyfin = [{ id: "org.jellyfin.JellyfinDesktop", name: "Jellyfin" }];
            const players = [
                ["own name and entry", { identity: "Jellyfin", desktopEntry: "org.jellyfin.JellyfinDesktop", dbusName: "org.mpris.MediaPlayer2.JellyfinDesktop.profile_ad4e" }, jellyfin, "Jellyfin", "org.jellyfin.JellyfinDesktop"],
                ["no answer, by its D-Bus name", { identity: "", desktopEntry: "", dbusName: "org.mpris.MediaPlayer2.JellyfinDesktop.profile_ad4e" }, jellyfin, "Jellyfin", "org.jellyfin.JellyfinDesktop"],
                ["by its name alone", { identity: "Jellyfin", desktopEntry: "", dbusName: "org.mpris.MediaPlayer2.jf" }, jellyfin, "Jellyfin", "org.jellyfin.JellyfinDesktop"],
                ["an instance suffix", { identity: "", desktopEntry: "", dbusName: "org.mpris.MediaPlayer2.drift-test-app.instance_1_84" }, entries, "Drift Test", "drift-test-app"],
                ["a borrowed entry that is not installed (Brave says chromium-browser)", { identity: "Brave", desktopEntry: "chromium-browser", dbusName: "org.mpris.MediaPlayer2.brave.instance1320" }, [{ id: "brave-browser", name: "Brave" }], "Brave", "brave-browser"],
                ["unknown", { identity: "", desktopEntry: "", dbusName: "org.mpris.MediaPlayer2.nothing.instance2" }, entries, "", ""],
                ["no player", null, entries, "", ""]
            ];
            for (const [name, player, list, title, app] of players) {
                const w = Player.who(player, list);
                t.check("player " + name, w.title === title && w.app === app, JSON.stringify(w));
            }
            // A named player shows its name and icon, an unknown one "Player volume" and the speaker.
            for (const size of ["small", "normal", "large"]) {
                card.size = size;
                const named = Player.who({ dbusName: "org.mpris.MediaPlayer2.drift-test-app.instance_1_84" }, entries);
                card.info = { kind: "speaker", level: 2, value: 0.88, label: "Player volume", title: named.title, app: named.app, text: "88%" };
                t.check(size + " named player: its name and icon", t.texts().includes("Drift Test") && t.shownApp(), JSON.stringify(t.texts()) + " " + card.appSource);
                const unknown = Player.who({ dbusName: "org.mpris.MediaPlayer2.nothing" }, entries);
                card.info = { kind: "speaker", level: 2, value: 0.88, label: "Player volume", title: unknown.title, app: unknown.app, text: "88%" };
                t.check(size + " unknown player: Player volume and the speaker", t.texts().includes("Player volume") && !t.shownApp(), JSON.stringify(t.texts()));
            }
            // One change, one card: the other source's card within 500 ms is an echo.
            const echoes = [
                [null, "player", 0, false],
                [{ source: "system", at: 1000 }, "player", 1200, true],
                [{ source: "system", at: 1000 }, "player", 1600, false],
                [{ source: "player", at: 1000 }, "player", 1050, false],
                [{ source: "player", at: 1000 }, "system", 1100, true]
            ];
            for (const [last, source, now, echo] of echoes)
                t.check("echo " + JSON.stringify(last) + " then " + source + " at " + now, Player.echo(last, source, now, 500) === echo);
            // The one look at every size: centred, the app's icon only for an app, the name and
            // the value, one size whatever the value, a real step from size to size.
            const seen = [];
            for (const size of ["small", "normal", "large"]) {
                card.size = size;
                let box = null;
                for (const d of t.bars) {
                    card.info = d;
                    const n = size + " " + d.name + ": ";
                    const ink = t.ink();
                    t.check(n + "centred across", t.near(ink.x, card.width - ink.x - ink.w), JSON.stringify(ink) + " in " + card.width);
                    t.check(n + "centred down", t.near(ink.y, card.height - ink.y - ink.h), JSON.stringify(ink) + " in " + card.height);
                    t.check(n + "app icon only for an app", t.shownApp() === !!d.app, card.appSource);
                    const want = [d.title ?? d.label, d.text];
                    t.check(n + "shows " + JSON.stringify(want), JSON.stringify(t.texts()) === JSON.stringify(want), JSON.stringify(t.texts()));
                    t.check(n + "a water pill at its level", card.layout === "waterPill" && card.level === d.value && card.radius === card.height / 2, [card.layout, card.level]);
                    if (box === null)
                        box = [card.width, card.height];
                    t.check(n + "one size whatever the value", card.width === box[0] && card.height === box[1], card.width + "x" + card.height + " vs " + box);
                }
                seen.push({ h: card.height, w: card.width });
                // A track change: the player's icon, the title and the artist, centred, no water.
                card.info = { kind: "track", value: -1, label: "Drift Test", app: "drift-test-app", title: "Weightless", artist: "Marconi Union" };
                const mi = t.ink();
                t.check(size + " track: centred, its icon, title and artist", t.near(mi.x, card.width - mi.x - mi.w) && t.near(mi.y, card.height - mi.y - mi.h) && t.shownApp() && t.texts().join("|").includes("Weightless") && t.texts().join("|").includes("Marconi Union"), JSON.stringify(mi) + " " + JSON.stringify(t.texts()));
                t.check(size + " track: no water level", card.level < 0 && card.layout === "plain");
                // No level (lock keys): the icon and the text, centred, no water.
                card.info = { kind: "keyboard", value: -1, text: "Caps Lock on" };
                const ink = t.ink();
                t.check(size + " text only: centred, the text shown", t.near(ink.x, card.width - ink.x - ink.w) && t.near(ink.y, card.height - ink.y - ink.h) && t.texts().join() === "Caps Lock on", JSON.stringify(ink) + " " + JSON.stringify(t.texts()));
                t.check(size + " text only: no water", card.level < 0);
            }
            for (let i = 1; i < seen.length; i++)
                t.check("size step " + i + " is bigger", seen[i].h > seen[i - 1].h && seen[i].w > seen[i - 1].w, JSON.stringify(seen));
            card.size = "huge";
            card.info = t.bars[0];
            t.check("an unknown size falls back to normal", card.height === 56, card.height);
            // "Reduce motion": the water stands at its level; without, it moves there from the value before.
            card.info = { kind: "speaker", value: 0.5, from: 0.48, label: "Volume", text: "50%" };
            card.motion = { reduceMotion: true };
            card.restart(true);
            t.check("with Reduce motion: nothing moves", !card.moving && card.shownLevel === 0.5, card.shownLevel);
            card.motion = {};
            card.restart(true);
            t.check("without: on the way in its water starts at the value before, not at 0", card.moving && Math.abs(card.shownLevel - 0.48) < 0.001, card.shownLevel);
            card.info = { kind: "sun", value: 0.8, from: 0.75, label: "Brightness", text: "80%" };
            card.restart(false);
            t.check("another source while it shows: from its own value before", Math.abs(card.shownLevel - 0.75) < 0.001, card.shownLevel);
            card.info = { kind: "sun", value: 0.9, from: 0.8, label: "Brightness", text: "90%" };
            card.restart(false);
            t.check("the next step while it moves: from where it stands", Math.abs(card.shownLevel - 0.75) < 0.001, card.shownLevel);
            // The monitors' answer comes after the hold ran out (none runs here): the
            // window is not mapped, now or a moment later.
            const osd = win.createObject(t);
            osd.reveal(t.outputs, "DP-1");
            t.check("the monitors answer after the hold: no window", !!osd && !osd.mapped && !osd.shown);
            t.osd = osd;
            // The settings page's sample card: at once, on the monitor it names.
            const sample = win.createObject(t);
            sample.preview("DP-2");
            t.check("preview: the sample card on the monitor named", sample.mapped && JSON.stringify(sample.targets) === JSON.stringify(["DP-2"]) && sample.data.text === "50%", JSON.stringify(sample.targets));
            sample.destroy();
            // at "Bottom" the card sits above the dock while it shows on that monitor.
            const rc = Qt.createComponent("parts/dock/DockRoom.qml");
            t.check("dock room compiles", rc.status === Component.Ready, rc.errorString());
            const room = rc.createObject(t, { appid: "driftosd" });
            t.check("dock room: none until the dock says it is up", room.room("DP-1") === 0, room.room("DP-1"));
            room.set("DP-1", true);
            t.check("dock room: icon, indicator and gap where it is up, none elsewhere", room.room("DP-1") === 128 + 14 + 10 && room.room("DP-2") === 0, room.room("DP-1") + " / " + room.room("DP-2"));
            room.set("DP-1", false);
            t.check("dock room: none once it went", room.room("DP-1") === 0, room.room("DP-1"));
            room.destroy();
        }
    }
}
