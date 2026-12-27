.pragma library
.import "kit/bar/duration.js" as Dur

// A setting's value in the words its own row uses, for the Changed page: "Never", "15 min",
// "3 widgets". "" for one that cannot be said in words: the page then says "Changed", never a key,
// a stored word or JSON.

// What the kit's own rows call their values.
var MONITORS = { focused: "Focused monitor", all: "All monitors" };
var SIZES = { small: "Small", normal: "Normal", large: "Large" };
var SHOW = { full: "Full", compact: "Compact", hover: "Expand on hover" };
// Rows whose value is what the user typed, or a name picked from a list of what is installed.
var TYPED = ["DriftText", "DriftFieldRow", "DriftFolderRow", "DriftNumberRow", "DriftTimeRow"];

// Card titles that are on every page and add nothing to a row's name (nav.js `cards`).
var PLAIN_CARDS = ["Behaviour", "Show on", "Look", "Advanced"];

// The setting's name: its row's, with the card's before it where the row's alone is one word that
// needs it ("Quiet hours: From", "CPU: Show") or stands twice on the page.
function label(key, rows) {
    var row = rows[key];
    if (!row || !row.label)
        return key === "display" ? "Show" : "A setting of this page";
    var twice = Object.keys(rows).some(function (k) { return k !== key && rows[k].label === row.label; });
    if (row.card === "" || row.card === row.label || PLAIN_CARDS.indexOf(row.card) >= 0 || (!twice && /\s/.test(row.label)))
        return row.label;
    return row.card + ": " + row.label;
}

function isList(v) {
    return v !== null && typeof v === "object" && typeof v.length === "number";
}

function count(n, one) {
    return n + " " + one + (n === 1 ? "" : "s");
}

// A number of minutes, seconds … as the pages write a span of time.
function time(n, key) {
    var m = /(Ms|Seconds|Minutes|Hours|Days)$/.exec(key);
    if (!m)
        return "";
    if (m[1] === "Days")
        return Dur.days(n);
    var ms = n * { Ms: 1, Seconds: 1000, Minutes: 60000, Hours: 3600000 }[m[1]];
    return ms < 1000 && ms % 100 ? ms + " ms" : Dur.spoken(ms);
}

// `v` as stored, `d` its default (it says the type), `row` what search.js `rows` found for the key,
// `declared` its part.json `settings` entry (`words`: what a value is called, "*" any other one).
function words(key, v, d, row, declared) {
    row = row || { type: "", unit: "", options: [] };
    declared = declared || {};
    if (v === undefined || v === null)
        v = d;
    var named = declared.words || {};
    if (!isList(v) && typeof v !== "object" && named[String(v)] !== undefined)
        return named[String(v)];
    if (isList(v) && v.length === 0)
        return named[""] !== undefined ? named[""] : "None";
    if (named["*"] !== undefined && String(v) !== "")
        return named["*"];
    if (/onitors?$/i.test(key) && MONITORS[v] !== undefined)
        return MONITORS[v];
    if (isList(v))
        return count(v.length, declared.count || "entry").replace(/entrys$/, "entries");
    if (v !== null && typeof v === "object")
        return "";
    for (var i = 0; i < row.options.length; i++)
        if (String(row.options[i].value) === String(v) && row.options[i].label)
            return row.options[i].label;
    // A choice of two whose labels only the page knows ("4 °C" or "4°").
    if (typeof d === "boolean" && /^Drift(Segments|Select|Tiles)$/.test(row.type))
        return "";
    if (typeof d === "boolean")
        return v === true || v === "true" ? "On" : "Off";
    if (key === "size" && SIZES[v])
        return SIZES[v];
    if (key === "display" && SHOW[v])
        return SHOW[v];
    if (typeof d === "number") {
        var n = Number(v);
        if (isNaN(n))
            return "";
        var unit = row.unit || (row.type === "DriftTitleWidthRow" ? "px" : "");
        return unit === "%" || (unit === "" && /Percent$/.test(key)) ? n + "%" : unit !== "" ? n + " " + unit : time(n, key) || String(n);
    }
    if (String(v) === "")
        return "Not set";
    return /^\d\d:\d\d$/.test(v) || declared.options === "computed" || TYPED.indexOf(row.type) >= 0 ? String(v) : "";
}
