// The demo weather for tests/showcase: a cache file as kit/services/Weather.qml writes it, made from
// a made-up Open-Meteo answer for today (mild, partly cloudy), so the bar shows weather offline.
// usage: node weather.mjs <lat> <lon>   (prints the JSON)
import { readFileSync } from "node:fs";
import vm from "node:vm";

const ctx = {};
const src = readFileSync(new URL("../../kit/services/weather.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "");
vm.runInNewContext(src + "\nthis.W = { fromOpenMeteo };", ctx);

const [lat, lon] = process.argv.slice(2).map(Number);
const day = n => new Date(Date.now() + n * 86400000).toISOString().slice(0, 10);
const hours = Array.from({ length: 48 }, (_, i) => {
    const t = new Date(Date.now() + i * 3600000);
    t.setMinutes(0, 0, 0);
    return t;
});
const local = t => new Date(t.getTime() - t.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
const answer = {
    current: { temperature_2m: 19.4, apparent_temperature: 18.6, weather_code: 2, is_day: 1, relative_humidity_2m: 58, wind_speed_10m: 12, surface_pressure: 1016 },
    hourly: {
        time: hours.map(local),
        temperature_2m: hours.map((t, i) => 17 + 4 * Math.sin((t.getHours() - 9) / 24 * 2 * Math.PI)),
        weather_code: hours.map((t, i) => [2, 1, 2, 3, 2, 0][i % 6]),
        relative_humidity_2m: hours.map(() => 60),
        wind_speed_10m: hours.map(() => 11),
        precipitation_probability: hours.map((t, i) => (i % 9) * 3),
        is_day: hours.map(t => t.getHours() >= 7 && t.getHours() < 19 ? 1 : 0)
    },
    daily: {
        time: [0, 1, 2, 3, 4, 5, 6].map(day),
        weather_code: [2, 1, 3, 61, 2, 0, 1],
        temperature_2m_min: [13, 12, 14, 13, 12, 11, 13],
        temperature_2m_max: [21, 22, 19, 17, 20, 23, 22],
        precipitation_probability_max: [10, 5, 30, 70, 20, 0, 5],
        sunrise: [0, 1, 2, 3, 4, 5, 6].map(n => day(n) + "T07:12"),
        sunset: [0, 1, 2, 3, 4, 5, 6].map(n => day(n) + "T18:41")
    }
};
const weather = ctx.W.fromOpenMeteo(answer);
weather.loading = false;
console.log(JSON.stringify({ fetched: Date.now(), coords: { lat, lon }, weather }));
