pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Where Drift keeps its files, from the XDG base directories as bin/drift_lib/paths.py finds them
//: $XDG_CONFIG_HOME, $XDG_STATE_HOME, $XDG_CACHE_HOME when one is an absolute path, else
// ~/.config, ~/.local/state, ~/.cache. `config` holds settings.json, colors.json, the lock and the
// drop-in widgets, `state` what the parts write at runtime, `cache` what can be fetched again.
// The one place a QML file finds a folder or a helper; lint holds it.
Singleton {
    readonly property string home: Quickshell.env("HOME")
    // The base folders themselves, for files of other programs (hypr/, user-dirs.dirs, thumbnails/).
    readonly property string configHome: base("XDG_CONFIG_HOME", "/.config")
    readonly property string stateHome: base("XDG_STATE_HOME", "/.local/state")
    readonly property string cacheHome: base("XDG_CACHE_HOME", "/.cache")
    readonly property string config: configHome + "/drift"
    readonly property string state: stateHome + "/drift"
    readonly property string cache: cacheHome + "/drift"
    // Files that last one login: pids, status, the settings app's open request (RuntimeDir).
    // /run/user/<uid> without it, as systemd makes it; never /tmp, which everyone may write to.
    readonly property string runtimeEnv: Quickshell.env("XDG_RUNTIME_DIR") || ""
    readonly property string runtime: runtimeEnv.startsWith("/") ? runtimeEnv : (uid !== "" ? "/run/user/" + uid : "")
    // Read only when the variable is missing.
    readonly property string uid: !runtimeMissing ? "" : ((ownStatus.text().match(/^Uid:\s+(\d+)/m) || [])[1] ?? "")
    readonly property FileView ownStatus: FileView {
        path: runtimeMissing ? "/proc/self/status" : ""
        blockLoading: true
        printErrors: false
    }
    readonly property bool runtimeMissing: !runtimeEnv.startsWith("/")

    function base(variable, fallback) {
        const value = Quickshell.env(variable) || "";
        return value.startsWith("/") ? value : home + fallback;
    }

    // The variable a test or a check sets to run its own copy of a helper.
    readonly property var overrides: ({
            "drift": "DRIFT_BIN",
            "drift-autostart": "DRIFT_AUTOSTART",
            "drift-bt-agent": "DRIFT_BT_AGENT",
            "drift-default-apps": "DRIFT_DEFAULT_APPS",
            "drift-displays": "DRIFT_DISPLAYS",
            "drift-nm-agent": "DRIFT_NM_AGENT"
        })
    // A helper `drift install` links into ~/.local/bin (drift, drift-calendar, …), or its override.
    function tool(name) {
        const own = overrides[name] ? Quickshell.env(overrides[name]) : "";
        return own || home + "/.local/bin/" + name;
    }
}
