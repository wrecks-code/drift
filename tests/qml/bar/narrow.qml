import QtQuick
import Quickshell
import qs
import qs.bar

// Headless test of narrow bars (docs/WIDGETS.md "Narrow bars"): a laptop's layout
// (the drop-in stands in for the tray, which would register on the session bus) on four bars at
// once, 2560, 2250 (the laptop's own screen), 1920 and 1280 px wide. They sit in a window so the
// pills' rows lay out; `drift test` runs this offscreen, so nothing shows on the desktop.
ShellRoot {
    FloatingWindow {
        id: win

        implicitWidth: 2560
        implicitHeight: t.widths.length * 56
        color: "black"

        TestRun {
            id: run
            // Each step waits for its condition; past this it runs anyway, so its checks fail.
            patience: 15000
        }

        Item {
            id: t
            function check(name, ok, info) {
                run.check(name, ok, info);
            }

            readonly property var widths: [2560, 2250, 1920, 1280]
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
                return Array.from(s.sections).reduce((all, z) => all.concat(Array.from(z.children).filter(c => c.slotId !== undefined)), []);
            }
            function slot(s, id) {
                return slotsOf(s).find(c => c.slotId === id) ?? null;
            }
            // Data for the laptop's widgets: a meeting soon (its title shows), the work day, an
            // all-day event, the microphone in use, traffic above its line.
            function feed(s) {
                const now = Date.now(), iso = ms => new Date(ms).toISOString(), today = Qt.formatDate(new Date(), "yyyy-MM-dd");
                for (const c of slotsOf(s)) {
                    const p = c.pill;
                    if (!p)
                        continue;
                    if (c.slotId === "nextMeeting")
                        p.meetings.feed = [{ summary: "Team sync with the planning group", start: iso(now + 4 * 60000), end: iso(now + 34 * 60000) }];
                    else if (c.slotId === "allDayEvents")
                        p.days.feed = [{ allDay: true, summary: "Offsite: Planning and room booking", start: today, end: iso(now + 86400000).slice(0, 10) }];
                    else if (c.slotId === "workTime")
                        p.day.work = { day: today, checked_in: true, at: now / 1000, hours: 4.9 };
                    else if (c.slotId === "privacyIndicator")
                        // Its own source: the machine's PipeWire would empty a `live` set by hand.
                        p.recording.source = { screen: [], camera: [], mic: ["Test"] };
                    else if (c.slotId === "networkTraffic") {
                        p.net.downDwell = { streak: 9, hotAt: now + 1e9 };
                        p.net.upDwell = { streak: 9, hotAt: now + 1e9 };
                    }
                }
            }
            // Pills that overlap (their frames, as far as their zone shows them), zones that run into
            // each other or past the strip's inner padding: empty when all is well.
            function overlaps(s) {
                const out = [], boxes = [];
                for (const z of Array.from(s.sections))
                    for (const c of Array.from(z.children).filter(c => c.slotId !== undefined && c.visible && c.width > 0)) {
                        const a = Math.max(z.x, z.x + c.x + c.leadNow), b = Math.min(z.x + z.width, z.x + c.x + c.width);
                        if (b > a)
                            boxes.push([a, b, c.slotId]);
                    }
                boxes.sort((p, q) => p[0] - q[0]);
                boxes.forEach((b, i) => {
                    if (i > 0 && b[0] < boxes[i - 1][1] - 0.01)
                        out.push(boxes[i - 1][2] + "/" + b[2]);
                });
                const [l, c, r] = s.sections;
                if (l.x < 20 || l.x + l.width > c.x || c.x + c.width > r.x || r.x + r.width > s.width - 20)
                    out.push("zones " + [l.x, l.x + l.width, c.x, c.x + c.width, r.x, r.x + r.width].join(","));
                return out;
            }
            function colonOff(s) {
                const time = slot(s, "time");
                return time?.pill ? time.pill.mapToItem(s, time.pill.implicitWidth / 2, 0).x - s.width / 2 : NaN;
            }
            // What a step waits for: every bar's folds and widths unchanged for longer than the
            // strip's settle pause (its last refit), and nothing moving. A fresh look per step.
            function settled() {
                let last = "", since = 0;
                return () => {
                    const look = strips.map(s => folds(s) + "|" + widthsOf(s) + "|" + s.moving).join(";");
                    if (look !== last) {
                        last = look;
                        since = Date.now();
                        return false;
                    }
                    return !strips.some(s => s.moving) && Date.now() - since > strips[0].settleMs + 200;
                };
            }
            function folds(s) {
                return slotsOf(s).filter(c => c.folded || c.dropped).map(c => c.slotId + (c.dropped ? " dropped" : "")).sort().join();
            }
            function widthsOf(s) {
                return slotsOf(s).filter(c => c.visible).map(c => c.slotId + ":" + c.width).join();
            }
            function fits(s) {
                t.check(s.width + " px: no two pills overlap, every zone in its room", overlaps(s).length === 0, overlaps(s).join() + " | " + widthsOf(s));
                t.check(s.width + " px: Time's colon on the screen centre", Math.abs(colonOff(s)) <= 0.5, colonOff(s));
                t.check(s.width + " px: it fits by folding, no zone cut off", Array.from(s.sections).every(z => !z.clip), Array.from(s.sections).map(z => z.width + "/" + z.implicitWidth).join());
            }

            Component.onCompleted: run.steps([[() => t.strips.length === 4 && t.strips.every(s => s.sections[1].ids.length === 8 && s.sections[2].ids.length === 9), () => {
                            t.check("four bars with the laptop's layout", t.strips.length === 4 && t.strips.every(s => s.sections[1].ids.length === 8 && s.sections[2].ids.length === 9), t.strips.map(s => s.width).join());
                            t.strips.forEach(s => t.feed(s));
                        }], [t.settled(), () => {
                            const [wide, laptop, mid, small] = t.strips;
                            t.check("the widgets are wide enough to need it: traffic, performance, the meeting's title", ["networkTraffic", "performanceMonitor", "nextMeeting"].every(id => t.slot(wide, id).width > 200), t.widthsOf(wide));
                            t.check("2560 px: nothing folds", t.folds(wide) === "" && wide.leftLevel === 0 && wide.rightLevel === 0, t.folds(wide));
                            t.strips.forEach(s => t.fits(s));
                            // The right half is 1232 px of 1105: Performance first (240 -> 208), still too wide, then Traffic.
                            t.check("2250 px (the laptop): the right end folds first, Performance and Traffic, as many as it takes", t.folds(laptop) === "networkTraffic,performanceMonitor", t.folds(laptop));
                            // As far as it must (how far depends on the pills' widths): the centre's right side from its outer end.
                            const midFolds = t.folds(mid).split(",");
                            // Performance's short form keeps its numbers, so at 1920 px it may drop out as the last resort.
                            t.check("1920 px: the right end first, then the centre's right side from its outer end, the left half keeps its full form", ["networkTraffic", "performanceMonitor"].every(id => midFolds.some(f => f.startsWith(id))) && (!midFolds.includes("workTime") || midFolds.includes("allDayEvents")) && !/nextMeeting|weatherMoon|windowTitle/.test(t.folds(mid)) && midFolds.every(f => !f.endsWith("dropped") || f === "performanceMonitor dropped"), t.folds(mid));
                            t.check("1280 px: the centre's right side folds too, then widgets drop out from the right end", /workTime/.test(t.folds(small)) && /performanceMonitor dropped/.test(t.folds(small)) && !/nextMeeting|weatherMoon/.test(t.folds(small)), t.folds(small));
                            const perf = t.slot(laptop, "performanceMonitor");
                            t.check("a folded widget gets Compact, its own setting stays", perf.conf.display === "compact" && perf.stored.display === "full" && perf.width < t.slot(wide, "performanceMonitor").width, [perf.conf.display, perf.stored.display, perf.width]);
                            // Room again: everything comes back.
                            small.width = 2560;
                        }], [t.settled(), () => {
                            const small = t.strips[3];
                            t.check("given the room again, every widget unfolds and shows", t.folds(small) === "" && t.widthsOf(small) === t.widthsOf(t.strips[0]), t.folds(small) + " | " + t.widthsOf(small));
                            t.fits(small);
                            // And narrow again: the same folds as before.
                            small.width = 1280;
                        }], [t.settled(), () => {
                            const small = t.strips[3];
                            t.fits(small);
                            t.check("narrow again: it folds the same way", /workTime/.test(t.folds(small)) && /dropped/.test(t.folds(small)), t.folds(small));
                            // Window Title on the 2560 px bar: a focused browser window with a long title.
                            t.focusTitle(t.titles[0]);
                        }], [t.settled(), () => t.titleShows(t.titles[0])], [0, () => t.focusTitle(t.titles[1])], [t.settled(), () => t.titleShows(t.titles[1])], [0, () => t.focusTitle(t.titles[2])], [t.settled(), () => t.titleShows(t.titles[2])],
                // On the 1920 px bar a long title folds Window Title; a short one afterwards
                // shows again (the full form it had when it folded no longer counts).
                [0, () => t.focusTitle(t.titles[1], t.strips[2])], [t.settled(), () => {
                            const mid = t.strips[2], c = t.slot(mid, "windowTitle");
                            t.check("1920 px, a long title: Window Title folds", c.shows && c.folded, [c.folded, c.dropped, c.width, t.folds(mid)].join());
                            t.fits(mid);
                            t.focusTitle(t.titles[2], mid);
                        }], [t.settled(), () => {
                            const mid = t.strips[2], c = t.slot(mid, "windowTitle"), label = c.pill.label;
                            t.check("1920 px, then a short title: it shows, not folded", c.shows && !c.folded && label.text === t.titles[2] && label.visible && label.width > 0, [c.folded, c.fullForm, c.foldWidth, c.foldDetail, c.detailWidth, t.folds(mid)].join());
                            t.fits(mid);
                        }]])

            // A title of a usual length, one longer than titleWidth (600), a short one.
            readonly property var titles: ["example/project: A page title of an everyday size", "Chapter 12 | A long title: colons, commas, plus+signs and under_scores; the end is cut off | https://docs.example.org/guide/ (2 files) - example (Workspace)", "Editor"]
            function focusTitle(title, strip) {
                const p = slot(strip ?? strips[0], "windowTitle").pill;
                p.focusedData.appId = "brave-browser";
                p.focusedData.title = title;
                p.shown = true;
            }
            function titleShows(title) {
                const wide = strips[0], c = slot(wide, "windowTitle"), label = c.pill.label;
                const max = c.stored.titleWidth * (c.pill.look?.pillScale ?? 1);
                const info = [c.folded, c.dropped, c.width, label.width, label.text.length].join();
                t.check("2560 px, title of " + title.length + " characters: it shows, not folded", c.shows && !c.folded && label.text === title && label.visible && label.width > 0, info);
                t.check("2560 px, title of " + title.length + " characters: the pill is at most titleWidth, the text cut at its end", c.pill.implicitWidth <= max && (label.implicitWidth > label.width) === label.truncated, info);
                t.check("2560 px, title of " + title.length + " characters: nothing folds", t.folds(wide) === "" && wide.leftLevel === 0 && wide.rightLevel === 0, t.folds(wide));
            }
        }
    }
}
