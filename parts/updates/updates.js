.pragma library
.import "../../kit/bar/duration.js" as Dur

// What Settings → Updates shows from `drift update --check --json`, the update's step log (one
// JSON event a line) and `drift doctor`'s kept verdict. Pure functions (tests/unit/updates.test.mjs).

// JSON text -> value, null when it is none (a missing file).
function parse(text) {
    try {
        return JSON.parse(text);
    } catch (e) {
        return null;
    }
}

// "just now", "5 min ago", "3 h ago", "2 days ago"; "never" for 0. Seconds since the epoch.
function ago(then, now) {
    return then ? Dur.ago((now - then) * 1000) : "never";
}

// What the checkout follows: "Pinned to v0.4.0", "Branch main, following the releases on
// origin/main" or, before the first release or with --main, "Branch main, following origin/main".
function following(info) {
    if (!info)
        return "";
    if (info.pinned)
        return "Pinned to " + info.pinned;
    if (info.branch)
        return "Branch " + info.branch + (info.upstream ? (info.releases ? ", following the releases on " : ", following ") + info.upstream : "") + (info.noRelease ? ", no release yet" : "");
    return "";
}

// How many changes the list shows: one per merged pull request or fast-lane commit, else the raw commits.
function changes(info) {
    if (!info)
        return 0;
    return info.entries && info.entries.length > 0 ? info.entries.length : info.behind || 0;
}

// The page's one status: its line, its icon and what is under it.
function headline(info, updating, steps) {
    if (updating)
        return testing(steps || []) ? "Testing the new version…" : "Updating…";
    if (!info)
        return "Looking…";
    if (info.resume)
        return "The last update stopped before it finished";
    return info.behind > 0 ? "Update available" : "Up to date";
}

function statusIcon(info, updating, steps) {
    if (updating)
        return stateIcons.running;
    if (!info)
        return "help";
    return info.resume || failed(steps || []) ? "error" : info.behind > 0 ? "new_releases" : "check_circle";
}

// "Drift 2026.12.14  ·  checked 5 min ago", "Drift 2026.12.14 to 2026.12.15  ·  2 changes".
function statusLine(info, updating, now) {
    if (!info)
        return "";
    const n = changes(info);
    const version = "Drift " + info.version;
    if (info.resume && !updating)
        return version + "  ·  Finish runs the steps that are left";
    if (n)
        return version + " to " + info.targetVersion + "  ·  " + plural(n, "change");
    return updating ? version : version + "  ·  checked " + ago(info.checked || 0, now);
}

// How many changes the list shows before "Show more".
var NEWS = 6;

// Under Advanced: the changes this checkout has after its release tag,
// and those on the branch not released yet. Never in the bar: the version there is the tag alone.
function since(info) {
    if (!info)
        return "";
    const out = [];
    if (info.since > 0)
        out.push("+" + info.since + (info.since === 1 ? " change" : " changes") + " after " + info.version);
    if (info.unreleased > 0)
        out.push(info.unreleased + " not released yet");
    return out.join(", ");
}

// The step log -> one row per step, in the order they started: { step, title, state, text }.
// A line that is no JSON (a crash's traceback) is kept as the text of a failed "update" row.
function progress(logText) {
    const rows = [];
    const byStep = {};
    const stray = [];
    String(logText || "").split("\n").forEach(line => {
        if (!line.trim())
            return;
        let e;
        try {
            e = JSON.parse(line);
        } catch (err) {
            stray.push(line.trim());
            return;
        }
        if (!e || !e.step)
            return;
        if (!byStep[e.step]) {
            byStep[e.step] = { step: e.step, title: e.title || e.step, state: e.state, text: e.text || "" };
            rows.push(byStep[e.step]);
        } else {
            byStep[e.step].state = e.state;
            // A result's text, or else the reason it started with.
            if (e.text || e.state !== "running")
                byStep[e.step].text = e.text || "";
        }
    });
    if (stray.length > 0 && !rows.some(r => r.state === "failed"))
        rows.push({ step: "update", title: "drift update", state: "failed", text: stray.slice(-3).join(" | ") });
    return rows;
}

// A step still marked running (the update runs, or was stopped mid-way).
function unfinished(rows) {
    return rows.some(r => r.state === "running");
}

// The step that failed, or null.
function failed(rows) {
    return rows.find(r => r.state === "failed") || null;
}

// Readable without colour: the word goes first in the row's subtitle.
var stateWords = { running: "Running", ok: "Done", skipped: "Nothing to do", pending: "Left for later", failed: "Failed", planned: "Will run" };
var stateIcons = { running: "progress_activity", ok: "check_circle", skipped: "remove", pending: "schedule", failed: "error", planned: "radio_button_unchecked" };

