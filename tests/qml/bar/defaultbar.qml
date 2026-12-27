import QtQuick
import Quickshell
import qs
import qs.bar
import "kit/bar/layout.js" as Layout

// Headless test of the bar a new install has, on a computer with a graphics card and a second drive
// that is nearly full (stand-ins for nvidia-smi and lsblk, run_bar_default), at the widths of common
// screens. A bar that was just mapped, or that stands on a still screen, gets no frames for a while:
// here none of the pills' motions gets any, so each lands by its watchdog, long after the bar has
// looked at the widths.
ShellRoot {
    FloatingWindow {
        id: win

        implicitWidth: 2560
        implicitHeight: t.widths.length * 56
        color: "black"

        TestRun {
            id: run
            patience: 15000
        }

        Item {
            id: t

            readonly property var widths: [2560, 1920, 1440, 1366, 1280]
            readonly property var strips: Array.from(children).filter(c => c.sections !== undefined).sort((a, b) => a.y - b.y)

            anchors.fill: parent

            Repeater {
                model: t.widths

                BarStrip {
                    required property int modelData
                    required property int index
                    y: index * 56
                    width: modelData
                    height: 56
                }
            }

            function slotsOf(s) {
                return s.sections.reduce((all, z) => all.concat(z.cells.filter(c => c.slotId !== undefined)), []);
            }
            function slot(s, id) {
                return slotsOf(s).find(c => c.slotId === id) ?? null;
            }
            // Every motion in an item (kit/motion/Appear.qml).
            function motions(item) {
                return Array.from(item?.children ?? []).reduce((all, c) => all.concat(c._frames !== undefined ? [c] : motions(c)), []);
            }
            function widthsOf(s) {
                return slotsOf(s).filter(c => c.present).map(c => `${c.slotId}${c.dropped ? " dropped" : c.folded ? " folded" : ""}:${c.width}`).join();
            }
            // Nothing moves and no fold or width changed for longer than the strip's pause. A fresh look per step.
            function settled() {
                let last = "", since = 0;
                return () => {
                    const look = strips.map(widthsOf).join(";");
                    if (look !== last || strips.some(s => motions(s).some(m => m.running))) {
                        last = look;
                        since = Date.now();
                        return false;
                    }
                    return Date.now() - since > strips[0].settleMs + 200;
                };
            }
            // The dropped widgets of the right half that the room left over would hold.
            function wronglyOut(s) {
                const free = s.fit.right.room - s.fit.right.need;
                return slotsOf(s).filter(c => c.present && c.dropped && c.natWidth + Layout.foldMargin <= free).map(c => `${c.slotId} needs ${c.natWidth} of ${free}`);
            }
            function look(when) {
                for (const s of strips) {
                    run.check(`${s.width} px, ${when}: nothing is left out that has room`, wronglyOut(s).length === 0, wronglyOut(s).join() + " | " + widthsOf(s));
                    run.check(`${s.width} px, ${when}: each zone in its room`, s.sections.every(z => !z.clip), widthsOf(s));
                    const perf = slot(s, "performanceMonitor");
                    run.check(`${s.width} px, ${when}: CPU, GPU and memory are there with their numbers`, perf.shows && perf.width > 100 && /^\d+%$/.test(perf.pill.load.cpuText) && perf.pill.load.gpuVisible, widthsOf(s));
                    run.check(`${s.width} px, ${when}: a pill's short width is the one it rests at`, !perf.folded || perf.dropped || perf.shortWidth === perf.width, [perf.shortWidth, perf.width]);
                }
                run.check(`2560 px, ${when}: nothing folds`, slotsOf(strips[0]).every(c => !c.folded), widthsOf(strips[0]));
                run.check(`1920 px, ${when}: the full drive is there beside the system's`, slot(strips[1], "diskSpace").shows && slot(strips[1], "diskSpace").pill.drives.length === 2, widthsOf(strips[1]));
            }

            Component.onCompleted: run.steps([[() => t.strips.length === t.widths.length && t.strips.every(s => t.slot(s, "performanceMonitor")?.pill && t.slot(s, "diskSpace")?.pill), () => {
                            for (const s of t.strips)
                                t.motions(s).forEach(m => m._frames.paused = true);
                        }], [() => t.strips.every(s => t.slot(s, "performanceMonitor").pill.load.showVram && t.slot(s, "diskSpace").present), () => {}], [t.settled(), () => {
                            t.look("without frames");
                            // Another fold and back, with frames.
                            for (const s of t.strips)
                                t.motions(s).forEach(m => m._frames.paused = false);
                            t.strips[2].width = 2560;
                        }], [t.settled(), () => {
                            run.check("given the room, everything unfolds", t.slotsOf(t.strips[2]).every(c => !c.folded), t.widthsOf(t.strips[2]));
                            t.strips[2].width = 1440;
                        }], [t.settled(), () => t.look("narrow again")]])
        }
    }
}
