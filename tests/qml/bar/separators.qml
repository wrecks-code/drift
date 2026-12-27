import QtQuick
import Quickshell
import qs
import qs.bar

// Headless test of the bar's separators: a laptop's right zone (the drop-in stands
// in for the tray, which would register on the session bus), Privacy Indicator, Network Traffic
// and Performance Monitor appearing and leaving in every order, with the Drift motion. After
// each step, once nothing moves, it reads what the zone draws, left to right (the texts and
// shapes, wherever they come from: a separator of the bar or a dot a widget draws itself), and
// checks that no two dots stand side by side and none stands at the zone's edge. A second bar
// has Update News before a separator, the other widget that drew a dot at its end earlier.
// `drift test` runs it offscreen, so nothing shows on the desktop.
ShellRoot {
    FloatingWindow {
        id: win

        implicitWidth: 2560
        implicitHeight: 112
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

            anchors.fill: parent

            BarStrip {
                id: strip
                width: 2560
                height: 56
            }
            BarStrip {
                id: newsStrip
                y: 56
                width: 2560
                height: 56
            }

            readonly property var zone: strip.sections[2]
            function slot(zone, id) {
                return Array.from(zone.children).find(c => c.slotId === id) ?? null;
            }

            // The three widgets that come and go, switched by hand: their own data stays below its
            // line (the test's settings), so the machine's load and traffic change nothing.
            readonly property var widgets: ["privacyIndicator", "networkTraffic", "performanceMonitor"]
            function set(id, on) {
                const p = slot(zone, id).pill;
                const hot = on ? { streak: 9, hotAt: Date.now() + 1e9 } : null;
                if (id === "privacyIndicator") {
                    // Its own source too: the service's first read must not undo it later.
                    p.recording.source = { mic: on ? ["test"] : [] };
                    p.recording.live = on ? ["mic"] : [];
                }
                else if (id === "networkTraffic") {
                    p.net.downDwell = hot;
                    p.net.upDwell = null;
                } else
                    p.load.dwell = { cpu: hot, gpu: null, ram: null };
            }
            // What a zone draws, left to right: { x (its centre in the zone), dot, what, slot }.
            function ink(zone) {
                const out = [];
                const walk = (it, slotId) => {
                    if (!it.visible || it.opacity <= 0 || it.width <= 0)
                        return;
                    if (it.slotId !== undefined)
                        slotId = it.slotId;
                    else if (it.kind === "separator")
                        slotId = "separator";
                    const kids = Array.from(it.children);
                    const text = typeof it.text === "string" && it.font !== undefined ? it.text.trim() : null;
                    if (text !== null) {
                        if (text !== "")
                            out.push({ x: it.mapToItem(zone, it.width / 2, 0).x, dot: text === "•", what: text, slot: slotId });
                        return;
                    }
                    if (kids.length === 0 && it.height > 0 && ("color" in it || "source" in it || typeof it.requestPaint === "function" || /Shape|Image|Arrow|Icon/.test(String(it))))
                        out.push({ x: it.mapToItem(zone, it.width / 2, 0).x, dot: false, what: String(it).split("(")[0], slot: slotId });
                    kids.forEach(c => walk(c, slotId));
                };
                walk(zone, "");
                return out.sort((a, b) => a.x - b.x);
            }
            function inkText(zone) {
                return ink(zone).map(i => (i.dot ? "•" : i.what) + "@" + Math.round(i.x) + "[" + i.slot + "]").join(" ");
            }
            // Two dots side by side, or a dot first or last: empty when all is well.
            function strayDots(zone) {
                const seq = ink(zone), out = [];
                seq.forEach((i, k) => {
                    if (!i.dot)
                        return;
                    if (k === 0 || k === seq.length - 1)
                        out.push("at the edge (" + i.slot + ")");
                    else if (seq[k - 1].dot)
                        out.push("two side by side (" + seq[k - 1].slot + ", " + i.slot + ")");
                });
                return out;
            }
            function moving(zone) {
                return Array.from(zone.children).some(c => c.moving || (c.kind === "separator" && c.grow > 0 && c.grow < 1));
            }
            function state(on) {
                return t.widgets.filter((id, k) => on[k]).join("+") || "none";
            }
            // Every way to go from one of the 8 states to another by one widget (24 steps): a
            // walk through all of them, each step once.
            function walk() {
                const edges = {};
                for (let s = 0; s < 8; s++)
                    edges[s] = [0, 1, 2].map(b => s ^ (1 << b));
                const path = [], stack = [0];
                while (stack.length) {
                    const v = stack[stack.length - 1];
                    if (edges[v].length)
                        stack.push(edges[v].shift());
                    else
                        path.push(stack.pop());
                }
                return path.reverse();
            }

            // Waits until nothing in the zone moves (at most 4 s), then checks it.
            // The next step: once nothing in the zone has moved for 400 ms (what changed starts to
            // move within that time), its checks.
            function settled(zone, name, then) {
                let since = 0;
                run.queue.unshift([() => {
                        if (t.moving(zone)) {
                            since = 0;
                            return false;
                        }
                        since = since || Date.now();
                        return Date.now() - since >= 400;
                    }, () => {
                        t.check(name + ": nothing moves any more", !t.moving(zone));
                        then();
                    }]);
            }

            Component.onCompleted: {
                const steps = [[() => t.zone.ids.length === 9, () => {
                                t.check("the laptop's right zone", t.zone.ids.join() === "privacyIndicator,separator,networkTraffic,performanceMonitor,separator,hello,separator,notificationBell,quickSettings", t.zone.ids.join());
                                t.widgets.forEach(id => t.set(id, false));
                            }]];
                const path = t.walk();
                t.check("the walk takes every step between two states once", path.length === 25, path.length);
                let prev = 0;
                path.slice(1).forEach(s => {
                    const bit = [0, 1, 2].find(b => ((prev ^ s) >> b) & 1);
                    const on = [0, 1, 2].map(b => !!((s >> b) & 1));
                    const name = (on[bit] ? t.widgets[bit] + " appears" : t.widgets[bit] + " leaves") + " (now " + t.state(on) + ")";
                    steps.push(() => {
                            t.set(t.widgets[bit], on[bit]);
                            t.settled(t.zone, name, () => {
                                const shows = t.widgets.map(id => t.slot(t.zone, id).shows);
                                t.check(name + ": the widgets that show are the ones switched on", shows.every((x, k) => x === on[k]), shows.join());
                                const drawn = t.widgets.map(id => t.ink(t.zone).some(i => i.slot === id));
                                t.check(name + ": a widget that shows draws something, one that doesn't draws nothing", drawn.every((x, k) => x === on[k]), drawn.join() + " | " + t.inkText(t.zone));
                                t.check(name + ": no two dots side by side, none at the zone's edge", t.strayDots(t.zone).length === 0, t.strayDots(t.zone).join() + " | " + t.inkText(t.zone));
                            });
                        });
                    prev = s;
                });
                // Update News before a separator: one dot between it and the next widget.
                steps.push([0, () => {
                        const z = newsStrip.sections[2];
                        z.ids = ["updateNews", "separator", "hello"];
                    }], [() => !!t.slot(newsStrip.sections[2], "updateNews")?.pill?.news, () => {
                        const p = t.slot(newsStrip.sections[2], "updateNews").pill;
                        p.news.news = { items: [{ name: "drift", time: new Date().toISOString() }], attention: [] };
                        p.news.lastSeen = 0;
                        t.settled(newsStrip.sections[2], "update news shows", () => {
                            const z = newsStrip.sections[2];
                            t.check("update news shows", t.slot(z, "updateNews").shows, t.inkText(z));
                            t.check("update news before a separator: one dot, none at its own end", t.strayDots(z).length === 0 && t.ink(z).filter(i => i.dot).length === 1, t.strayDots(z).join() + " | " + t.inkText(z));
                        });
                    }]);
                run.steps(steps);
            }
        }
    }
}