function subtitle(row) {
    const word = stateWords[row.state] || row.state;
    return row.text ? word + "  ·  " + row.text : word;
}

// Planned steps of a check as rows. The programs step names the packages it will install and the
// ones left to build by hand.
function planned(info) {
    return (info && info.steps || []).map(s => ({
        step: s.id, title: s.title, state: "planned",
        text: [s.why === "always" ? "" : "because of " + s.why,
               s.packages && s.packages.length ? "installs " + s.packages.join(", ") : "",
               s.byHand && s.byHand.length ? "by hand: " + s.byHand.join(", ") : "",
               s.pins && s.pins.length ? "new recipe pins: " + s.pins.join(", ") : "",
               s.id === "deps" && s.packages && !s.packages.length && !(s.byHand && s.byHand.length) ? "nothing to install" : ""].filter(t => t !== "").join("  ·  ")
    }));
}

// The rows of the steps list: while an update runs, its log; before one, the steps it would run.
// A failed update keeps its log, the reason in its failed row, until the next update.
function rows(steps, info, updating) {
    if (steps.length > 0 && (updating || !(info?.behind > 0) || failed(steps)))
        return steps;
    return planned(info);
}

// The full test runs (`drift update --test`, its "test" step).
function testing(steps) {
    return steps.some(r => r.step === "test" && r.state === "running");
}

// The update's command: new code the full test has not passed here is tested first.
// It may run the root commands the page showed, and stops at any other.
function updateArgs(info) {
    return ["update", "--json"].concat(info?.untested ? ["--test"] : [], (info?.root ?? []).map(c => "--allow=" + c));
}

// The update button's word.
function action(info, updating, steps) {
    if (updating)
        return testing(steps) ? "Testing…" : "Updating…";
    if (info?.resume)
        return "Finish";
    return info?.untested ? "Test and update" : "Update";
}

// Why new code needs the full test first, as a state: null when it passed here.
function untestedNote(info) {
    if (!info?.untested || !(info.behind > 0))
        return null;
    const failed = info.testFailed ?? [];
    return failed.length ? { icon: "error", text: "Tests failed: " + failed.join(", ") } : { icon: "science", text: "Not tested on this machine" };
}

// Dependencies: missing ones first, then by id.
function sortDeps(list) {
    return (list || []).slice().sort((a, b) => (a.installed - b.installed) || String(a.id).localeCompare(String(b.id)));
}

// The health headline from doctor's verdict ({time, fails, warns, problems}).
function health(result) {
    if (!result)
        return "Not checked yet";
    if (!result.fails && !result.warns)
        return "Healthy";
    const parts = [];
    if (result.fails)
        parts.push(result.fails + (result.fails === 1 ? " failure" : " failures"));
    if (result.warns)
        parts.push(result.warns + (result.warns === 1 ? " warning" : " warnings"));
    return parts.join(", ");
}

// System updates: what drift-sysupdates counted (~/.local/state/drift/updates/system.json).
var sysSources = [
    { key: "packages", name: "Packages", icon: "package_2" },
    { key: "flatpak", name: "Flatpak apps", icon: "apps" },
    { key: "firmware", name: "Firmware", icon: "memory" }
];

function plural(n, one) {
    return n + " " + one + (n === 1 ? "" : "s");
}

// The headline: "75 updates", "Up to date", "Not counted yet".
function sysHeadline(state) {
    if (!state || !state.checked)
        return "Not counted yet";
    const n = state.total || 0;
    return n ? plural(n, "update") + " waiting" : "Up to date";
}

// The line under it: when it last counted, and since when the counts are old after a failed check
// (no network): "checked 5 min ago", "checked just now  ·  last worked 2 h ago".
function sysChecked(state, now) {
    if (!state || !state.checked)
        return "";
    const line = "checked " + ago(state.checked, now);
    return state.ok && state.ok < state.checked ? line + "  ·  last worked " + ago(state.ok, now) : !state.ok ? line + "  ·  never worked" : line;
}

// Settings sync between machines: `drift settings sync --status --json`'s state (or the
// status file as is, with setUp from the page). The headline, the line under it, and a row per key
// changed on both machines since a sync, with the value kept and the other one.
function syncHeadline(state) {
    if (!state || !state.setUp)
        return "Not set up";
    if (state.problem)
        return "Last sync failed";
    return state.at ? "Shared with your other machines" : "Not synced yet";
}

