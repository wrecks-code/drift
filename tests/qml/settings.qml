import QtQuick
import Quickshell
import Quickshell.Io
import "settings"
import "settings/settings.js" as DS

// Headless test: DriftSettings.store() sees ~/.config/drift/settings.json change live, writes it
// through set() and reads an empty store when the file goes away. `drift test` runs it with a temp
// HOME that holds .config/drift/settings.json.
ShellRoot {
    Item {
        id: t

        property int pass: 0
        property int fail: 0
        readonly property var defaults: ({ bold: true, count: 8 })
        readonly property var conf: DS.read(DriftSettings.store("driftTest"), defaults)

        function check(name, ok, info) {
            if (ok) {
                pass++;
            } else {
                fail++;
                console.log("DRIFT-TEST FAIL " + name + (info !== undefined ? " (" + info + ")" : ""));
            }
        }

        function done() {
            console.log("DRIFT-TEST RESULT pass=" + pass + " fail=" + fail);
            Qt.exit(fail > 0 ? 1 : 0);
        }

        HyprQuery {
            id: hq
            what: ["cursorpos", "monitors"]
        }

        Component.onCompleted: {
            check("HyprQuery loads from the kit with its socket request", hq.what.length === 2 && !hq.running && HyprIpc.timeoutMs > 0, JSON.stringify(hq.what));
            check("first read has the stored values, typed", conf.bold === false && conf.count === 3, JSON.stringify(conf));
            check("the store, the session and the lock are where drift's paths.py finds them ($XDG_CONFIG_HOME, $XDG_STATE_HOME)",
                  DriftSettings.driftPath === Quickshell.env("XDG_CONFIG_HOME") + "/drift/settings.json" && DriftSession.lockPath === DriftSettings.lockPath
                  && DriftSession.path === (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/drift/session.json", DriftSettings.driftPath + " " + DriftSession.path);
            check("darkening behind panels starts at the default, the switcher's share lighter", DriftSettings.dim === 0.6 && Math.abs(DriftSettings.dimLight - 0.24) < 1e-9, DriftSettings.dim + " " + DriftSettings.dimLight);
            const calm = t.notice();
            const outside = Qt.createComponent("file://" + Quickshell.env("DRIFT_OUTSIDE"), Component.PreferSynchronous);
            const plugin = outside.createObject(t);
            check("a plugin outside the config folder gets the singleton", plugin?.stored?.count === "3", outside.errorString());
            // Replace the file the way an atomic writer does (temp + rename), twice: the watch must survive.
            writer.path = DriftSettings.driftPath;
            writer.setText('{"driftTest":{"bold":"true","count":"12"}}');
            waitFor(() => conf.bold === true && conf.count === 12, () => {
                check("sees a change live", conf.bold === true && conf.count === 12, JSON.stringify(conf));
                writer.setText('{"driftTest":{"count":5}}');
                waitFor(() => conf.count === 5, () => {
                    check("still watching after a second replace", conf.count === 5, JSON.stringify(conf));
                    writer.setText('{"$version":7,"driftTest":{"count":7},"driftOther":{"x":"y"},"driftStyle":{"dim":"30"}}');
                    waitFor(() => conf.count === 7, () => {
                        check("a new drift/settings.json takes over live", conf.count === 7 && conf.bold === true, JSON.stringify(conf));
                        check("every panel reads the one stored darkening", DriftSettings.dim === 0.3 && Math.abs(DriftSettings.dimLight - 0.12) < 1e-9, DriftSettings.dim + " " + DriftSettings.dimLight);
                        check("$version is not a store", DriftSettings.stores["$version"] === undefined);
                        check("set() stores a value", DriftSettings.set("driftTest", "bold", false) && conf.bold === false);
                        const j = JSON.parse(readNow(DriftSettings.driftPath));
                        check("set() writes the whole store, other stores and the file's $version kept", j["$version"] === 7 && j.driftTest.bold === false && j.driftTest.count === 7 && j.driftOther.x === "y", readNow(DriftSettings.driftPath));
                        check("no problem while the file is good", DriftSettings.problem === "", DriftSettings.problem);
                        check("no problem at start: no notice", t.notices.length === 0 && !calm.sent, JSON.stringify(t.notices));
                        brokenFile(() => unreadableFile(() => pythonWrites(() => lockedFile(() => sessionFile(() => oneWrite(() => dragWrites(() => savedBeforeQuit(() => {
                            remove.running = true;
                            waitFor(() => conf.count === 8, () => {
                                check("without drift/settings.json the store is empty, the defaults apply", conf.count === 8 && conf.bold === true && DriftSettings.set("driftTest", "count", 2) && conf.count === 2, JSON.stringify(conf));
                                done();
                            });
                        }))))))));
                    });
                });
            });
        }

        readonly property string path: DriftSettings.driftPath
        readonly property string home: Quickshell.env("HOME")

        // A hand edit with a typo: set() writes nothing, says why, and hands the text to
        // `drift settings keep`, which keeps it beside the versions.
        function brokenFile(next) {
            const good = readNow(path);
            const broken = '{"$version":1,"driftTest":{"count":4,}';
            writer.setText(broken);
            waitFor(() => DriftSettings.problem !== "", () => {
                check("a file that does not parse is named as a problem", DriftSettings.problem !== "", DriftSettings.problem);
                check("set() does not write over a file that does not parse", DriftSettings.set("driftTest", "count", 9) === false);
                const quiet = t.notices.length;
                const n = t.notice();
                check("the broken text is still on disk", readNow(path) === broken, readNow(path));
                check("the values stay the last good ones", conf.count === 7, JSON.stringify(conf));
                waitFor(() => t.notices.length > quiet && readNow(home + "/calls.log").includes("drift settings keep -- " + broken), () => {
                    check("a surface started now sends one notice, with the problem and the way back", t.notices.length === quiet + 1 && t.notices[quiet].includes("drift settings restore") && !!n && n.sent, JSON.stringify(t.notices));
                    check("the broken text is handed to `drift settings keep`", readNow(home + "/calls.log").includes("drift settings keep -- " + broken), readNow(home + "/calls.log"));
                    // The set() before: its keys dated for the sync between machines.
                    check("a write runs `drift settings stamp` after it", readNow(home + "/calls.log").includes("drift settings stamp"), readNow(home + "/calls.log"));
                    writer.setText(good);
                    waitFor(() => DriftSettings.problem === "", () => {
                        check("a good file again clears the problem", DriftSettings.problem === "", DriftSettings.problem);
                        next();
                    });
                });
            });
        }

        // The notice a surface sends at start (kit/qs/StoreNotice): one with a problem, none without.
        property var notices: []
        function notice() {
            const c = Qt.createComponent("settings/StoreNotice.qml", Component.PreferSynchronous);
            const n = c.createObject(t, { delay: 1 });
            if (n)
                n.send = body => t.notices = t.notices.concat([body]);
            return n;
        }

        // session.json holding null, or text that does not parse: the last values stay, `problem` says so.
        function sessionFile(next) {
            const spath = DriftSession.path;
            waitFor(() => DriftSession.ready, () => {
                check("session: a good value is stored", DriftSession.set("driftTestKey", 1) && DriftSession.value("driftTestKey", 0) === 1);
                sessionWriter.path = spath;
                sessionWriter.setText("null");
                waitFor(() => DriftSession.problem !== "", () => {
                    check("session: null keeps the last values and names a problem", DriftSession.problem !== "" && DriftSession.value("driftTestKey", 0) === 1, DriftSession.problem + " " + JSON.stringify(DriftSession.values));
                    sessionWriter.setText('{"driftTestKey": 2');
                    waitFor(() => readNow(spath) === '{"driftTestKey": 2', () => {
                        check("session: text that does not parse keeps them too", DriftSession.problem !== "" && DriftSession.value("driftTestKey", 0) === 1, JSON.stringify(DriftSession.values));
                        check("session: set() writes nothing over it and says why", DriftSession.set("driftTestKey", 3) === false && readNow(spath) === '{"driftTestKey": 2' && DriftSession.problem !== "");
                        sessionWriter.setText('{"driftTestKey": 4}');
                        waitFor(() => DriftSession.value("driftTestKey", 0) === 4, () => {
                            check("session: a good file again is taken, the problem cleared", DriftSession.problem === "" && DriftSession.value("driftTestKey", 0) === 4, DriftSession.problem);
                            // Two writes close together from another process (session.json too):
                            // the session ends on the second, the watcher reads every change afresh.
                            const py = "import sys; sys.path.insert(0, sys.argv[1]); from drift_lib.settings import write_atomic; write_atomic(sys.argv[2], sys.argv[3]); write_atomic(sys.argv[2], sys.argv[4])";
                            Quickshell.execDetached(["python3", "-c", py, Quickshell.shellDir + "/../../bin", spath, '{"driftTestKey": 5}', '{"driftTestKey": 6}']);
                            waitFor(() => DriftSession.value("driftTestKey", 0) === 6, () => {
                                check("session: two writes close together, the second is taken", DriftSession.value("driftTestKey", 0) === 6, JSON.stringify(DriftSession.values));
                                next();
                            });
                        });
                    });
                });
            });
        }

        // A file that is there but cannot be read: never taken for a missing one.
        function unreadableFile(next) {
            const good = readNow(path);
            // Write-only: a read fails, a write would go through.
            Quickshell.execDetached(["chmod", "200", path]);
            waitFor(() => readNow(path) === "", () => {
                if (readNow(path) !== "") {
                    // root reads it anyway: nothing to test.
                    Quickshell.execDetached(["chmod", "644", path]);
                    next();
                    return;
                }
                check("set() does not write a file it cannot read", DriftSettings.set("driftTest", "count", 9) === false);
                check("an unreadable file is named as a problem", DriftSettings.problem !== "", DriftSettings.problem);
                Quickshell.execDetached(["chmod", "644", path]);
                waitFor(() => readNow(path) !== "" && DriftSettings.problem === "", () => {
                    check("the unreadable file is left as it was", readNow(path) === good, readNow(path));
                    check("readable again clears the problem", DriftSettings.problem === "", DriftSettings.problem);
                    next();
                });
            });
        }

        // The Python writer (bin/drift_lib/settings.py write_atomic: temp file + os.replace), twice:
        // the watch survives its rename too (the one write rule).
        function pythonWrites(next) {
            const py = "import sys; sys.path.insert(0, sys.argv[1]); from drift_lib.settings import write_atomic; write_atomic(sys.argv[2], sys.argv[3])";
            const bin = Quickshell.shellDir + "/../../bin";
            const before = readNow(path);
            Quickshell.execDetached(["python3", "-c", py, bin, path, '{"$version":1,"driftTest":{"count":21},"driftOther":{"x":"y"}}']);
            waitFor(() => conf.count === 21, () => {
                check("sees a Python write live", conf.count === 21, JSON.stringify(conf));
                Quickshell.execDetached(["python3", "-c", py, bin, path, before]);
                waitFor(() => conf.count === 7, () => {
                    check("still watching after a second Python write", conf.count === 7, JSON.stringify(conf));
                    next();
                });
            });
        }

        // While a Python writer holds ~/.config/drift/.lock (its pid in it), set() shows the value
        // at once and writes it once the lock is free; a lock whose process is gone does not count.
        function lockedFile(next) {
            lockWriter.setText("1\n");
            check("set() while the lock is held shows the value at once", DriftSettings.set("driftTest", "count", 11) && conf.count === 11, JSON.stringify(conf));
            DriftSettings.set("driftTest", "bold", false);
            after(500, () => {
                check("nothing is written while the lock is held", storedNow().driftTest?.count === 7, readNow(path));
                lockWriter.setText("");
                waitFor(() => storedNow().driftTest?.count === 11, () => {
                    const j = storedNow();
                    check("once the lock is free both values are written", j.driftTest?.count === 11 && j.driftTest?.bold === false && j.driftOther?.x === "y", readNow(path));
                    lockWriter.setText("999999999\n");
                    check("a lock left by a process that is gone does not hold set() back", DriftSettings.set("driftTest", "count", 7) && storedNow().driftTest?.count === 7, readNow(path));
                    lockWriter.setText("");
                    next();
                });
            });
        }

        // Several keys in one write; a page's reset: the settingsapp suite.
        function oneWrite(next) {
            const w = DriftSettings.writes;
            check("setMany() writes several keys at once", DriftSettings.setMany([["driftTest", "count", 31], ["driftTest", "bold", false], ["driftOther", "x", "z"]]) && DriftSettings.writes === w + 1, DriftSettings.writes - w);
            const j = storedNow();
            check("setMany(): every value is in the file", j.driftTest?.count === 31 && j.driftTest?.bold === false && j.driftOther?.x === "z", readNow(path));
            next();
        }

        // A slider drag: every step shows at once, the file is written a few times, the
        // version kept is the state before the drag.
        function dragWrites(next) {
            const before = readNow(path);
            const w = DriftSettings.writes;
            t.keeps = readNow(home + "/calls.log").split("drift settings keep").length - 1;
            DriftSettings.keptAt = 0;
            DriftSettings.beginEditing();
            let step = 0;
            const tm = Qt.createQmlObject("import QtQuick; Timer { interval: 16; repeat: true; running: true }", t);
            tm.triggered.connect(() => {
                DriftSettings.set("driftTest", "count", 100 + step);
                if (step === 0)
                    check("a drag step shows at once", conf.count === 100, conf.count);
                if (++step < 60)
                    return;
                tm.stop();
                tm.destroy();
                DriftSettings.endEditing();
                const n = DriftSettings.writes - w;
                check("a one-second drag writes the file a handful of times, not once per step", n >= 2 && n <= 15, n);
                check("the drag's last value is in the file", storedNow().driftTest?.count === 159, readNow(path));
                waitFor(() => readNow(home + "/calls.log").includes("drift settings keep -- " + before), () => {
                    const log = readNow(home + "/calls.log");
                    check("the version kept is the state before the drag", log.includes("drift settings keep -- " + before) && log.split("drift settings keep").length - 1 === t.keeps + 1, log.slice(-400));
                    next();
                });
            });
        }
        property int keeps: 0

        // A value set while a Python writer holds the lock is in the file once the app has quit
        // (whenSaved).
        function savedBeforeQuit(next) {
            lockWriter.setText("1\n");
            DriftSettings.set("driftTest", "count", 41);
            let saved = null;
            DriftSettings.whenSaved(lost => saved = lost);
            after(300, () => {
                check("whenSaved() waits while the lock is held", saved === null && storedNow().driftTest?.count !== 41, readNow(path));
                lockWriter.setText("");
                waitFor(() => saved !== null, () => {
                    check("whenSaved() answers once the value is in the file, nothing lost", saved === false && storedNow().driftTest?.count === 41, saved + " " + readNow(path));
                    next();
                });
            });
        }

        // settings.json as it is now, parsed ({} when it does not parse).
        function storedNow() {
            try {
                return JSON.parse(readNow(path)) ?? {};
            } catch (e) {
                return {};
            }
        }

        function after(ms, fn) {
            const tm = Qt.createQmlObject("import QtQuick; Timer { running: true }", t);
            tm.interval = ms;
            tm.triggered.connect(() => {
                tm.destroy();
                fn();
            });
        }

        // The file as it is now: a new blocking FileView (reload() of an old one reads asynchronously).
        function readNow(path) {
            const v = Qt.createQmlObject('import Quickshell.Io; FileView { blockLoading: true; printErrors: false }', t);
            v.path = path;
            const s = v.text();
            v.destroy();
            return s;
        }

        // Runs fn once cond holds (checked every 100 ms), or after 20 s so the check after it fails.
        // A fixed wait flakes when another drift test loads the machine; a pass returns at once.
        function waitFor(cond, fn) {
            const tm = Qt.createQmlObject("import QtQuick; Timer { interval: 100; repeat: true; running: true }", t);
            let left = 200;
            tm.triggered.connect(() => {
                let ok = false;
                try {
                    ok = cond();
                } catch (e) {}
                if (ok || --left <= 0) {
                    tm.stop();
                    tm.destroy();
                    fn();
                }
            });
        }

        Process {
            id: remove
            command: ["rm", DriftSettings.driftPath]
        }

        FileView {
            id: lockWriter
            path: Quickshell.env("HOME") + "/.config/drift/.lock"
            blockWrites: true
            printErrors: false
        }

        FileView {
            id: sessionWriter
            atomicWrites: true
            blockWrites: true
            printErrors: false
        }

        FileView {
            id: writer
            atomicWrites: true
            blockWrites: true
            printErrors: false
        }
    }
}
