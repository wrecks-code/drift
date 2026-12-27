import QtQuick
import Quickshell
import "qs"

// What the last `drift apply` said about the page's settings, for pages whose values a program
// other than Drift reads from a generated file (Hyprland, hypridle): `readonly property DriftApply
// applier` of the page, `page: page`. The apply itself is not the page's: SettingsApply (in the bar
// and the settings app) runs it on every change of settings.json, whoever made it.
// `failure` is what it said about this page's group, or about the whole file, "" when nothing;
// `finished()` follows every apply.
QtObject {
    id: root

    required property var page
    // state/apply/problems.json: { settings id or "*": the FAIL and WARN lines }.
    property var problems: ({})
    readonly property string failure: [problems[page.store] ?? "", problems["*"] ?? ""].filter(t => t !== "").join("\n")
    signal finished

    readonly property LiveFile file: LiveFile {
        path: Paths.state + "/apply/problems.json"
        onRead: text => {
            try {
                root.problems = JSON.parse(text).problems ?? {};
            } catch (e) {}
            root.finished();
        }
    }
}
