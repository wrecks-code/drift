import QtQuick
import Quickshell
import "kit/qs"
import "standins.js" as StandIns

// The workspace overview laid out on real-shaped content: DP-9's cards for workspaces named
// like real windows (tests/fixtures/real/window-titles.json), each with windows titled so, at the
// Size slider's smallest, default and largest card (15, 30, 45 % of the screen), with app icons and
// no live previews (no GL offscreen). bin/drift_lib/testing.py gives the stand-in Hyprland the
// workspaces (OVERVIEW_LAYOUT_HYPR); `drift test surfacelayout` (surfacelayout2x) runs it at QT_SCALE_FACTOR 1 (2) on
// three monitors; the checks are layout.js's (LayoutCheck.qml).
ShellRoot {
    Overview {
        id: ov
    }

    TestRun {
        id: run
        patience: 30000
    }

    LayoutCheck {
        id: check
        runner: run
        where: "overview, scale " + (Quickshell.env("QT_SCALE_FACTOR") || "1")
    }

    Item {
        id: t

        function win(name) {
            return StandIns.windows.find(w => w.modelData?.name === name && w.cardW !== undefined) ?? null;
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
        function cards() {
            return findAll(win("DP-9")?.contentItem, o => o.picked !== undefined && o.zoom !== undefined && o.isActive !== undefined, []);
        }
        function sized(percent) {
            return [
                [() => !ov.mapped, () => {
                        DriftSettings.set("driftOverview", "cardSize", percent);
                        ov.lastToggle = 0;
                        ov.toggleAt("DP-9");
                    }],
                [() => ov.shown && t.cards().length >= 6 && check.settled(t.win("DP-9").contentItem), () => {
                        check.measure(t.win("DP-9").contentItem, percent + " %");
                        ov.lastToggle = 0;
                        ov.toggleAt("DP-9");
                    }]
            ];
        }

        Component.onCompleted: {
            DriftSettings.set("driftOverview", "livePreviews", false);
            DriftSettings.set("driftOverview", "appIcons", true);
            run.steps([[() => Quickshell.screens.length === 3, () => {}]].concat(t.sized(15), t.sized(30), t.sized(45), [() => check.report(3)]));
        }
    }
}
