import QtQuick
import Quickshell
import qs
import qs.bar
import "kit/services" as Svc

// One line for the bar's text: every built-in widget that draws text, in each state that
// draws text (the full form with its detail, the folded short form; each tone, so normal, quiet and
// the bold attention; the time's bold clock), and the baseline of every text in window coordinates:
// all the same. Every icon's centre (BarIcon, the drawn Glyph) is the line's centre.
// `drift test` runs this once per bar size (Settings → Bar → Size), offscreen; DRIFT_SHOT=<path>
// saves a picture of the bar as <path>.png.
ShellRoot {
    FloatingWindow {
        id: win

        implicitWidth: 4000
        implicitHeight: 56
        color: "black"

        TestRun {
            id: run
            // Each step waits for its condition; past this it runs anyway, so its checks fail.
            patience: 20000
        }

        Item {
            id: t
            function check(name, ok, info) {
                run.check(name, ok, info);
            }
            // [ms, fn] runs fn after ms; [cond, fn] once cond() holds; [ms, fn, cond] after ms and
            // once cond() holds. 20 s at most (a busy machine: keyboardLayout had no text yet
            // after a fixed 4 s).

            anchors.fill: parent

            BarStrip {
                id: strip
                width: 4000
                height: 56
            }

            // Every widget that draws text, as layouts.json `baseline` puts them.
            readonly property var widgets: ["windowTitle", "keyboardLayout", "updateNews", "runningTasks", "nextMeeting", "weatherMoon", "time", "date", "workTime", "allDayEvents", "privacyIndicator", "networkTraffic", "diskSpace", "performanceMonitor", "notificationBell", "quickSettings"]
            // Widgets that must show text here (Quick Settings' numbers
            // need a live audio or battery).
            readonly property var mustDraw: widgets.filter(id => id !== "quickSettings")

            function slotsOf() {
                return Array.from(strip.sections).reduce((all, z) => all.concat(Array.from(z.children).filter(c => c.slotId !== undefined)), []);
            }
            function slot(id) {
                return slotsOf().find(c => c.slotId === id) ?? null;
            }
            // The visible texts and icons in an item: [{ item, kind: "text" | "icon" }].
            function marks(item, out) {
                for (const c of Array.from(item.children ?? [])) {
                    if (!c.visible || c.opacity === 0 || c.width === 0)
                        continue;
                    const isText = c.baselineOffset !== undefined && typeof c.text === "string" && c.font !== undefined;
                    // BarDot, the dot between two groups in a pill, is a mark: centred like an icon. So is
                    // the letter that stands for an app without an icon here.
                    if (isText && c.text !== "")
                        out.push({ item: c, kind: c.font.family === "Material Symbols Rounded" || c.text === "•" || c.objectName === "appIconLetter" ? "icon" : "text" });
                    else if ((c.kind !== undefined && c.litColor !== undefined) || c.icons !== undefined)
                        out.push({ item: c, kind: "icon" });
                    marks(c, out);
                }
                return out;
            }
            function baselineY(x) {
                return x.mapToItem(win.contentItem, 0, x.baselineOffset).y;
            }
            function centreY(x) {
                return x.mapToItem(win.contentItem, 0, x.height / 2).y;
            }
            function lineCentre() {
                const c = slot("time");
                return c.mapToItem(win.contentItem, 0, c.height / 2).y;
            }
            // Every text on one baseline (the time's), every icon centred on the slots' centre line.
            // Every widget that must draw text has a text mark (what the first check below asks).
            // What a step waits for: the strip still for 600 ms (a change starts to move within
            // that time) and `also()` holding. A fresh look per step.
            function still(also) {
                let since = 0;
                return () => {
                    if (strip.moving || (also && !also())) {
                        since = 0;
                        return false;
                    }
                    since = since || Date.now();
                    return Date.now() - since >= 600;
                };
            }
            function drawsText() {
                return mustDraw.every(id => {
                    const c = slot(id);
                    return !!c?.shows && marks(c, []).some(m => m.kind === "text");
                });
            }
            function measure(state) {
                const all = [];
                for (const id of widgets) {
                    const c = slot(id);
                    if (c?.shows)
                        for (const m of marks(c, []))
                            all.push(Object.assign(m, { id: id }));
                }
                const ref = all.find(m => m.id === "time" && m.kind === "text");
                t.check(state + ": the time draws text", !!ref);
                if (!ref)
                    return all;
                const line = baselineY(ref.item), mid = lineCentre();
                const off = all.filter(m => m.kind === "text" && Math.abs(baselineY(m.item) - line) > 0.01);
                t.check(state + ": every text on the time's baseline (" + line.toFixed(2) + ")", off.length === 0, off.map(m => m.id + " '" + m.item.text + "' " + (baselineY(m.item) - line).toFixed(2) + " px").join(", "));
                const icons = all.filter(m => m.kind === "icon");
                const skew = icons.filter(m => Math.abs(centreY(m.item) - mid) > 0.5);
                t.check(state + ": every icon centred on the line (" + mid.toFixed(2) + ")", skew.length === 0, skew.map(m => m.id + " " + (m.item.name || m.item.kind || "icon") + " " + (centreY(m.item) - mid).toFixed(2) + " px").join(", "));
                return all;
            }
            // Data for every widget that draws text only with something to show.
            function feed() {
                const now = Date.now(), iso = ms => new Date(ms).toISOString(), today = Qt.formatDate(new Date(), "yyyy-MM-dd");
                const tomorrow = iso(now + 86400000).slice(0, 10);
                for (const c of slotsOf()) {
                    const p = c.pill;
                    if (!p)
                        continue;
                    if (c.slotId === "nextMeeting")
                        p.meetings.feed = [{ summary: "Team sync with the planning group", start: iso(now + 4 * 60000), end: iso(now + 34 * 60000) }];
                    else if (c.slotId === "allDayEvents")
                        p.days.feed = [{ allDay: true, summary: "Offsite: Alex Example", start: today, end: tomorrow }, { allDay: true, summary: "Holiday", start: today, end: tomorrow }];
                    else if (c.slotId === "workTime")
                        p.day.work = { day: today, checked_in: true, at: now / 1000, hours: 4.9 };
                    else if (c.slotId === "privacyIndicator") {
                        // The word style: "Mic" is a BarText on the bar's line.
                        p.conf = Object.assign({}, p.conf, { style: "word" });
                        // Through a fake source: `live` set by hand was cleared again when the
                        // real Privacy service's first report came late under load.
                        p.recording.source = { screen: [], camera: [], mic: ["Test call"] };
                    }
                    else if (c.slotId === "weatherMoon") {
                        // The temperature shows only with current weather.
                        Svc.Weather.weather = { available: true, loading: false, temp: 5, tempF: 41, feelsLike: 3, feelsLikeF: 37, wind: 10, humidity: 80, wCode: 3, isDay: true };
                        Svc.Weather.fetchedAt = now;
                        Svc.Weather.now = now;
                    }
                    else if (c.slotId === "networkTraffic") {
                        p.net.downDwell = { streak: 9, hotAt: now + 1e9 };
                        p.net.upDwell = { streak: 9, hotAt: now + 1e9 };
                    } else if (c.slotId === "windowTitle") {
                        p.focusedData.appId = "brave-browser";
                        p.focusedData.title = "example/project: A page title of an everyday size";
                        p.shown = true;
                    } else if (c.slotId === "keyboardLayout")
                        p.layouts.state = { codes: ["de", "us"], active: 0 };
                    else if (c.slotId === "updateNews")
                        p.newsData.news = { items: [{ time: iso(now), title: "Firefox 150" }], attention: [] };
                    else if (c.slotId === "runningTasks")
                        p.tasksData.tasks = [{ id: "a", title: "Nightly build", state: "waiting", since: now, changed: now, chain: [] }];
                    else if (c.slotId === "notificationBell")
                        p.bellData.session = { notifications: 3, doNotDisturb: false };
                }
            }
            // Every widget with a short form in its full form, or folded.
            function setExpanded(on) {
                for (const c of slotsOf())
                    if (c.pill && "expanded" in c.pill)
                        c.pill.expanded = on;
            }
            // Every text and icon in one tone.
            function setTone(tone) {
                for (const c of slotsOf())
                    for (const m of marks(c, []))
                        if (m.item.tone !== undefined)
                            m.item.tone = tone;
            }

            Component.onCompleted: run.steps([[2000, () => t.feed()], [0, () => t.setExpanded(true)], [t.still(() => t.drawsText()), () => {
                            const all = t.measure("full form");
                            const drawn = new Set(all.filter(m => m.kind === "text").map(m => m.id));
                            const missing = t.mustDraw.filter(id => !drawn.has(id));
                            t.check("every widget that draws text shows it", missing.length === 0, "no text: " + missing.join(", "));
                            t.check("the detail shows: All-Day Events' title after its colon, the meeting's title", all.some(m => m.id === "allDayEvents" && /Alex/.test(m.item.text)) && all.some(m => m.id === "nextMeeting" && /Team/.test(m.item.text)), all.filter(m => m.id === "allDayEvents").map(m => m.item.text).join("|"));
                            t.check("the time is drawn in its bold weight", all.some(m => m.id === "time" && m.item.clock === true));
                            const shot = Quickshell.env("DRIFT_SHOT");
                            if (shot)
                                t.grabToImage(r => r.saveToFile(shot + ".png"));
                        }], [0, () => t.setExpanded(false)], [t.still(), () => {
                            const all = t.measure("folded");
                            const day = all.filter(m => m.id === "allDayEvents").map(m => m.item.text);
                            t.check("folded: the detail is gone, the short form stays", !day.some(s => /Alex/.test(s)) && day.includes("Offsite"), day.join("|"));
                            t.setExpanded(true);
                        }], [2500, () => t.setTone("quiet")], [t.still(), () => t.measure("quiet")], () => t.setTone("attention"), [t.still(), () => {
                            t.measure("attention (bold)");
                            const one = t.marks(t.slot("date"), [])[0]?.item;
                            t.check("attention draws bold", !!one && one.font.weight > Font.Normal, one?.font.weight);
                            // Not by colour and weight alone: a 2 px line under the text, below its baseline.
                            const line = one ? Array.from(one.children).find(c => c.visible && c.height === 2) : null;
                            t.check("attention draws a 2 px line under the text", !!line && line.width > 0 && line.y > one.baselineOffset, line ? line.y + " vs " + one.baselineOffset : "none");
                            if (Quickshell.env("DRIFT_SHOT"))
                                t.grabToImage(r => r.saveToFile(Quickshell.env("DRIFT_SHOT") + "-attention.png"));
                        }], [300, () => t.setTone("normal")], [100, () => t.measure("normal")]])
        }
    }
}
