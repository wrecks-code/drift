.pragma library
.import "lib/astronomy.js" as AstronomyLib
.import "lib/satellite.js" as SatelliteLib

var A = AstronomyLib.A;
var S = SatelliteLib.S;

var SYNODIC_DAYS = 29.530588853;
var MINUTE_MS = 60000;
var DAY_MS = 86400000;
var EARTH_RADIUS_KM = 6371;
var SUPERMOON_KM = 362000;

var PHASES = [
    { limit: 6.5, name: "New Moon", icon: "moon_new" },
    { limit: 83.5, name: "Waxing Crescent", icon: "moon_waxing_crescent" },
    { limit: 96.5, name: "First Quarter", icon: "moon_first_quarter" },
    { limit: 173.5, name: "Waxing Gibbous", icon: "moon_waxing_gibbous" },
    { limit: 186.5, name: "Full Moon", icon: "moon_full" },
    { limit: 263.5, name: "Waning Gibbous", icon: "moon_waning_gibbous" },
    { limit: 276.5, name: "Last Quarter", icon: "moon_last_quarter" },
    { limit: 353.5, name: "Waning Crescent", icon: "moon_waning_crescent" },
    { limit: 361, name: "New Moon", icon: "moon_new" }
];

var QUARTER_NAMES = ["New Moon", "First Quarter", "Full Moon", "Last Quarter"];

var FULL_MOON_NAMES = ["Wolf Moon", "Snow Moon", "Worm Moon", "Pink Moon", "Flower Moon", "Strawberry Moon", "Buck Moon", "Sturgeon Moon", "Corn Moon", "Hunter's Moon", "Beaver Moon", "Cold Moon"];

var METEOR_SHOWERS = [
    { name: "Quadrantids", month: 0, day: 3, rate: 110 },
    { name: "Lyrids", month: 3, day: 22, rate: 18 },
    { name: "Eta Aquariids", month: 4, day: 6, rate: 50 },
    { name: "Perseids", month: 7, day: 12, rate: 100 },
    { name: "Draconids", month: 9, day: 8, rate: 10 },
    { name: "Orionids", month: 9, day: 21, rate: 20 },
    { name: "Leonids", month: 10, day: 17, rate: 15 },
    { name: "Geminids", month: 11, day: 14, rate: 150 }
];

var cache = { key: "", sections: {} };

function dateOf(astroTime) {
    return astroTime ? astroTime.date : null;
}

function startOfDay(date) {
    var d = new Date(date.getTime());
    d.setHours(0, 0, 0, 0);
    return d;
}

function addDays(date, days) {
    return new Date(date.getTime() + days * DAY_MS);
}

function capitalize(text) {
    return text.charAt(0).toUpperCase() + text.slice(1);
}

function horizontal(body, date, obs) {
    var eq = A.Equator(body, date, obs, true, true);
    return A.Horizon(date, obs, eq.ra, eq.dec, "normal");
}

function sunCrossing(obs, direction, start, days, altitude) {
    return dateOf(A.SearchAltitude(A.Body.Sun, obs, direction, start, days, altitude));
}

function moonDistance(date) {
    return A.GeoMoon(date).Length() * A.KM_PER_AU;
}

function phaseInfo(angle) {
    for (var i = 0; i < PHASES.length; i++) {
        if (angle < PHASES[i].limit)
            return PHASES[i];
    }
    return PHASES[0];
}

function quickMoon(date) {
    var angle = A.MoonPhase(date);
    var fraction = A.Illumination(A.Body.Moon, date).phase_fraction;
    var info = phaseInfo(angle);
    return {
        angle: angle,
        fraction: fraction,
        percent: Math.round(fraction * 100),
        name: info.name,
        icon: info.icon
    };
}

// Harvest Moon = full moon nearest the September equinox, Hunter's Moon = the one after it.
function fullMoonName(date) {
    var equinox = A.Seasons(date.getFullYear()).sep_equinox.date;
    var harvest = dateOf(A.SearchMoonPhase(180, addDays(equinox, -SYNODIC_DAYS / 2), SYNODIC_DAYS + 1));
    if (harvest) {
        if (Math.abs(date - harvest) < 2 * DAY_MS)
            return "Harvest Moon";
        var hunters = dateOf(A.SearchMoonPhase(180, addDays(harvest, 2), SYNODIC_DAYS + 1));
        if (hunters && Math.abs(date - hunters) < 2 * DAY_MS)
            return "Hunter's Moon";
    }
    var previous = dateOf(A.SearchMoonPhase(180, addDays(date, -SYNODIC_DAYS - 3), SYNODIC_DAYS));
    if (previous && previous.getMonth() === date.getMonth() && previous.getFullYear() === date.getFullYear())
        return "Blue Moon";
    return FULL_MOON_NAMES[date.getMonth()];
}

