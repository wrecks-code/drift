.pragma library

// drift · Notifications: quiet hours, do not disturb on a schedule. `mode` "off", "daily" or
// "weekdays" (Monday to Friday, counted by the day the hours start), `from` and `to` "HH:MM" on the
// 24-hour clock; `to` before `from` runs past midnight. Times are ms since the epoch, local time.

function minutesOf(text) {
    const m = /^(\d{1,2}):(\d{2})$/.exec(String(text || "").trim());
    if (!m || Number(m[1]) > 23 || Number(m[2]) > 59)
        return -1;
    return Number(m[1]) * 60 + Number(m[2]);
}

// The quiet span that holds `now`: { start, end } in ms, or null.
function span(now, mode, from, to) {
    const a = minutesOf(from), b = minutesOf(to);
    if (mode !== "daily" && mode !== "weekdays" || a < 0 || b < 0 || a === b)
        return null;
    const d = new Date(now);
    // The span may have started today or, past midnight, yesterday.
    for (const back of [0, 1]) {
        const day = new Date(d.getFullYear(), d.getMonth(), d.getDate() - back);
        if (mode === "weekdays" && (day.getDay() === 0 || day.getDay() === 6))
            continue;
        const start = new Date(day.getFullYear(), day.getMonth(), day.getDate(), Math.floor(a / 60), a % 60).getTime();
        const end = new Date(day.getFullYear(), day.getMonth(), day.getDate() + (b < a ? 1 : 0), Math.floor(b / 60), b % 60).getTime();
        if (now >= start && now < end)
            return { start: start, end: end };
    }
    return null;
}
