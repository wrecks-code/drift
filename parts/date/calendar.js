.pragma library
.import "../../kit/bar/duration.js" as Dur

// The Date popout's month: six weeks of days, starting on the locale's first day of the week
// (1 = Monday … 7 = Sunday, as Qt's Locale.firstDayOfWeek; 0 counts as Sunday too).

// [{ days: [{ y, m (0-11), d, inMonth, date }] × 7 }] × 6 for `year`, `month` (0-11).
function weeks(year, month, firstDay) {
    const first = new Date(year, month, 1, 12);
    const start = (Number(firstDay) || 7) % 7; // JS: Sunday = 0
    const back = (first.getDay() - start + 7) % 7;
    const out = [];
    for (let w = 0; w < 6; w++) {
        const days = [];
        for (let i = 0; i < 7; i++) {
            const date = new Date(year, month, 1 - back + w * 7 + i, 12);
            days.push({ y: date.getFullYear(), m: date.getMonth(), d: date.getDate(), inMonth: date.getMonth() === month, date: date });
        }
        out.push({ days: days });
    }
    return out;
}

// The month `by` months from year/month: { year, month }.
function shift(year, month, by) {
    const t = year * 12 + month + by;
    return { year: Math.floor(t / 12), month: ((t % 12) + 12) % 12 };
}

function sameDay(a, b) {
    return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
}

// Whole days from a's day to b's day.
function daysBetween(a, b) {
    return Math.round((Date.UTC(b.getFullYear(), b.getMonth(), b.getDate()) - Date.UTC(a.getFullYear(), a.getMonth(), a.getDate())) / 86400000);
}

function away(days) {
    if (days === 0)
        return "today";
    if (Math.abs(days) === 1)
        return days > 0 ? "tomorrow" : "yesterday";
    return days > 0 ? "in " + Dur.days(days) : Dur.days(-days) + " ago";
}

function yearLeft(d) {
    const n = daysBetween(d, new Date(d.getFullYear(), 11, 31));
    if (n === 0)
        return "last day of " + d.getFullYear();
    return Dur.days(n) + " left in " + d.getFullYear();
}

// The year picker's twelve years, a fixed block around `year`.
function years(year) {
    const first = Math.floor(year / 12) * 12;
    return Array.from({ length: 12 }, (_, i) => first + i);
}
