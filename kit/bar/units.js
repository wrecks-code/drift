.pragma library

// The one style for numbers with a unit. Every widget, popout and settings page that shows a
// size, a percentage or a rate goes through here, so "78%" and "7.8 GB" read the same everywhere.
//   percent:  no space before the sign, a whole number ("78%"), in a pill, a popout and a settings
//             page alike: no decimal anywhere, so a popout never shows more than its pill.
//   bytes:    decimal (1 GB = 1e9 bytes, like the disks and the file manager), one decimal below
//             10, none from 10 up, a space before the unit ("7.8 GB"). `short` drops the space and
//             the "B" for a narrow pill ("7.8G").
//   rate:     the number in Mbit/s or MB/s with one decimal below 10 ("2.4 Mbit/s", "12 MB/s").
//   wind:     from km/h, a whole number ("12 km/h", "7 mph", "3 m/s").

function percent(value) {
    return Math.round(Number(value) || 0) + "%";
}

function _scaled(bytes, short) {
    const b = Math.max(0, Number(bytes) || 0);
    const steps = [["T", 1e12], ["G", 1e9], ["M", 1e6], ["k", 1e3]];
    for (const [name, size] of steps) {
        if (b >= size) {
            const v = b / size;
            const text = v >= 10 || name === "M" || name === "k" ? Math.round(v).toString() : v.toFixed(1);
            return short ? text + name : text + " " + name + "B";
        }
    }
    return short ? Math.round(b) + "B" : Math.round(b) + " B";
}

function bytes(n) {
    return _scaled(n, false);
}

function short(n) {
    return _scaled(n, true);
}

// A number of Mbit/s (or MB/s when `inBytes`), as the bar shows it: one decimal below 10.
function number(mbit, inBytes) {
    const v = inBytes ? mbit / 8 : mbit;
    return v < 10 ? v.toFixed(1) : Math.round(v).toString();
}

function rate(mbit, inBytes) {
    return number(mbit, inBytes) + (inBytes ? " MB/s" : " Mbit/s");
}

// `unit` as Region & Location stores it (windUnit): "kmh", "mph", "ms", or "temperature": mph beside
// °F, km/h beside °C.
function wind(kmh, unit, fahrenheit) {
    const v = Number(kmh) || 0;
    if (unit === "ms")
        return Math.round(v / 3.6) + " m/s";
    if (unit === "mph" || (unit !== "kmh" && fahrenheit))
        return Math.round(v * 0.621371) + " mph";
    return Math.round(v) + " km/h";
}

// The "…" of a pending state: no space before it ("Checking…").
function pending(text) {
    return String(text).replace(/\s*(\.{3}|…)$/, "") + "…";
}
