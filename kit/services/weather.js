.pragma library

// Weather from MET Norway (first) or Open-Meteo (fallback), turned into one shape every widget
// reads (Modelled on DankMaterialShell (MIT)'s WeatherService):
// { available, source, temp, tempF, feelsLike, feelsLikeF, wCode (WMO), isDay, humidity, wind
// (km/h), pressure, rawSunrise, rawSunset, forecast: [day], hourlyForecast: [hour] }.
// Times are local ISO strings without offset ("2026-12-05T14:00"), as Open-Meteo gives them.

function toF(c) {
    return c * 9 / 5 + 32;
}

function roundOrNull(v) {
    return typeof v === "number" && isFinite(v) ? Math.round(v) : null;
}

function pad(n) {
    return (n < 10 ? "0" : "") + n;
}

function localIso(d) {
    return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()) + "T" + pad(d.getHours()) + ":" + pad(d.getMinutes());
}

// 4 decimals is what MET's terms ask for (and all either provider can use).
function coord(v) {
    return Math.round(Number(v) * 1e4) / 1e4;
}

function metNoUrl(lat, lon) {
    return "https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=" + coord(lat) + "&lon=" + coord(lon);
}

function openMeteoUrl(lat, lon) {
    return "https://api.open-meteo.com/v1/forecast?latitude=" + coord(lat) + "&longitude=" + coord(lon)
        + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,weather_code,is_day,wind_speed_10m,surface_pressure"
        + "&hourly=temperature_2m,apparent_temperature,weather_code,relative_humidity_2m,wind_speed_10m,precipitation_probability,is_day"
        + "&daily=weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_probability_max"
        + "&timezone=auto&forecast_days=7";
}

// Sun altitude in degrees (low-precision solar position, ±0.1° — plenty for day/night).
function sunAltitude(date, lat, lon) {
    const rad = Math.PI / 180;
    const d = date.getTime() / 86400000 - 10957.5;
    const g = (357.529 + 0.98560028 * d) * rad;
    const q = 280.459 + 0.98564736 * d;
    const L = (q + 1.915 * Math.sin(g) + 0.020 * Math.sin(2 * g)) * rad;
    const e = (23.439 - 0.00000036 * d) * rad;
    const ra = Math.atan2(Math.cos(e) * Math.sin(L), Math.cos(L));
    const dec = Math.asin(Math.sin(e) * Math.sin(L));
    const gmst = 280.46061837 + 360.98564736629 * d;
    const ha = (gmst + lon) * rad - ra;
    return Math.asin(Math.sin(lat * rad) * Math.sin(dec) + Math.cos(lat * rad) * Math.cos(dec) * Math.cos(ha)) / rad;
}

const HORIZON = -0.833;

function isDayAt(date, lat, lon, altitude) {
    return sunAltitude(date, lat, lon) > (altitude === undefined ? HORIZON : altitude);
}

// Sunrise and sunset on the local calendar day of `date` (Date objects, null in polar day/night).
// `altitude`: the sun's height that counts, the horizon by default; -6 gives civil dawn and dusk
// (drift · Night Light's fade).
function sunTimes(date, lat, lon, altitude) {
    const start = new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
    const out = { rise: null, set: null };
    const step = 10 * 60000;
    let prev = isDayAt(new Date(start), lat, lon, altitude);
    for (let t = start + step; t <= start + 86400000; t += step) {
        const cur = isDayAt(new Date(t), lat, lon, altitude);
        if (cur !== prev) {
            let lo = t - step, hi = t;
            while (hi - lo > 30000) {
                const mid = (lo + hi) / 2;
                if (isDayAt(new Date(mid), lat, lon, altitude) === prev)
                    lo = mid;
                else
                    hi = mid;
            }
            out[cur ? "rise" : "set"] = new Date(Math.round(hi / 60000) * 60000);
        }
        prev = cur;
    }
    return out;
}