function moonInfo(obs, now) {
    var quick = quickMoon(now);
    var mid = startOfDay(now);
    var hor = horizontal(A.Body.Moon, now, obs);
    var quarters = [];
    var mq = A.SearchMoonQuarter(now);
    for (var i = 0; i < 4; i++) {
        var entry = { quarter: mq.quarter, name: QUARTER_NAMES[mq.quarter], date: mq.time.date };
        if (mq.quarter === 2) {
            entry.fullName = fullMoonName(entry.date);
            entry.supermoon = moonDistance(entry.date) < SUPERMOON_KM;
        }
        quarters.push(entry);
        mq = A.NextMoonQuarter(mq);
    }
    return {
        angle: quick.angle,
        fraction: quick.fraction,
        percent: quick.percent,
        name: quick.name,
        icon: quick.icon,
        age: quick.angle / 360 * SYNODIC_DAYS,
        rise: dateOf(A.SearchRiseSet(A.Body.Moon, obs, +1, mid, 1)),
        set: dateOf(A.SearchRiseSet(A.Body.Moon, obs, -1, mid, 1)),
        distance: moonDistance(now),
        altitude: hor.altitude,
        azimuth: hor.azimuth,
        quarters: quarters
    };
}

function sunDay(obs, day) {
    var mid = startOfDay(day);
    var rise = dateOf(A.SearchRiseSet(A.Body.Sun, obs, +1, mid, 1));
    var set = dateOf(A.SearchRiseSet(A.Body.Sun, obs, -1, mid, 1));
    return { rise: rise, set: set, length: rise && set ? set - rise : null };
}

function sunInfo(obs, now) {
    var mid = startOfDay(now);
    var today = sunDay(obs, mid);
    var yesterday = sunDay(obs, addDays(mid, -1));
    var hor = horizontal(A.Body.Sun, now, obs);
    return {
        rise: today.rise,
        set: today.set,
        noon: A.SearchHourAngle(A.Body.Sun, obs, 0, mid, +1).time.date,
        dayLength: today.length,
        dayLengthDelta: today.length !== null && yesterday.length !== null ? today.length - yesterday.length : null,
        altitude: hor.altitude,
        azimuth: hor.azimuth,
        astroDawn: sunCrossing(obs, +1, mid, 1, -18),
        nauticalDawn: sunCrossing(obs, +1, mid, 1, -12),
        civilDawn: sunCrossing(obs, +1, mid, 1, -6),
        morningGoldenStart: sunCrossing(obs, +1, mid, 1, -4),
        morningGoldenEnd: sunCrossing(obs, +1, mid, 1, 6),
        eveningGoldenStart: sunCrossing(obs, -1, mid, 1, 6),
        eveningGoldenEnd: sunCrossing(obs, -1, mid, 1, -4),
        civilDusk: sunCrossing(obs, -1, mid, 1, -6),
        nauticalDusk: sunCrossing(obs, -1, mid, 1, -12),
        astroDusk: sunCrossing(obs, -1, mid, 1, -18)
    };
}

// "Tonight" = the current or next stretch with the sun below -6°.
function nightWindow(obs, now) {
    var sunAlt = horizontal(A.Body.Sun, now, obs).altitude;
    var start = sunAlt < -6 ? now : sunCrossing(obs, -1, now, 2, -6);
    if (!start)
        return null;
    var end = sunCrossing(obs, +1, start, 2, -6);
    if (!end)
        return null;
    return { start: start, end: end };
}