function syncLine(state, now) {
    if (!state || !state.setUp)
        return "drift settings sync --setup in a terminal shares them between machines";
    const parts = [];
    if (state.at)
        parts.push("synced " + ago(state.at, now));
    if (state.problem)
        parts.push(state.problem);
    return parts.join("  ·  ");
}

function syncValue(v) {
    return v === null || v === undefined ? "the default" : typeof v === "string" ? "\u201c" + v + "\u201d" : JSON.stringify(v);
}

function syncConflicts(state) {
    return ((state && state.conflicts) || []).map(c => {
        const kept = c.kept === "mine" ? c.mine : c.theirs, other = c.kept === "mine" ? c.theirs : c.mine;
        return {
            key: c.key,
            title: c.key,
            text: "Changed on both machines: kept " + syncValue(kept) + ", the other was " + syncValue(other) + (c.kept === "mine" ? " (from " + (c.from || "the other machine") + ")" : "")
        };
    });
}

// The Flatpak updates as the row names them: the apps by name, then the runtimes as a count,
// "MarkText, Frog and 1 runtime". A state from before keeps refs in `names`: an app's ref shows the
// last part of its id, a runtime's is counted.
function flatpakText(v) {
    const apps = [];
    let runtimes = v.runtimes || 0;
    (v.names || []).forEach(n => {
        if (n.indexOf("/") < 0)
            apps.push(n);
        else if (n.indexOf("app/") === 0)
            apps.push(n.split("/")[1].split(".").pop());
        else
            runtimes++;
    });
    const list = apps.slice(0, 6).join(", ") + (apps.length > 6 ? " …" : "");
    const rest = runtimes ? plural(runtimes, "runtime") : "";
    return list && rest ? list + " and " + rest : list || rest;
}

// One row a source that is there: { key, title, icon, failed, text }. A source whose program is
// missing has no row.
function sysRows(state, now) {
    const out = [];
    sysSources.forEach(s => {
        const v = state ? state[s.key] : null;
        if (!v)
            return;
        const title = s.name + (v.tool ? " (" + v.tool + ")" : "");
        const count = v.count === undefined ? "" : v.count ? plural(v.count, "update") : "Up to date";
        const parts = [];
        if (v.error)
            parts.push("Failed: " + v.error);
        if (count && (!v.error || v.ok))
            parts.push(v.error ? count + " as of " + ago(v.ok, now) : count);
        if (!v.error && v.asOf)
            parts.push("lists from " + ago(v.asOf, now));
        if (!v.error && s.key === "flatpak" && flatpakText(v))
            parts.push(flatpakText(v));
        else if (!v.error && s.key !== "flatpak" && v.names && v.names.length)
            parts.push(v.names.slice(0, 6).join(", ") + (v.names.length > 6 ? " …" : ""));
        out.push({ key: s.key, title: title, icon: v.error ? "error" : v.count ? s.icon : "check_circle", failed: !!v.error, waiting: v.count > 0, text: parts.join("  ·  ") });
    });
    return out;
}

// The restart note: null when none is pending.
function sysRestart(state) {
    const r = state && state.restart;
    return r && r.needed ? "Restart needed: " + (r.why || "an update asks for it") : null;
}

// A doctor problem's fix ({argv, root}): as the user would type it, and as the page runs it.
// `drift …` runs through the page's own drift (asking for a password itself); a root command
// through pkexec, the password dialog.
function fixText(fix) {
    if (!fix)
        return "";
    var line = fix.argv.map(a => /^[\w.\/=:@+-]+$/.test(a) ? a : "'" + a.replace(/'/g, "'\\''") + "'").join(" ");
    return (fix.root && fix.argv[0] !== "drift" ? "sudo " : "") + line;
}

function fixArgv(fix, drift) {
    if (fix.argv[0] === "drift")
        return [drift].concat(fix.argv.slice(1));
    return fix.root ? ["pkexec"].concat(fix.argv) : fix.argv;
}

// The About card: `drift version --json` as rows, in the order and with the names of
// `drift report` (bin/drift_lib/report.py ABOUT). null (not answered yet): no rows.
var ABOUT = [["computer", "Computer"], ["system", "System"], ["kernel", "Kernel"], ["hyprland", "Hyprland"],
             ["quickshell", "Quickshell"], ["qt", "Qt"], ["drift", "Drift"], ["commit", "Commit"]];
function aboutRows(info) {
    if (!info)
        return [];
    return ABOUT.filter(([key]) => info[key]).map(([key, label]) => ({ label: label, value: String(info[key]) }));
}
// The same as plain text, one "Name: value" a line, for the clipboard.
function aboutText(info) {
    return aboutRows(info).map(r => r.label + ": " + r.value).join("\n");
}