// MET Norway symbol_code → WMO weather code (what Open-Meteo and the widgets use).
function wmoFromSymbol(symbol) {
    const s = String(symbol || "").replace(/_(day|night|polartwilight)$/, "");
    if (!s)
        return 0;
    if (s.indexOf("thunder") !== -1)
        return s.indexOf("heavy") === 0 ? 99 : 95;
    if (s === "clearsky")
        return 0;
    if (s === "fair")
        return 1;
    if (s === "partlycloudy")
        return 2;
    if (s === "cloudy")
        return 3;
    if (s === "fog")
        return 45;
    const light = /^lights?/.test(s), heavy = s.indexOf("heavy") === 0, showers = s.indexOf("showers") !== -1;
    if (s.indexOf("sleet") !== -1)
        return light ? 66 : 67;
    if (s.indexOf("snow") !== -1) {
        if (showers)
            return heavy ? 86 : 85;
        return light ? 71 : (heavy ? 75 : 73);
    }
    if (s.indexOf("rain") !== -1) {
        if (showers)
            return light ? 80 : (heavy ? 82 : 81);
        return light ? 61 : (heavy ? 65 : 63);
    }
    return 3;
}

// Apparent temperature (Australian BoM formula, the one Open-Meteo uses); wind in m/s.
function apparent(tempC, humidity, windMs) {
    if (!isFinite(tempC))
        return tempC;
    const rh = isFinite(humidity) ? humidity : 50;
    const ws = isFinite(windMs) ? windMs : 0;
    const e = rh / 100 * 6.105 * Math.exp(17.27 * tempC / (237.7 + tempC));
    return tempC + 0.33 * e - 0.70 * ws - 4.00;
}

function hourEntry(rawTime, tempC, feelsC, code, humidity, windKmh, precip, isDay) {
    return {
        rawTime: rawTime,
        temp: Math.round(tempC),
        tempF: Math.round(toF(tempC)),
        feelsLike: Math.round(feelsC),
        feelsLikeF: Math.round(toF(feelsC)),
        wCode: code,
        humidity: roundOrNull(humidity),
        wind: roundOrNull(windKmh),
        precipitationProbability: roundOrNull(precip),
        isDay: isDay
    };
}

function fromMetNo(data, lat, lon, now) {
    const series = data && data.properties && data.properties.timeseries;
    if (!series || !series.length)
        throw new Error("MET Norway: no timeseries");
    const at = now || new Date();
    const hours = [];
    const days = {};
    let current = series[0];
    for (const e of series) {
        const t = new Date(e.time);
        if (t.getTime() <= at.getTime())
            current = e;
        const det = (e.data && e.data.instant && e.data.instant.details) || {};
        if (!isFinite(det.air_temperature))
            continue;
        const next = e.data.next_1_hours || e.data.next_6_hours || e.data.next_12_hours;
        const code = wmoFromSymbol(next && next.summary && next.summary.symbol_code);
        const raw = localIso(t);
        hours.push(hourEntry(raw, det.air_temperature, apparent(det.air_temperature, det.relative_humidity, det.wind_speed), code, det.relative_humidity, det.wind_speed * 3.6, null, isDayAt(t, lat, lon)));
        const day = raw.slice(0, 10);
        const d = days[day] || (days[day] = { min: Infinity, max: -Infinity, code: 0, date: t });
        d.min = Math.min(d.min, det.air_temperature);
        d.max = Math.max(d.max, det.air_temperature);
        d.code = Math.max(d.code, code);
    }
    const forecast = Object.keys(days).sort().map(k => {
        const d = days[k];
        const sun = sunTimes(d.date, lat, lon);
        return {
            rawDate: k,
            wCode: d.code,
            tempMin: Math.round(d.min),
            tempMax: Math.round(d.max),
            tempMinF: Math.round(toF(d.min)),
            tempMaxF: Math.round(toF(d.max)),
            precipitationProbability: null,
            rawSunrise: sun.rise ? localIso(sun.rise) : "",
            rawSunset: sun.set ? localIso(sun.set) : ""
        };
    });
    const det = current.data.instant.details;
    const next = current.data.next_1_hours || current.data.next_6_hours || current.data.next_12_hours;
    const feels = apparent(det.air_temperature, det.relative_humidity, det.wind_speed);
    return {
        available: true,
        source: "metno",
        temp: Math.round(det.air_temperature),
        tempF: Math.round(toF(det.air_temperature)),
        feelsLike: Math.round(feels),
        feelsLikeF: Math.round(toF(feels)),
        wCode: wmoFromSymbol(next && next.summary && next.summary.symbol_code),
        isDay: isDayAt(at, lat, lon),
        humidity: roundOrNull(det.relative_humidity),
        wind: roundOrNull(det.wind_speed * 3.6),
        pressure: roundOrNull(det.air_pressure_at_sea_level),
        rawSunrise: forecast.length ? forecast[0].rawSunrise : "",
        rawSunset: forecast.length ? forecast[0].rawSunset : "",
        forecast: forecast,
        hourlyForecast: hours
    };
}