function planetsTonight(obs, night) {
    var result = [];
    if (!night)
        return result;
    var bodies = [A.Body.Mercury, A.Body.Venus, A.Body.Mars, A.Body.Jupiter, A.Body.Saturn];
    for (var i = 0; i < bodies.length; i++) {
        var body = bodies[i];
        var best = null, first = null, last = null;
        for (var t = night.start.getTime(); t <= night.end.getTime(); t += 10 * MINUTE_MS) {
            var d = new Date(t);
            var h = horizontal(body, d, obs);
            if (h.altitude < 10)
                continue;
            if (!first)
                first = d;
            last = d;
            if (!best || h.altitude > best.altitude)
                best = { altitude: h.altitude, azimuth: h.azimuth, date: d };
        }
        if (best && last - first >= 20 * MINUTE_MS) {
            result.push({
                name: body,
                magnitude: A.Illumination(body, best.date).mag,
                from: first,
                until: last,
                best: best
            });
        }
    }
    result.sort(function (a, b) {
        return a.magnitude - b.magnitude;
    });
    return result;
}

function parseTle(text) {
    var lines = String(text).split(/\r?\n/).map(function (l) {
        return l.trim();
    });
    for (var i = 0; i + 1 < lines.length; i++) {
        if (lines[i].indexOf("1 ") === 0 && lines[i + 1].indexOf("2 ") === 0)
            return { line1: lines[i], line2: lines[i + 1] };
    }
    return null;
}

// Cylindrical Earth shadow; TEME vs J2000 frame difference is negligible here.
function sunlit(position, date) {
    var sv = A.GeoVector(A.Body.Sun, date, true);
    var len = Math.sqrt(sv.x * sv.x + sv.y * sv.y + sv.z * sv.z);
    var along = (position.x * sv.x + position.y * sv.y + position.z * sv.z) / len;
    if (along > 0)
        return true;
    var r2 = position.x * position.x + position.y * position.y + position.z * position.z;
    return r2 - along * along > EARTH_RADIUS_KM * EARTH_RADIUS_KM;
}

function issPasses(obs, tle, now, hours) {
    if (!tle)
        return null;
    var rec = S.twoline2satrec(tle.line1, tle.line2);
    var ground = {
        latitude: S.degreesToRadians(obs.latitude),
        longitude: S.degreesToRadians(obs.longitude),
        height: obs.height / 1000
    };
    var passes = [];
    var current = null;
    var end = now.getTime() + hours * 3600000;
    for (var t = now.getTime(); t < end; t += 20000) {
        var d = new Date(t);
        var pv = S.propagate(rec, d);
        if (!pv || !pv.position)
            break;
        var look = S.ecfToLookAngles(ground, S.eciToEcf(pv.position, S.gstime(d)));
        var elevation = look.elevation * 180 / Math.PI;
        if (elevation >= 10) {
            var azimuth = look.azimuth * 180 / Math.PI;
            if (!current)
                current = { start: d, startAzimuth: azimuth, maxElevation: elevation, maxDate: d, visible: false };
            if (elevation > current.maxElevation) {
                current.maxElevation = elevation;
                current.maxDate = d;
            }
            current.end = d;
            current.endAzimuth = azimuth;
            if (!current.visible && horizontal(A.Body.Sun, d, obs).altitude < -6 && sunlit(pv.position, d))
                current.visible = true;
        } else if (current) {
            passes.push(current);
            current = null;
        }
    }
    if (current)
        passes.push(current);
    return passes.filter(function (p) {
        return p.visible;
    });
}

