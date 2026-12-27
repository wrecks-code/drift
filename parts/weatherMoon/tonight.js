.pragma library
.import "../../kit/bar/clock.js" as Clock
.import "../../kit/bar/dates.js" as Dates

// What the Weather & Moon popout lists for tonight, kept free of QML so tests/unit/tonight.test.mjs
// can run it: only what can be seen from here with the naked eye, and only if the forecast says the
// sky is clear then. Big events (eclipses, meteor peaks, supermoon) come in when they are close.

const COMPASS = ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"];

// In the time format of `look` (kit/bar/clock.js).
function fmtTime(d, look) {
    return d ? Clock.time(d, look) : "—";
}

function direction(azimuth) {
    return COMPASS[Math.round(azimuth / 45) % 8];
}

function fmtDayShort(d, now, look) {
    const days = Math.round((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - new Date(now.getFullYear(), now.getMonth(), now.getDate())) / 86400000);
    if (days === 0)
        return "tonight";
    if (days === 1)
        return "tomorrow night";
    return Dates.text(d, "short", look);
}

// Open-Meteo hourly code for that hour: clear (0, 1) or partly cloudy (2) counts as visible; an
// hour the forecast doesn't cover counts as clear.
function clearAt(d, hourly) {
    const t = new Date(d.getFullYear(), d.getMonth(), d.getDate(), d.getHours()).getTime();
    for (const h of hourly) {
        if (new Date(h.rawTime).getTime() === t)
            return h.wCode <= 2;
    }
    return true;
}

// Tonight's window: from now until midnight (after midnight, until 6:00).
function eveningEnd(now) {
    return new Date(now.getFullYear(), now.getMonth(), now.getDate(), now.getHours() < 6 ? 6 : 24);
}

// { rows: [≤ 4 { date, kind, label, value }], cloudy: nothing listed because clouds hide it }.
function skyTonight(sky, issPasses, now, hourly, look) {
    const result = { rows: [], cloudy: false };
    if (!sky)
        return result;
    const end = eveningEnd(now);
    const rows = [];
    let hiddenByClouds = 0;
    const inEvening = d => d.getTime() >= now.getTime() && d.getTime() <= end.getTime();
    const push = (row, d) => {
        if (clearAt(d, hourly))
            rows.push(row);
        else
            hiddenByClouds++;
    };
    for (const p of sky.planets || []) {
        if (p.magnitude > 2 || !inEvening(p.best.date))
            continue;
        push({ date: p.best.date, kind: p.name.toLowerCase(), label: p.name, value: fmtTime(p.best.date, look) + "  ·  " + direction(p.best.azimuth) }, p.best.date);
    }
    for (const pass of issPasses) {
        if (!inEvening(pass.start))
            continue;
        push({ date: pass.start, kind: "iss", label: "ISS", value: fmtTime(pass.start, look) + "  ·  from the " + direction(pass.startAzimuth) }, pass.start);
    }
    for (const e of sky.events || []) {
        const days = (e.date.getTime() - now.getTime()) / 86400000;
        let m;
        if ((m = e.title.match(/^(.+) peak$/)) && days <= 2) {
            const rate = (e.detail.match(/~(\d+)/) || [])[1];
            rows.push({ date: e.date, kind: "meteor", label: m[1], value: fmtDayShort(e.date, now, look) + (rate ? "  ·  up to " + rate + " per hour" : "") });
        } else if ((m = e.title.match(/^(\w+) lunar eclipse$/)) && days <= 30 && e.detail.startsWith("Visible")) {
            rows.push({ date: e.date, kind: "eclipse", label: "Lunar eclipse", value: fmtDayShort(e.date, now, look) + "  ·  " + fmtTime(e.date, look) });
        } else if ((m = e.title.match(/^(\w+) solar eclipse$/)) && days <= 30) {
            rows.push({ date: e.date, kind: "eclipse", label: "Solar eclipse", value: fmtDayShort(e.date, now, look) + "  ·  " + fmtTime(e.date, look) });
        } else if (e.title.indexOf("supermoon") >= 0 && days <= 7) {
            rows.push({ date: e.date, kind: "moon", label: "Supermoon", value: fmtDayShort(e.date, now, look) });
        }
    }
    rows.sort((x, y) => x.date - y.date);
    result.rows = rows.slice(0, 4);
    result.cloudy = rows.length === 0 && hiddenByClouds > 0;
    return result;
}