// Open-Meteo's answer in that shape, without display formatting.
function fromOpenMeteo(data) {
    if (!data || !data.current || !data.daily || !data.hourly)
        throw new Error("Open-Meteo: required fields missing");
    const h = data.hourly, d = data.daily, c = data.current;
    const hours = [];
    for (let i = 0; i < (h.time || []).length; i++) {
        const t = h.temperature_2m[i] || 0;
        hours.push(hourEntry(h.time[i], t, h.apparent_temperature ? (h.apparent_temperature[i] || t) : t, (h.weather_code || [])[i] || 0, (h.relative_humidity_2m || [])[i], (h.wind_speed_10m || [])[i], (h.precipitation_probability || [])[i], h.is_day ? !!h.is_day[i] : true));
    }
    const forecast = [];
    for (let i = 0; i < (d.time || []).length; i++) {
        const lo = (d.temperature_2m_min || [])[i] || 0, hi = (d.temperature_2m_max || [])[i] || 0;
        forecast.push({
            rawDate: d.time[i],
            wCode: (d.weather_code || [])[i] || 0,
            tempMin: Math.round(lo),
            tempMax: Math.round(hi),
            tempMinF: Math.round(toF(lo)),
            tempMaxF: Math.round(toF(hi)),
            precipitationProbability: roundOrNull((d.precipitation_probability_max || [])[i]),
            rawSunrise: (d.sunrise || [])[i] || "",
            rawSunset: (d.sunset || [])[i] || ""
        });
    }
    const t = c.temperature_2m || 0;
    const feels = c.apparent_temperature || t;
    return {
        available: true,
        source: "openmeteo",
        temp: Math.round(t),
        tempF: Math.round(toF(t)),
        feelsLike: Math.round(feels),
        feelsLikeF: Math.round(toF(feels)),
        wCode: c.weather_code || 0,
        isDay: !!c.is_day,
        humidity: roundOrNull(c.relative_humidity_2m),
        wind: roundOrNull(c.wind_speed_10m),
        pressure: roundOrNull(c.surface_pressure),
        rawSunrise: forecast.length ? forecast[0].rawSunrise : "",
        rawSunset: forecast.length ? forecast[0].rawSunset : "",
        forecast: forecast,
        hourlyForecast: hours
    };
}

// "52.52,13.4" (a location as text) → { lat, lon } or null.
function parseCoords(text) {
    const p = String(text || "").split(",").map(s => parseFloat(s));
    return p.length === 2 && isFinite(p[0]) && isFinite(p[1]) && Math.abs(p[0]) <= 90 && Math.abs(p[1]) <= 180 ? { lat: p[0], lon: p[1] } : null;
}