function upcomingEvents(obs, now, days) {
    var limit = now.getTime() + days * DAY_MS;
    var events = [];
    function add(date, title, detail, icon) {
        if (date && date.getTime() >= now.getTime() && date.getTime() <= limit)
            events.push({ date: date, title: title, detail: detail, icon: icon });
    }

    var year = now.getFullYear();
    for (var y = year; y <= year + 1; y++) {
        var seasons = A.Seasons(y);
        add(seasons.mar_equinox.date, "March equinox", "Day and night about equal", "wb_twilight");
        add(seasons.jun_solstice.date, "June solstice", "Longest day of the year", "wb_sunny");
        add(seasons.sep_equinox.date, "September equinox", "Day and night about equal", "wb_twilight");
        add(seasons.dec_solstice.date, "December solstice", "Shortest day of the year", "ac_unit");
        for (var m = 0; m < METEOR_SHOWERS.length; m++) {
            var shower = METEOR_SHOWERS[m];
            var peak = new Date(y, shower.month, shower.day, 23, 0, 0);
            var moonPct = Math.round(A.Illumination(A.Body.Moon, peak).phase_fraction * 100);
            add(peak, shower.name + " peak", "Up to ~" + shower.rate + " meteors/h, moon " + moonPct + "% lit", "auto_awesome");
        }
    }

    var lunar = A.SearchLunarEclipse(now);
    for (var i = 0; i < 3; i++) {
        var up = horizontal(A.Body.Moon, lunar.peak.date, obs).altitude > 0;
        add(lunar.peak.date, capitalize(lunar.kind) + " lunar eclipse", up ? "Visible from here" : "Moon below the horizon here", "dark_mode");
        lunar = A.NextLunarEclipse(lunar.peak);
    }

    var solar = A.SearchLocalSolarEclipse(now, obs);
    for (var j = 0; j < 2; j++) {
        var covered = typeof solar.obscuration === "number" ? Math.round(solar.obscuration * 100) + "% of the sun covered" : "Visible from here";
        add(solar.peak.time.date, capitalize(solar.kind) + " solar eclipse", covered, "brightness_6");
        solar = A.NextLocalSolarEclipse(solar.peak.time, obs);
    }

    [A.Body.Mars, A.Body.Jupiter, A.Body.Saturn].forEach(function (body) {
        add(dateOf(A.SearchRelativeLongitude(body, 0, now)), body + " at opposition", "Biggest and brightest, up all night", "brightness_1");
    });

    [A.Body.Mercury, A.Body.Venus].forEach(function (body) {
        var e = A.SearchMaxElongation(body, now);
        add(e.time.date, body + " at greatest elongation", "Best " + e.visibility + " view, " + Math.round(e.elongation) + "° from the sun", "brightness_2");
    });

    var apsis = A.SearchPlanetApsis(A.Body.Earth, now);
    for (var k = 0; k < 2; k++) {
        add(apsis.time.date, apsis.kind === 0 ? "Earth at perihelion" : "Earth at aphelion", (apsis.dist_au * A.KM_PER_AU / 1e6).toFixed(1) + " million km from the sun", "public");
        apsis = A.NextPlanetApsis(A.Body.Earth, apsis);
    }

    var full = dateOf(A.SearchMoonPhase(180, now, 31));
    while (full && full.getTime() <= limit) {
        var name = fullMoonName(full);
        var distance = moonDistance(full);
        var supermoon = distance < SUPERMOON_KM;
        if (supermoon || name === "Blue Moon" || name === "Harvest Moon" || name === "Hunter's Moon")
            add(full, name + (supermoon ? " (supermoon)" : ""), Math.round(distance).toLocaleString() + " km away", "nightlight");
        full = dateOf(A.SearchMoonPhase(180, addDays(full, 1), 31));
    }

    events.sort(function (a, b) {
        return a.date - b.date;
    });
    return events;
}

// Shared across all bar instances (.pragma library), so multiple monitors don't recompute.
function cached(name, maxAgeMs, now, extraKey, compute, isStale) {
    var entry = cache.sections[name];
    var age = entry ? now.getTime() - entry.at : Infinity;
    if (entry && entry.extraKey === extraKey && age >= 0 && age < maxAgeMs && !(isStale && isStale(entry.value)))
        return entry.value;
    var value = compute();
    cache.sections[name] = { at: now.getTime(), extraKey: extraKey, value: value };
    return value;
}

function compute(lat, lon, elevation, now, tle) {
    var key = lat.toFixed(4) + "," + lon.toFixed(4) + "," + elevation;
    if (cache.key !== key)
        cache = { key: key, sections: {} };
    var obs = new A.Observer(lat, lon, elevation);
    var dayKey = startOfDay(now).getTime();

    var night = cached("night", 30 * MINUTE_MS, now, "", function () {
        return nightWindow(obs, now);
    }, function (value) {
        return value && value.end < now;
    });

    return {
        computedAt: now,
        sun: cached("sun", 10 * MINUTE_MS, now, dayKey, function () {
            return sunInfo(obs, now);
        }),
        moon: cached("moon", 2 * MINUTE_MS, now, "", function () {
            return moonInfo(obs, now);
        }),
        night: night,
        planets: cached("planets", 30 * MINUTE_MS, now, night ? night.start.getTime() : 0, function () {
            return planetsTonight(obs, night);
        }),
        iss: cached("iss", 30 * MINUTE_MS, now, tle ? tle.line1 : "", function () {
            return issPasses(obs, tle, now, 48);
        }),
        events: cached("events", 6 * 60 * MINUTE_MS, now, dayKey, function () {
            return upcomingEvents(obs, now, 400);
        })
    };
}
