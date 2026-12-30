import QtQuick
import Quickshell
import "services"
import "qs"

// Headless test: kit/services run once per process, however many widgets (one per bar) hold
// them, and stop when the last one lets go. Only services that read /proc are started here.
ShellRoot {
    Item {
        id: t

        // ProcPaths' reads: each one sets its paths.
        property int procReads: 0
        Connections {
            target: ProcPaths
            function onPathsChanged() {
                t.procReads++;
            }
        }

        // Each step: [cond, fn] runs fn once cond() holds, [ms, fn] after ms, only to check that
        // something did not happen or for a capture's length (tests/qml/TestRun.qml).
        TestRun {
            id: run
        }
        function check(name, ok, info) {
            run.check(name, ok, info);
        }

        property int bars: 3
        property int loadBars: 3
        property bool lastHolds: true

        // One widget per bar.
        Repeater {
            model: t.bars
            Item {
                ServiceRef {
                    service: Traffic
                }
            }
        }
        Repeater {
            id: load
            model: t.loadBars
            Item {
                property alias ref: r
                ServiceRef {
                    id: r
                    service: SystemLoad
                    modules: ["memory"]
                    active: index < 2 || t.lastHolds
                }
            }
        }

        // A long-running watcher (kit/services/Watch.qml): back when it is killed, off
        // for good when its program is missing, gone when nobody wants it.
        property int firstPid: 0
        Watch {
            id: watch
            command: ["sh", "-c", "exec sleep 600"]
        }
        Watch {
            id: missing
            command: ["drift-test-no-such-program"]
        }
        // An agent that can't start: tried again with a growing pause, then given up. The
        // pause it waited before each comeback, as it set it: the time measured between starts
        // also holds how long a busy machine took to start `sh`.
        property var agentPauses: []
        AgentProcess {
            id: failing
            firstBackoffMs: 50
            command: ["sh", "-c", "exit 3"]
            onStarted: if (restarts > 0)
                t.agentPauses = t.agentPauses.concat([again.interval])
        }
        AppInfo {
            id: info
        }

        Component.onCompleted: run.steps([
            [() => Traffic.refCount === 3 && SystemLoad.moduleRefs.memory === 3, () => {
                    t.check("three bars, one Traffic: three references, running", Traffic.refCount === 3 && Traffic.active, Traffic.refCount);
                    t.check("SystemLoad counts per module", SystemLoad.moduleRefs.memory === 3 && !SystemLoad.cpuOn && !SystemLoad.gpuOn, JSON.stringify(SystemLoad.moduleRefs));
                }],
            [() => Traffic.sampledAt > 0 && SystemLoad.totalMemoryMB > 0 && SystemLoad.memoryPercent > 0, () => {
                    t.check("Traffic sampled /proc/net/dev", Traffic.sampledAt > 0);
                    t.check("memory read from /proc/meminfo", SystemLoad.totalMemoryMB > 0 && SystemLoad.memoryPercent > 0, SystemLoad.totalMemoryMB);
                    load.itemAt(0).ref.modules = ["cpu"];
                }],
            [() => SystemLoad.moduleRefs.cpu === 1, () => {
                    t.check("changing a reference's modules moves its count", SystemLoad.moduleRefs.memory === 2 && SystemLoad.moduleRefs.cpu === 1 && SystemLoad.refCount === 3, JSON.stringify(SystemLoad.moduleRefs));
                    t.lastHolds = false;
                }],
            [() => SystemLoad.refCount === 2, () => {
                    t.check("an inactive ServiceRef lets go", SystemLoad.refCount === 2 && SystemLoad.moduleRefs.memory === 1, JSON.stringify(SystemLoad.moduleRefs));
                    t.bars = 1;
                }],
            [() => Traffic.refCount === 1, () => {
                    t.check("two bars gone: the third keeps Traffic running", Traffic.refCount === 1 && Traffic.active, Traffic.refCount);
                    t.bars = 0;
                    t.loadBars = 0;
                }],
            [() => Traffic.refCount === 0 && SystemLoad.refCount === 0, () => {
                    t.check("last bar gone: Traffic stops and forgets its rates", Traffic.refCount === 0 && !Traffic.active && Traffic.downMbps === 0 && Traffic.last === null);
                    t.check("last bar gone: SystemLoad stops every module", SystemLoad.refCount === 0 && !SystemLoad.cpuOn && !SystemLoad.memoryOn, JSON.stringify(SystemLoad.moduleRefs));
                    // No location set by hand (settings in weather-auto/config, XDG_CONFIG_HOME): coordinates from the IP lookup; no weather download here.
                    Weather.providers = [];
                    Weather.cachePath = "/nonexistent/drift-test-weather.json";
                    Weather.locateUrl = Qt.resolvedUrl("weather-auto/ip-location.json");
                    Weather.locationPath = Quickshell.env("HOME") + "/drift-test-location.json";
                }],
            [300, () => {
                    Weather.addRef();
                }],
            [() => Weather.coords?.lat === 52.52 && Weather.locatedAt > 0, () => {
                    t.check("weather: auto location from the IP lookup", Weather.autoLocation && Weather.coords?.lat === 52.52 && Weather.coords?.lon === 13.4, JSON.stringify(Weather.coords));
                    t.check("weather: the found location is kept for the night light", Weather.locatedAt > 0, Weather.locatedAt);
                    // Every source failing (none here) starts the backoff; the minute timer's stale
                    // check then tries nothing until the retry comes, three "minutes" running.
                    Weather.refresh();
                    const failed = Weather.failures;
                    for (let minute = 0; minute < 3; minute++)
                        Weather.refreshIfStale();
                    t.check("weather: no try while the backoff runs", failed >= 1 && Weather.backingOff && Weather.failures === failed, [failed, Weather.backingOff, Weather.failures].join());
                    Weather.removeRef();
                    watch.wanted = true;
                    missing.wanted = true;
                }],
            [() => watch.running && watch.processId > 0 && missing.gaveUp, () => {
                    t.check("watch: runs while wanted", watch.running && watch.processId > 0, watch.processId);
                    t.check("watch: a missing program is not tried again", missing.gaveUp && !missing.running && missing.restarts === 0, [missing.gaveUp, missing.restarts]);
                    t.firstPid = watch.processId;
                    watch.signal(9);
                }],
            [() => watch.running && watch.restarts === 1 && watch.processId !== t.firstPid, () => {
                    t.check("watch: killed, it is back after a second", watch.running && watch.restarts === 1 && watch.processId !== t.firstPid, [watch.running, watch.restarts]);
                    watch.wanted = false;
                }],
            [() => !watch.running, () => {
                    t.check("watch: ends when nobody wants it, and stays off", !watch.running && watch.restarts === 1, [watch.running, watch.restarts]);
                    failing.wanted = true;
                    // nethogs' stand-in: one full block, then it waits.
                    Traffic.hogsCommand = ["sh", "-c", "printf 'Refreshing:\\n'; printf 'firefox/4242/1000\\t1.5\\t20.0\\n'; printf 'Refreshing:\\n'; exec sleep 600"];
                    Traffic.addRef(["apps"]);
                }],
            [() => failing.gaveUp && Traffic.apps.length === 1, () => {
                    const pauses = t.agentPauses;
                    t.check("agent: one that can't start is tried again with a growing pause, then given up", failing.gaveUp && !failing.running && failing.restarts === 4 && pauses.length === 4 && pauses.every((g, i) => i === 0 || g > pauses[i - 1]), JSON.stringify([failing.gaveUp, failing.restarts, pauses]));
                    failing.wanted = false;
                    t.check("traffic: the apps of nethogs' last block", Traffic.apps.length === 1 && Traffic.apps[0].pid === 4242 && Traffic.appsWatch.running, JSON.stringify(Traffic.apps));
                    Traffic.appsWatch.signal(9);
                }],
            [() => Traffic.apps.length === 0 && Traffic.appBlocks === 0, () => {
                    t.check("traffic: nethogs ended, the list is empty, not frozen", Traffic.apps.length === 0 && Traffic.appBlocks === 0, JSON.stringify(Traffic.apps));
                }],
            [() => Traffic.appsWatch.running && Traffic.appsWatch.restarts === 1 && Traffic.apps.length === 1, () => {
                    t.check("traffic: nethogs is back by itself", Traffic.appsWatch.running && Traffic.appsWatch.restarts === 1 && Traffic.apps.length === 1, [Traffic.appsWatch.restarts, Traffic.apps.length]);
                    Traffic.removeRef(["apps"]);
                }],
            [() => !Traffic.appsWatch.running && Traffic.apps.length === 0, () => {
                    t.check("traffic: nobody wants the apps, nethogs stops", !Traffic.appsWatch.running && Traffic.apps.length === 0);
                    // A rule that does not compile is skipped; the others still apply.
                    info.substitutions = [{ type: "regex", pattern: "(", replacement: "broken" }, { type: "exact", pattern: "Code", replacement: "code-oss" }, { type: "regex", pattern: "^steam_(\\d+)$", replacement: "game-$1" }];
                    t.check("app info: a broken regex is skipped, the next rules apply", info.replaced("Code") === "code-oss" && info.replaced("steam_7") === "game-7" && info.replaced("org.gnome.Nautilus") === "org.gnome.Nautilus", [info.replaced("Code"), info.replaced("steam_7")]);
                    t.check("app info: every app still gets a name", info.app("org.gnome.Nautilus").name !== "", JSON.stringify(info.app("org.gnome.Nautilus")));
                    // The process cache keeps a pid only while it runs the same process.
                    ProcPaths.paths = { "10": ["/usr/bin/a"], "11": ["/usr/bin/b"], "13": ["/usr/bin/c"] };
                    ProcPaths.starts = { "10": "500", "11": "600", "13": "700" };
                    const m = ProcPaths.merged("=10\t500\n=11\t650\n12\t/usr/bin/d\n@12\t/usr/bin/d --profile=x\n=12\t900\n", ["12"], ["10", "11", "13"]);
                    t.check("proc paths: a gone or reused pid goes, a running one stays, a new one comes in", JSON.stringify(m.paths) === JSON.stringify({ "10": ["/usr/bin/a"], "12": ["/usr/bin/d"] }) && m.starts["12"] === "900" && m.commands["12"] === "/usr/bin/d --profile=x" && m.commands["10"] === "", JSON.stringify(m));
                    // Two profiles of one program are two apps: the options of the command line say which.
                    const work = { id: "chat-work", command: ["chat", "--store=a", "--user-data-dir=/home/x/.config/Chat-Work", "%U"] };
                    const lab = { id: "chat-lab", command: ["chat", "--store=a", "--user-data-dir=/home/x/.config/Chat"] };
                    EntryLists.lists = { [work.id]: work, [lab.id]: lab };
                    const profile = line => AppLookup.profileIn([work, lab], ["--store=a"], line)?.id ?? "";
                    t.check("app lookup: a second profile by its command line", profile("/opt/chat --store=a --user-data-dir=/home/x/.config/Chat-Work") === "chat-work" && profile("/opt/chat --store=a --user-data-dir=/home/x/.config/Chat ") === "chat-lab" && profile("/opt/chat --store=a") === "", [profile("/opt/chat --store=a --user-data-dir=/home/x/.config/Chat-Work"), profile("/opt/chat --store=a")]);
                    EntryLists.read();
                    ProcPaths.paths = {};
                    ProcPaths.starts = {};
                    // Hyprland's screencastv2 as Privacy reads it. A screenshot: one frame, never counts.
                    Privacy.setCasts({ "monitor,eDP-1": true });
                }],
            [500, () => {
                    Privacy.setCasts({});
                }],
            // step-exempt: the capture must NOT count in this time
            [1200, () => {
                    t.check("privacy: a 0.5 s capture (a screenshot) never counts", !Privacy.hyprCast && Privacy.capturedMonitors.length === 0, [Privacy.hyprCast, Privacy.capturedMonitors]);
                    Privacy.setCasts({ "monitor,eDP-1": true });
                }],
            [() => Privacy.hyprCast, () => {
                    t.check("privacy: a capture past 1.5 s counts, its monitor kept repainting", Privacy.hyprCast && Privacy.capturedMonitors.join() === "eDP-1", [Privacy.hyprCast, Privacy.capturedMonitors]);
                    Privacy.setCasts({}); // a still screen: no frame for 500 ms
                }],
            // step-exempt: the capture must not END in this time
            [500, () => {
                    t.check("privacy: a stop event alone does not end it, its monitor still repaints", Privacy.hyprCast && Privacy.capturedMonitors.join() === "eDP-1", [Privacy.hyprCast, Privacy.capturedMonitors]);
                    Privacy.setCasts({ "monitor,eDP-1": true }); // the repaint brought a frame
                }],
            // step-exempt: the capture must not end within the hold
            [1200, () => {
                    t.check("privacy: the capture back within the hold stays counted, no new 1.5 s wait", Privacy.hyprCast, Privacy.hyprCast);
                    Privacy.setCasts({}); // the client went away
                }],
            [() => !Privacy.hyprCast, () => {
                    t.check("privacy: no frame for a second after the stop: it ended", !Privacy.hyprCast && Privacy.capturedMonitors.length === 0, [Privacy.hyprCast, Privacy.capturedMonitors]);
                    // A held pid is read again once a minute, not in a loop from the read's own end.
                    ProcPaths.request(1);
                }],
            [() => ProcPaths.paths["1"] !== undefined, () => {
                    t.procReads = 0;
                }],
            // step-exempt: no second read may come in this second
            [1000, () => {
                    t.check("proc paths: one pid held, at most one read in a second", t.procReads <= 1, t.procReads + " reads");
                    ProcPaths.paths = {};
                    ProcPaths.starts = {};
                }]
        ])
    }
}
