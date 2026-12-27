// kit/bar/clock.js (and dates.js, below) for the node tests of files that `.import` it (QML resolves the import; here the
// test strips the line and hands this in as `Clock`).
import { readFileSync } from "node:fs";
import vm from "node:vm";

// kit/bar/duration.js, for the files that import it as Dur.
export function loadDuration() {
    const ctx = {};
    vm.runInNewContext(readFileSync(new URL("../../kit/bar/duration.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.Dur = { short, duration, nudge, days, spoken, ago, until };", ctx);
    return ctx.Dur;
}

export function loadClock() {
    const ctx = {};
    vm.runInNewContext(readFileSync(new URL("../../kit/bar/clock.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.Clock = { CHOICES, format, time, range };", ctx);
    return ctx.Clock;
}

// Two Qt locales as kit/bar/dates.js reads them (dateFormat, dayName, monthName; 0 = long, 1 = short),
// with the names Qt 6 has for them.
function fakeLocale(long, short, days, shortDays, months, shortMonths) {
    return {
        dateFormat: type => (type === 0 ? long : short),
        dayName: (i, type) => (type === 0 ? days : shortDays)[i],
        monthName: (i, type) => (type === 0 ? months : shortMonths)[i]
    };
}
export const enGB = fakeLocale("dddd" + ", d MMMM yyyy", "dd/MM/yyyy",
    ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"], ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"],
    ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"],
    ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]);
export const deDE = fakeLocale("dddd" + ", d. MMMM yyyy", "dd.MM.yy",
    ["Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag"], ["So.", "Mo.", "Di.", "Mi.", "Do.", "Fr.", "Sa."],
    ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"],
    ["Jan.", "Feb.", "März", "Apr.", "Mai", "Juni", "Juli", "Aug.", "Sept.", "Okt.", "Nov.", "Dez."]);
export const enUS = fakeLocale("dddd, MMMM d, yyyy", "M/d/yy", ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"], ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"],
    ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"],
    ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]);

// kit/bar/dates.js the same way; `system` is what Qt.locale() returns (a look without a locale).
export function loadDates(system = enGB) {
    const ctx = { Qt: { locale: () => system } };
    vm.runInNewContext(readFileSync(new URL("../../kit/bar/dates.js", import.meta.url), "utf8").replace(/^\.pragma library\s*$/m, "") + "\nthis.Dates = { STYLES, pattern, text };", ctx);
    return ctx.Dates;
}
