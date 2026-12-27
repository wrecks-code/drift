.pragma library

// The command line behind Launch.app() (Launch.qml), kept apart so it can be unit-tested.

// Unit names allow few characters, and "-" separates the parts of app-<launcher>-<app>-<rand>.
// "systemd 262 (262.2-1-arch)" -> whether --expand-environment exists (systemd 254+).
function supportsNoExpand(versionText) {
    const m = /systemd (\d+)/.exec(String(versionText));
    return !!m && Number(m[1]) >= 254;
}

function unitName(app, rand) {
    const name = String(app).replace(/\.desktop$/, "").replace(/[^A-Za-z0-9.]+/g, "_").slice(0, 100);
    return `app-drift-${name || "app"}-${rand}.scope`;
}

// `target`: a desktop entry or its id (string), or a command as an array.
// `app` names the unit; default: the entry id or the program's file name.
// null when there is nothing to start.
// `noExpand`: add --expand-environment=no (systemd ≥ 254 only; older systemd-run rejects it and
// doesn't expand "$" anyway).
function command(target, rand, app, noExpand = true) {
    const isCmd = Array.isArray(target);
    const id = isCmd ? "" : typeof target === "string" ? target : target?.id ?? "";
    const argv = isCmd ? target.map(String) : id ? ["gtk-launch", id] : [];
    if (!argv.length || !argv[0])
        return null;
    // --expand-environment=no: systemd-run ≥ 254 would otherwise rewrite "$" in the arguments.
    return ["systemd-run", "--user", "--scope", "--quiet", "--collect"].concat(noExpand ? ["--expand-environment=no"] : [], ["--slice=app.slice",
        "--unit=" + unitName(app || id || argv[0].split("/").pop(), rand), "--"], argv);
}

// What Launch.app() runs: the command, watched for its first second. A start that ends with an
// error in that second (gtk-launch finds no entry or no program, systemd-run no executable, the app
// exits at once) ends the watcher with that code; one still running after a second, or one that ended
// well, with 0. The output goes to /dev/null, as with execDetached. The command runs in the
// background, so a restart of the surface that ends the watcher leaves the app alone.
var WATCH = 'exec </dev/null >/dev/null 2>&1; "$@" & p=$!; i=0; '
    + 'while [ $i -lt 10 ]; do kill -0 $p 2>/dev/null || { wait $p; exit $?; }; sleep 0.1; i=$((i+1)); done; exit 0';

function watched(cmd) {
    return ["sh", "-c", WATCH, "drift-launch"].concat(cmd);
}

// The name a "did not start" notification gives: the entry's name, its id, or the program's file name.
function label(target) {
    if (Array.isArray(target))
        return String(target[0] || "").split("/").pop() || "The app";
    if (typeof target === "string")
        return target.replace(/\.desktop$/, "") || "The app";
    return target?.name || String(target?.id ?? "").replace(/\.desktop$/, "") || "The app";
}

// The notification for a start that failed: [summary, body].
function failure(target, code) {
    return [label(target) + " did not start", code === 127 ? "The program was not found." : "It ended at once with code " + code + "."];
}
