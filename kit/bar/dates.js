.pragma library

// The one way Drift writes a date, next to kit/bar/clock.js for the time of day. Every place
// that shows a day (the Date pill and popout, the agenda, the notification list, the sky rows) names
// a style here instead of a pattern of its own, so the same day reads the same everywhere and follows
// Settings → Region & Location → Language of dates. Host-free: tests/unit/dates.test.mjs.
//
//   look   anything with `locale` (a Qt Locale; none: Qt.locale()): a bar widget's `look`,
//          `Ui.barLook` on a settings page, `DriftSettings.timeLook` everywhere else.
//   date   a Date, ms since the epoch or an ISO text.
//
//   text(date, style, look)   the date in a style of STYLES; anything else is a Qt date pattern
//                             (d dd ddd dddd, M MM MMM MMMM, yy yyyy, 'quoted text'), as the Date
//                             widget's own format.
//   pattern(style, look)      the Qt pattern a style stands for in that locale.
//
// The shape comes from the locale's own long and short date formats: a day with a dot
// ("11. Dezember"), the month first ("December 11"), the separator of numeric dates.
//
//   style         English (en_GB)          German                    English (en_US)
//   day           11 Dec                   11. Dez.                  Dec 11
//   dayLong       11 December              11. Dezember              December 11
//   dayYear       11 December 2026         11. Dezember 2026         December 11, 2026
//   short         Fri 11 Dec               Fr. 11. Dez.              Fri Dec 11
//   shortYear     Fri 11 Dec 2026          Fr. 11. Dez. 2026         Fri Dec 11, 2026
//   long          Friday, 11 December      Freitag, 11. Dezember     Friday, December 11
//   weekday       Fri                      Fr.                       Fri
//   weekdayLong   Friday                   Freitag                   Friday
//   month         December 2026            Dezember 2026             December 2026
//   numeric       11/12                    11.12.                    12/11
//   numericYear   11/12/2026               11.12.2026                12/11/2026
//   weekdayNumeric Fri 11/12               Fr. 11.12.                Fri 12/11
//   iso           2026-12-11               2026-12-11                2026-12-11

var STYLES = ["day", "dayLong", "dayYear", "short", "shortYear", "long", "weekday", "weekdayLong", "month", "numeric", "numericYear", "weekdayNumeric", "iso"];

function _locale(look) {
    return look && look.locale ? look.locale : Qt.locale();
}

function _date(date) {
    return typeof date === "number" || typeof date === "string" ? new Date(date) : date;
}

// How the locale writes a date: a dot after the day, the month before the day, the numeric separator.
function _shape(loc) {
    var long = loc && loc.dateFormat ? String(loc.dateFormat(0)) : "";
    var short = loc && loc.dateFormat ? String(loc.dateFormat(1)) : "";
    var bare = long.replace(/d{3,4}/g, "");
    var m = bare.indexOf("M"), d = bare.indexOf("d");
    var sep = (short.replace(/[dMy]/g, "").charAt(0)) || "/";
    return {
        dot: /(^|[^d])d\.\s/.test(bare),
        monthFirst: m >= 0 && d >= 0 && m < d,
        sep: sep === "." || sep === "/" || sep === "-" ? sep : "/"
    };
}

function pattern(style, look) {
    var s = _shape(_locale(look));
    var day = s.dot ? "d." : "d";
    function dm(month) {
        return s.monthFirst ? month + " d" : day + " " + month;
    }
    function withYear(text) {
        return text + (s.monthFirst ? ", " : " ") + "yyyy";
    }
    var num = s.monthFirst ? "MM" + s.sep + "dd" : "dd" + s.sep + "MM";
    switch (style) {
    case "day": return dm("MMM");
    case "dayLong": return dm("MMMM");
    case "dayYear": return withYear(dm("MMMM"));
    case "short": return "ddd " + dm("MMM");
    case "shortYear": return withYear("ddd " + dm("MMM"));
    case "long": return "dddd, " + dm("MMMM");
    case "weekday": return "ddd";
    case "weekdayLong": return "dddd";
    case "month": return "MMMM yyyy";
    case "numeric": return s.sep === "." ? num + "." : num;
    case "numericYear": return num + s.sep + "yyyy";
    case "weekdayNumeric": return "ddd " + (s.sep === "." ? num + "." : num);
    case "iso": return "yyyy-MM-dd";
    }
    return "";
}

function _pad(n) {
    return (n < 10 ? "0" : "") + n;
}

// A Qt date pattern, written with the locale's names (QML Locale: day 0 = Sunday, month 0 = January;
// 0 = long names, 1 = short ones).
function _format(d, fmt, loc) {
    return String(fmt).replace(/'([^']*)'|d{1,4}|M{1,4}|yyyy|yy/g, function (tok, quoted) {
        if (quoted !== undefined)
            return quoted === "" ? "'" : quoted;
        switch (tok) {
        case "d": return String(d.getDate());
        case "dd": return _pad(d.getDate());
        case "ddd": return loc.dayName(d.getDay(), 1);
        case "dddd": return loc.dayName(d.getDay(), 0);
        case "M": return String(d.getMonth() + 1);
        case "MM": return _pad(d.getMonth() + 1);
        case "MMM": return loc.monthName(d.getMonth(), 1);
        case "MMMM": return loc.monthName(d.getMonth(), 0);
        case "yy": return _pad(d.getFullYear() % 100);
        case "yyyy": return String(d.getFullYear());
        }
        return tok;
    });
}

function text(date, style, look) {
    var loc = _locale(look);
    var fmt = STYLES.indexOf(style) >= 0 ? pattern(style, look) : style;
    return _format(_date(date), fmt || pattern("short", look), loc);
}
