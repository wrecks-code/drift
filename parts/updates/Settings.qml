import QtQuick
import Quickshell
import Quickshell.Io
import "../../kit"
import "../../kit/qs"
import "updates.js" as U
import "defaults.js" as D
import "../../kit/bar/dates.js" as Dates
import "../../kit/bar/clock.js" as Clock

// Drift itself: the version running, what an update brings, the programs it needs and the last
// health check. Everything goes through `drift`: `update --check --json` (local on open, with a
// fetch on "Check now"), `update --json`, `deps --json`, `deps --install`, `doctor --json`.
// The update and the install run as transient units (drift-update, drift-deps-install) that
// write their output to ~/.local/state/drift/updates/, so closing the window doesn't stop them;
// the page follows the file. Nothing runs while the page is closed.
// System updates: what drift-sysupdates counted (packages, Flatpak, firmware, a pending restart), from
// ~/.local/state/drift/updates/system.json; "Check now" runs it, "Install updates" runs
// `drift-sysupdates --upgrade` in the default terminal (the distribution's update, where the user sees it).
// Earlier settings: the versions of settings.json `drift settings restore --json` lists, each
// with Restore (`drift settings restore <n>`, which keeps the file it replaces as a version first).
DriftPage {
    id: page
    store: "driftUpdates"
    defaults: D.defaults
    readonly property DriftApply applier: DriftApply { page: page }

    readonly property string drift: Paths.tool("drift")
    readonly property string stateDir: Paths.state
    readonly property string updateLog: stateDir + "/updates/update.log"
    readonly property string installLog: stateDir + "/updates/deps-install.log"
    readonly property string sysupdates: Paths.tool("drift-sysupdates")
    readonly property var sysState: U.parse(sysView.text)

    property var info: null
    property var depsInfo: null
    property string installError: ""
    // The last doctor's verdict (drift doctor keeps it; "Run check" writes it too).
    readonly property var doctorResult: U.parse(doctorView.text)
    property bool updateUnitActive: false
    property real now: Date.now() / 1000

    readonly property var steps: U.progress(logView.text)
    readonly property bool updating: updater.running || (updateUnitActive && U.unfinished(steps))
    readonly property bool canUpdate: !!info && !info.refused && (info.behind > 0 || info.resume) && !updating && !checker.running
    readonly property var missing: (depsInfo?.deps ?? []).filter(d => !d.installed && d.neededHere !== false)
    // Only a part that is off here (or a setting of it) needs them: not installed until it is on.
    readonly property var notNeeded: (depsInfo?.deps ?? []).filter(d => !d.installed && d.neededHere === false && !d.optional)
    // Optional programs (deps.json `optional`): never installed by Drift, named with what they add.
    readonly property var optionalMissing: (depsInfo?.deps ?? []).filter(d => !d.installed && d.optional)
    readonly property int neededCount: (depsInfo?.deps ?? []).filter(d => d.neededHere !== false).length

    // The kept versions of settings.json, newest first ({ n, when, good, groups, changed }).
    property var versions: []
    function restoreVersion(n) {
        versionsQuery.change([drift, "settings", "restore", String(n)]);
    }
    // "Before a change to Bar, Time": the groups the write after this version changed, by name.
    function changedText(v) {
        const names = v.changed.map(id => Parts.list.find(p => p.store === id)?.name ?? id);
        if (!v.good)
            return "Does not parse";
        return names.length ? "Before a change to " + names.join(", ") : v.groups + (v.groups === 1 ? " settings group" : " settings groups");
    }

    function check(fetch) {
        if (!checker.running)
            checker.refresh([drift, "update", "--check", "--json"].concat(fetch ? [] : ["--no-fetch"]));
    }
    // A transient user unit that outlives the window, its output in `log`; `--wait` ends with it.
    function unit(name, log, argv) {
        return ["systemd-run", "--user", "--wait", "--collect", "--quiet", "--unit=" + name, "-p", "StandardOutput=truncate:" + log, "-p", "StandardError=inherit", "--"].concat(argv);
    }
    function startUpdate() {
        if (!canUpdate)
            return;
        prepare.command = ["mkdir", "-p", stateDir + "/updates"];
        prepare.then = () => {
            updater.command = unit("drift-update", updateLog, [drift].concat(U.updateArgs(info)));
            updater.running = true;
        };
        prepare.running = true;
    }
    function installMissing() {
        if (installer.running || !depsInfo?.command)
            return;
        installError = "";
        prepare.command = ["mkdir", "-p", stateDir + "/updates"];
        prepare.then = () => {
            installer.command = unit("drift-deps-install", installLog, [drift, "deps", "--install"]);
            installer.running = true;
        };
        prepare.running = true;
    }

    Component.onCompleted: check(false)

    readonly property DriftHelper versionsQuery: DriftHelper {
        command: [page.drift, "settings", "restore", "--json"]
        quiet: true
        onAnswered: data => page.versions = data
    }
    readonly property Process prepare: Process {
        property var then: null
        onExited: then?.()
    }
    readonly property DriftHelper checker: DriftHelper {
        // A refused update ends with 1 and still prints its JSON: the page shows its `refused`.
        answersOnFailure: true
        runAtStart: false
        onAnswered: data => {
            page.info = data;
            page.now = Date.now() / 1000;
        }
    }
    // What this machine runs: `drift version --json`, for the About card and its Copy.
    readonly property DriftHelper aboutQuery: DriftHelper {
        command: [page.drift, "version", "--json"]
        quiet: true
    }
    readonly property Process copier: Process {}
    property bool copied: false
    function copyAbout() {
        copier.command = ["wl-copy", "--", U.aboutText(aboutQuery.data)];
        copier.running = true;
        copied = true;
    }
    readonly property Process updater: Process {
        onExited: {
            logView.reload();
            page.check(false);
            page.depsQuery.refresh();
        }
    }
    // `is-active` exits 3 for a unit that does not run: its word is the answer either way.
    readonly property DriftHelper unitQuery: DriftHelper {
        command: ["sh", "-c", "systemctl --user is-active drift-update || true"]
        json: false
        quiet: true
        onAnswered: text => page.updateUnitActive = text.trim() === "active"
    }
    readonly property DriftHelper depsQuery: DriftHelper {
        command: [page.drift, "deps", "--json"]
        quiet: true
        onAnswered: data => page.depsInfo = data
    }
    readonly property Process installer: Process {
        onExited: code => {
            installView.reload();
            page.installError = code === 0 ? "" : installView.text().trim().split("\n").slice(-3).join(" | ") || "The install did not finish";
            page.depsQuery.refresh();
        }
    }
    readonly property Process doctor: Process {
        command: [page.drift, "doctor", "--json"]
        onExited: {
            page.doctorView.reload();
            page.now = Date.now() / 1000;
        }
    }

    // A doctor problem's fix, then the check again.
    readonly property Process fixer: Process {
        onExited: page.doctor.running = true
    }
    function runFix(fix) {
        // The update shows what it runs as root and has its own log.
        if (U.fixText(fix) === "drift update" && canUpdate) {
            startUpdate();
            return;
        }
        fixer.command = U.fixArgv(fix, page.drift);
        fixer.running = true;
    }

    readonly property LiveFile logView: LiveFile {
        path: page.updateLog
    }
    readonly property FileView installView: FileView {
        path: page.installLog
        blockLoading: true
        printErrors: false
    }
    // The last doctor's verdict, whoever ran it last: this page, an update or a terminal.
    readonly property LiveFile doctorView: LiveFile {
        path: page.stateDir + "/doctor.json"
    }
    // drift-sysupdates's last count (the timer's or "Check now"'s).
    readonly property LiveFile sysView: LiveFile {
        path: page.stateDir + "/updates/system.json"
    }
    // Through its unit, so closing the window does not stop it; the program itself where the unit
    // is not installed yet.
    readonly property Process sysChecker: Process {
        command: ["sh", "-c", "systemctl --user start drift-sysupdates.service || exec \"$0\"", page.sysupdates]
        onExited: {
            page.sysView.reload();
            page.now = Date.now() / 1000;
        }
    }
    // Settings shared between machines: the bar's sync leaves its last result here; no
    // file yet: not set up (a set-up repo syncs at once).
    readonly property LiveFile syncView: LiveFile {
        path: page.stateDir + "/sync/status.json"
    }
    readonly property var syncState: {
        const s = U.parse(syncView.text);
        return s ? Object.assign({ setUp: true }, s) : null;
    }
    readonly property Process syncer: Process {
        command: [page.drift, "settings", "sync", "-q"]
        onExited: page.syncView.reload()
    }
    // A key changed on both machines: the other value here, or off the list.
    readonly property Process syncFix: Process {
        onExited: page.syncView.reload()
    }
    function syncConflict(how, key) {
        syncFix.command = [page.drift, "settings", "sync", how, key];
        syncFix.running = true;
    }
    readonly property Timer clock: Timer {
        running: true
        repeat: true
        interval: 30000
        onTriggered: page.now = Date.now() / 1000
    }

    // What this page is opened for: is there an update, and get it.
    property bool allNew: false
    property bool allSteps: false
    // The steps a waiting update will run, or those of the last one (a failed one's are on top).
    readonly property var stepRows: updating || U.failed(steps) ? [] : U.rows(steps, info, false)
    readonly property var news: updating ? [] : info?.entries ?? []
    readonly property bool showsUpdate: updating || info?.behind > 0 || !!info?.resume

    DriftCard {
        title: "Drift"

        DriftRow {
            objectName: "driftStatus"
            iconName: U.statusIcon(page.info, page.updating, page.steps)
            text: U.headline(page.info, page.updating, page.steps)
            description: U.statusLine(page.info, page.updating, page.now)

            PillButton {
                visible: page.showsUpdate && !rootCommands.visible
                anchors.verticalCenter: parent.verticalCenter
                text: U.action(page.info, page.updating, page.steps)
                on: true
                enabled: page.canUpdate
                onClicked: page.startUpdate()
            }
            PillButton {
                visible: !page.showsUpdate
                anchors.verticalCenter: parent.verticalCenter
                text: page.checker.running ? "Checking…" : "Check now"
                enabled: !page.checker.running
                onClicked: page.check(true)
            }
        }
        // What the update runs as root, and the button beside it: the click is the yes.
        DriftRow {
            id: rootCommands
            objectName: "rootCommands"
            visible: page.canUpdate && (page.info.root ?? []).length > 0
            iconName: "admin_panel_settings"
            text: "This update runs as root"
            description: (page.info?.root ?? []).join("\n")

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: U.action(page.info, page.updating, page.steps)
                on: true
                onClicked: page.startUpdate()
            }
        }
        DriftNote {
            visible: !!page.info?.refused
            iconName: "block"
            text: "Can't update: " + (page.info?.refused ?? "")
        }
        DriftNote {
            readonly property var untested: U.untestedNote(page.info)
            visible: !!untested && !page.updating
            iconName: untested?.icon ?? "science"
            text: untested?.text ?? ""
        }
        // The steps while they run, and a failed update's until the next one.
        Repeater {
            model: page.updating || U.failed(page.steps) ? page.steps : []

            delegate: DriftRow {
                required property var modelData
                iconName: U.stateIcons[modelData.state] ?? "radio_button_unchecked"
                text: modelData.title
                description: U.subtitle(modelData)
            }
        }
        Repeater {
            model: page.updating ? [] : page.info?.manual ?? []

            delegate: DriftNote {
                required property var modelData
                iconName: "back_hand"
                text: "By hand after the update: " + modelData
            }
        }
        Repeater {
            model: page.allNew ? page.news : page.news.slice(0, U.NEWS)

            delegate: DriftNote {
                required property var modelData
                iconName: "add"
                text: modelData
            }
        }
        DriftRow {
            objectName: "moreNews"
            visible: page.news.length > U.NEWS
            iconName: page.allNew ? "expand_less" : "expand_more"
            iconColor: Ui.surfaceVariantText
            text: page.allNew ? "Show less" : "Show " + (page.news.length - U.NEWS) + " more"
            clickable: true
            onClicked: page.allNew = !page.allNew
        }
        DriftNote {
            visible: page.info?.behind > 0 && page.info.entries.length === 0 && !page.updating
            text: "Changes: " + (page.info?.commits ?? []).map(c => c.subject).join("; ")
        }
    }

    DriftCard {
        title: "System updates"
        description: "Packages, Flatpak apps and firmware, counted every 4 hours"

        DriftRow {
            iconName: !page.sysState?.checked ? "help" : page.sysState.total ? "system_update" : "check_circle"
            text: page.sysChecker.running ? "Checking…" : U.sysHeadline(page.sysState)
            description: U.sysChecked(page.sysState, page.now)

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: page.sysChecker.running ? "Checking…" : "Check now"
                enabled: !page.sysChecker.running
                onClicked: page.sysChecker.running = true
            }
        }
        DriftNote {
            visible: !!U.sysRestart(page.sysState)
            iconName: "restart_alt"
            text: U.sysRestart(page.sysState) ?? ""
        }
        // Only what has something waiting, or could not be counted.
        Repeater {
            model: U.sysRows(page.sysState, page.now).filter(r => r.failed || r.waiting)

            delegate: DriftRow {
                required property var modelData
                iconName: modelData.icon
                text: modelData.title
                description: modelData.text
            }
        }
        DriftAction {
            visible: (page.sysState?.total ?? 0) > 0 && !!page.sysState?.command
            iconName: "terminal"
            text: "Install updates"
            description: "In a terminal, where you see what happens"
            command: ["xdg-terminal-exec", page.sysupdates, "--upgrade"]
        }
    }

    // One line each while all is well; what needs the user shows under its line.
    DriftCard {
        title: "Health"

        DriftRow {
            iconName: page.missing.length ? "error" : "check_circle"
            text: "Programs Drift needs"
            description: !page.depsInfo ? "Looking…" : page.missing.length ? page.missing.length + " of " + page.neededCount + " missing" : "All " + page.neededCount + " installed"

            PillButton {
                visible: page.missing.length > 0 && !!page.depsInfo?.command
                anchors.verticalCenter: parent.verticalCenter
                text: page.installer.running ? "Installing…" : "Install missing"
                on: true
                enabled: !page.installer.running && !page.updating
                onClicked: page.installMissing()
            }
        }
        DriftNote {
            visible: page.installError !== ""
            kind: "error"
            text: page.installError
        }
        Repeater {
            model: U.sortDeps(page.missing)

            delegate: DriftNote {
                required property var modelData
                kind: "error"
                text: "Missing: " + modelData.id + ", " + modelData.what + ". Without it: " + modelData.without
            }
        }
        DriftNote {
            visible: page.missing.length > 0 && (page.depsInfo?.recipes ?? []).length > 0
            iconName: "build"
            text: "No package, by hand:\n" + (page.depsInfo?.recipes ?? []).join("\n")
        }

        DriftRow {
            iconName: !page.doctorResult ? "help" : page.doctorResult.fails ? "error" : page.doctorResult.warns ? "warning" : "check_circle"
            text: "Health check"
            description: page.doctor.running ? "Checking…" : [U.health(page.doctorResult), page.doctorResult ? "checked " + U.ago(page.doctorResult.time, page.now) : ""].filter(s => s !== "").join("  ·  ")

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: page.doctor.running ? "Checking…" : "Run check"
                enabled: !page.doctor.running && !page.updating
                onClicked: page.doctor.running = true
            }
        }
        Repeater {
            model: page.doctor.running ? [] : page.doctorResult?.problems ?? []

            // Its own fix: a step that needs root asks through the password dialog.
            delegate: DriftRow {
                id: problem
                required property var modelData
                iconName: modelData.level === "FAIL" ? "error" : "warning"
                text: (modelData.level === "FAIL" ? "Fail: " : "Warning: ") + modelData.text
                description: modelData.fix ? "Fix runs: " + U.fixText(modelData.fix) : ""

                PillButton {
                    visible: !!problem.modelData.fix
                    anchors.verticalCenter: parent.verticalCenter
                    text: page.fixer.running ? "Fixing…" : "Fix"
                    enabled: !page.fixer.running && !page.updating && !page.doctor.running
                    onClicked: page.runFix(problem.modelData.fix)
                }
            }
        }

        DriftRow {
            iconName: !page.syncState ? "sync_disabled" : page.syncState.problem ? "sync_problem" : "sync"
            text: "Settings sync"
            description: page.syncer.running ? "Syncing…" : [U.syncHeadline(page.syncState), U.syncLine(page.syncState, page.now)].filter(s => s !== "").join("  ·  ")

            PillButton {
                visible: !!page.syncState
                anchors.verticalCenter: parent.verticalCenter
                text: page.syncer.running ? "Syncing…" : "Sync now"
                enabled: !page.syncer.running
                onClicked: page.syncer.running = true
            }
        }
        Repeater {
            model: U.syncConflicts(page.syncState)

            delegate: DriftRow {
                required property var modelData
                iconName: "call_split"
                text: modelData.title
                description: modelData.text

                PillButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Use the other"
                    enabled: !page.syncFix.running
                    onClicked: page.syncConflict("--use-other", modelData.key)
                }
                PillButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Keep"
                    enabled: !page.syncFix.running
                    onClicked: page.syncConflict("--dismiss", modelData.key)
                }
            }
        }

        DriftToggle {
            page: page
            key: "crashReport"
            text: "Keep the last crash report"
            description: "In a file, so a coding agent can read it later"
        }
    }

    DriftCard {
        objectName: "about"
        title: "About"

        Repeater {
            model: U.aboutRows(page.aboutQuery.data)

            DriftRow {
                required property var modelData
                text: modelData.label

                DriftLabel {
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.value
                    font.pixelSize: Ui.textS
                    color: Ui.surfaceVariantText
                }
            }
        }
        DriftRow {
            visible: !!page.aboutQuery.data
            text: page.copied ? "Copied" : "Copy as text"
            description: "To paste into a bug report"

            PillButton {
                anchors.verticalCenter: parent.verticalCenter
                text: "Copy"
                iconName: "content_copy"
                onClicked: page.copyAbout()
            }
        }
    }

    DriftCard {
        title: "Advanced"
        collapsible: true
        expanded: false
        description: "Earlier settings, the update's steps and optional programs"

        DriftRow {
            objectName: "updateSteps"
            visible: !!page.info
            text: page.info?.behind > 0 ? "What the update will do" : "The last update"
            description: [U.following(page.info), U.since(page.info)].filter(s => s !== "").join("  ·  ")
            clickable: page.stepRows.length > 0
            onClicked: page.allSteps = !page.allSteps

            DriftIcon {
                visible: page.stepRows.length > 0
                anchors.verticalCenter: parent.verticalCenter
                name: page.allSteps ? "expand_less" : "expand_more"
                size: Ui.iconL
                color: Ui.surfaceVariantText
            }
        }
        Repeater {
            model: page.allSteps ? page.stepRows : []

            delegate: DriftRow {
                required property var modelData
                iconName: U.stateIcons[modelData.state] ?? "radio_button_unchecked"
                text: modelData.title
                description: U.subtitle(modelData)
            }
        }
        DriftNote {
            visible: page.optionalMissing.length + page.notNeeded.length > 0
            text: [page.optionalMissing.length ? "Optional programs, not installed: " + page.optionalMissing.map(d => d.id + " (" + d.what + ")").join(", ") : "", page.notNeeded.length ? "Not needed while their part is off: " + page.notNeeded.map(d => d.id).join(", ") : ""].filter(s => s !== "").join("\n")
        }
        DriftEmpty {
            visible: page.versions.length === 0
            text: "No earlier settings kept yet"
        }
        Repeater {
            model: page.versions

            delegate: DriftRow {
                required property var modelData
                iconName: modelData.good ? "history" : "error"
                text: "Settings of " + Dates.text(new Date(modelData.when * 1000), "numericYear", Ui.barLook) + "  " + Clock.time(new Date(modelData.when * 1000), Ui.barLook)
                description: page.changedText(modelData)

                PillButton {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Restore"
                    enabled: modelData.good && !page.versionsQuery.changing
                    onClicked: page.restoreVersion(modelData.n)
                }
            }
        }
    }

    DriftCard {
        title: "Related"
        DriftLink { to: "driftUpdateNews" }
    }
}
