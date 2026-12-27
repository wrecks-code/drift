import QtQuick
import Quickshell
import Quickshell.Hyprland
import "kit/qs"
import "standins.js" as StandIns

// The dock laid out on real-shaped content: DP-9's dock with many apps, one of them with
// enough windows for a two-digit count, at the Size slider's smallest, default and largest icon
// (48, 128, 160 px), always up. bin/drift_lib/testing.py gives the stand-in Hyprland the windows
// (DOCK_LAYOUT_HYPR); `drift test surfacelayout` (surfacelayout2x) runs it at QT_SCALE_FACTOR 1 (2) on three
// monitors; the checks are layout.js's (LayoutCheck.qml).
ShellRoot {
    // As surfaces/dock/shell.qml: lastIpcObject only updates on refresh.
    Component.onCompleted: Hyprland.refreshToplevels()

    Variants {
        id: docks
        model: Quickshell.screens
        Dock {}
    }

    TestRun {
        id: run
        patience: 30000
    }

    LayoutCheck {
        id: check
        runner: run
        where: "dock, scale " + (Quickshell.env("QT_SCALE_FACTOR") || "1")
    }

    Item {
        id: t

        function dock(name) {
            return docks.instances.find(d => d.screen?.name === name) ?? null;
        }
        function findAll(item, test, out) {
            if (!item)
                return out;
            if (test(item))
                out.push(item);
            for (const c of item.children)
                findAll(c, test, out);
            return out;
        }
        // DP-9's icons, and the window they are drawn in (by their host: an offscreen window's own
        // screen is not the one it was given).
        function icons() {
            const d = t.dock("DP-9");
            const all = [];
            for (const w of StandIns.windows)
                t.findAll(w.contentItem, o => o.host === d && o.leaving !== undefined && o.key !== undefined, all);
            return all;
        }
        function panel() {
            const d = t.dock("DP-9");
            return StandIns.windows.find(w => t.findAll(w.contentItem, o => o.host === d && o.key !== undefined, []).length > 0)?.contentItem ?? null;
        }
        function sized(px) {
            return [() => DriftSettings.set("driftDock", "iconSize", px), [() => t.dock("DP-9")?.shown && t.icons().length >= 12 && check.settled(t.panel()), () => check.measure(t.panel(), px + " px")]];
        }

        Component.onCompleted: {
            DriftSettings.set("driftDock", "hideMode", "never");
            run.steps([[() => Quickshell.screens.length === 3, () => {}]].concat(t.sized(48), t.sized(128), t.sized(160), [() => check.report(3)]));
        }
    }
}
