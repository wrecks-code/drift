.pragma library

// A place looked up by its name: Open-Meteo's geocoding, the service the weather comes from when MET
// Norway does not answer (kit/services/weather.js). Pure functions (tests/unit/region.test.mjs).

// The request for what was typed, "" for too little.
function url(name) {
    var n = String(name).trim();
    return n.length < 2 ? "" : "https://geocoding-api.open-meteo.com/v1/search?count=6&language=en&format=json&name=" + encodeURIComponent(n);
}

// The answer's places: [{ name, detail ("Bavaria, Germany"), latitude, longitude, elevation }], the
// numbers as the store keeps them (text). Throws on an answer that is none.
function parse(text) {
    var answer = JSON.parse(text);
    if (answer.error)
        throw new Error(answer.reason || "no answer");
    return (answer.results || []).filter(function (r) { return typeof r.latitude === "number" && typeof r.longitude === "number"; }).map(function (r) {
        return {
            name: r.name,
            detail: [r.admin1, r.country].filter(function (s) { return s && s !== r.name; }).join(", "),
            latitude: String(r.latitude), longitude: String(r.longitude),
            elevation: typeof r.elevation === "number" ? String(r.elevation) : ""
        };
    });
}

// The place as it is kept: "Munich, Bavaria, Germany (48.13743, 11.57549)".
function stored(place) {
    return place.name + (place.detail ? ", " + place.detail : "") + " (" + place.latitude + ", " + place.longitude + ")";
}
// Its name while the location in use is still that place's, else "" (other coordinates typed since).
function nameAt(kept, latitude, longitude) {
    var tail = " (" + latitude + ", " + longitude + ")";
    return kept.length > tail.length && kept.slice(-tail.length) === tail ? kept.slice(0, -tail.length) : "";
}
