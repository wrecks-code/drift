.pragma library
.import "../../kit/bar/duration.js" as Dur
.import "../../kit/bar/clock.js" as Clock

// drift · Work Time's logic, host-free (tests/unit/worktime.test.mjs).
//
// The work file: JSON, written by the machine's own time tracking (Settings → Work Time → Files),
// only read. The first four fields are needed; without one of the others the popout row it feeds
// is left out or derived as said below. Example (in at 08:12, out 11:45, in again 12:16, now 14:45):
//   {"day": "2026-12-09", "hours": 6.03, "at": 1796823900, "checked_in": true,
//    "since": 1796800320, "break_minutes": 31, "last_in": 1796814960}
//   day            "yyyy-MM-dd" the file is about; any other day hides the widget
//   hours          hours worked today as of `at`; while checked in the widget counts on from `at`
//   at             unix s the file was written (the writer may rewrite it at every poll), never a
//                  check-in time; older than STALE_MIN: "Not updated since …"
//   checked_in     true while the user is checked in
//   since          unix s of today's first check-in: "Worked today 6h2m since 08:12"
//   break_minutes  break taken today in minutes: the gaps between a check-out and the next
//                  check-in today, each counted only if it is 15 min or more (the law counts no
//                  shorter one); 0 = none yet. "Break 31m taken"; with it the break is due by the
//                  30 / 45 min rule below
//   last_in        unix s the current stretch of work began: the check-in after the last counted
//                  break, else today's first check-in. With it the break is also due 6 h after it
// The pause file: the unix s the break ends, there only during a break.
//
// The break (German working-time rules): 30 min are due before more than 6 h of work, 45 min
// before more than 9 h, and no stretch of work runs longer than 6 h without one. While checked in,
// the break is due at the first of: the work time reaching 6 h (9 h once 30 min are taken), and
// `last_in` + 6 h. Without `break_minutes` the widget assumes no break yet today, but only below
// 6 h worked and only if it saw no break today (the pause file): the day so far is then one
// stretch, and the break is due when 6 h are worked, never later than the real due time. From
// 6 h on, or after a break it saw, it cannot tell, and the break row stays out.

var BREAK_SOON_MIN = 30;   // the pill warns this long before the break is due
var STALE_MIN = 10;        // the writer polls every minute; this much silence means it stopped
var STRETCH = 6 * 3600;    // the longest stretch of work without a break, and the first limit

// "~/x" -> "<home>/x".
function path(p, home) {
    var s = String(p ?? "").trim();
    return s.indexOf("~/") === 0 ? home + s.slice(1) : s;
}

function num(x) {
    return x !== null && x !== undefined && x !== "" && isFinite(Number(x)) ? Number(x) : null;
}

// work: the work file's JSON; pauseUntil: unix s the break ends (0: none); breakSeen: the widget
// saw a break today (it remembers the pause file).
// -> { shown, state, icon, overtime, ms, attention, hasWork, checkedIn, workedMs, targetMs, breakMs,
//      pauseUntil, endSec, sinceSec, breakMinutes, due, atSec, stale }
//    state "break" (cup, break left), "running" (timer, time left), "over" (more_time, overtime),
//    "out" (checked out: clock, the number stands). `ms` is the time left or the overtime (the break
//    left in a break); `endSec` when the target is reached at this rate (0 while checked out);
//    `due` unix s the break is due (0: not known, or not before the day's end); `attention` the
//    pill warns: overtime, or the break due within BREAK_SOON_MIN (then the icon is the cup).
function view(work, pauseUntil, nowSec, targetHours, today, breakSeen) {
    var target = targetHours * 3600;
    var hasWork = !!work && work.day === today;
    var onBreak = pauseUntil > nowSec;
    var running = hasWork && work.checked_in === true;
    var at = hasWork ? num(work.at) || nowSec : 0;
    var worked = hasWork ? (num(work.hours) || 0) * 3600 + (running ? Math.max(0, nowSec - at) : 0) : 0;
    var over = hasWork && worked >= target;
    var bm = hasWork && num(work.break_minutes) !== null && num(work.break_minutes) >= 0 ? num(work.break_minutes) : null;
    var lastIn = hasWork && num(work.last_in) > 0 ? num(work.last_in) : 0;
    var endSec = running ? nowSec + target - worked : onBreak && hasWork ? pauseUntil + target - worked : 0;

    var due = 0;
    if (running) {
        var limit = bm === null ? (breakSeen || worked >= STRETCH ? 0 : STRETCH) : bm < 30 ? STRETCH : bm < 45 ? 9 * 3600 : 0;
        var at1 = limit > 0 ? nowSec + limit - worked : Infinity;
        var at2 = lastIn > 0 ? lastIn + STRETCH : Infinity;
        due = Math.min(at1, at2);
        // A break due only after the target is reached is no concern today, until overtime.
        if (due === Infinity || (!over && due > endSec))
            due = 0;
    }
    var breakSoon = due > 0 && due - nowSec <= BREAK_SOON_MIN * 60;

    var base = {
        hasWork: hasWork,
        checkedIn: running,
        workedMs: worked * 1000,
        targetMs: target * 1000,
        breakMs: onBreak ? (pauseUntil - nowSec) * 1000 : 0,
        pauseUntil: onBreak ? pauseUntil : 0,
        endSec: endSec,
        sinceSec: hasWork && num(work.since) > 0 ? num(work.since) : 0,
        breakMinutes: bm,
        due: due,
        atSec: at,
        stale: hasWork && nowSec - at > STALE_MIN * 60
    };
    if (onBreak)
        return Object.assign(base, { shown: true, state: "break", icon: "coffee", overtime: false, ms: base.breakMs, attention: false });
    if (!hasWork)
        return Object.assign(base, { shown: false, state: "out", icon: "schedule", overtime: false, ms: 0, attention: false });
    return Object.assign(base, {
        shown: true,
        state: running ? (over ? "over" : "running") : "out",
        icon: breakSoon ? "coffee" : over ? "more_time" : running ? "timer" : "schedule",
        overtime: over,
        ms: Math.abs(target - worked) * 1000,
        attention: running && (over || breakSoon)
    });
}

// Unix s as a local time of day: "08:12" (or "8:12 AM": the time format in `look`, kit/bar/clock.js).
function hm(sec, look) {
    return Clock.time(sec * 1000, look);
}

// A tone as a PopoutText role: quiet stays quiet, attention is set in bold (title).
function role(tone) {
    return tone === "quiet" ? "quiet" : tone === "attention" ? "title" : "body";
}

// The popout, top to bottom by importance: the headline { text, note, tone } (time left or
// overtime, and when the day ends at this rate), then the rows { key, label, value, tone } that have
// something to say:
//   break   "by 14:05 · in 40m" (attention within BREAK_SOON_MIN), "overdue since 14:05",
//           "until 13:31 · 12m left", "31m taken"
//   worked  "6h2m since 08:12" (`since` when the file has it); none before the first check-in
//   status  only when it is not the normal one: "Checked out", "Not checked in", "Not updated since 14:02"
function day(v, nowSec, look) {
    if (!v.hasWork)
        return {
            headline: v.state === "break" ? { text: "Break until " + hm(v.pauseUntil, look), note: Dur.spoken(v.breakMs, 2, "min") + " left", tone: "normal" }
                                          : { text: "Not checked in today", note: "", tone: "quiet" },
            rows: []
        };
    var headline = v.overtime
        ? { text: Dur.spoken(v.workedMs - v.targetMs, 2, "min") + " overtime", note: v.checkedIn ? "since " + hm(nowSec - (v.workedMs - v.targetMs) / 1000, look) : "", tone: v.checkedIn ? "attention" : "normal" }
        : { text: Dur.spoken(v.targetMs - v.workedMs, 2, "min") + " left", note: v.endSec > 0 ? "done at " + hm(v.endSec, look) : "", tone: "normal" };
    var rows = [];
    var row = (key, label, value, tone) => rows.push({ key: key, label: label, value: value, tone: tone || "normal" });

    if (v.state === "break")
        row("break", "Break", "until " + hm(v.pauseUntil, look) + " · " + Dur.spoken(v.breakMs, 2, "min") + " left");
    else if (v.due > 0 && v.due <= nowSec)
        row("break", "Break", "overdue since " + hm(v.due, look), "attention");
    else if (v.due > 0)
        row("break", "Break", "by " + hm(v.due, look) + " · " + Dur.until((v.due - nowSec) * 1000), v.due - nowSec <= BREAK_SOON_MIN * 60 ? "attention" : "normal");
    else if (v.breakMinutes > 0)
        row("break", "Break", Dur.spoken(v.breakMinutes * 60000, 2, "min") + " taken");

    if (v.workedMs >= 60000)
        row("worked", "Worked today", Dur.spoken(v.workedMs, 2, "min") + (v.sinceSec > 0 ? " since " + hm(v.sinceSec, look) : ""));

    var status = v.stale ? "Not updated since " + hm(v.atSec, look)
        : v.state === "break" || v.checkedIn ? ""
        : v.workedMs >= 60000 ? "Checked out" : "Not checked in";
    if (status !== "")
        row("status", "Status", status);
    return { headline: headline, rows: rows };
}

// What the pill shows next to its icon: the time left (or "+overtime"), or with show "worked" the
// time worked today; in a break always the break left.
function pillMs(v, show) {
    return show === "worked" && v.state !== "break" ? v.workedMs : v.ms;
}

function pillSign(v, show) {
    return show !== "worked" && v.overtime && v.state !== "break" ? "+" : "";
}

// The pill's tone: attention as `view` says (overtime, the break due soon), quiet while checked out.
function tone(v) {
    return v.attention ? "attention" : v.state === "out" ? "quiet" : "normal";
}

// Why the widget stays hidden, for the settings page: "" when the work file is fine. `file` is the
// configured path, `text` its content (null if it could not be read), `today` as "yyyy-MM-dd".
function problem(file, text, today) {
    if (String(file ?? "").trim() === "")
        return "No work file is set, so the widget stays out of the bar.";
    if (text === null || text === undefined)
        return "The work file " + file + " does not exist or cannot be read, so the widget stays out of the bar.";
    var work = null;
    try {
        work = JSON.parse(text);
    } catch (e) {
        return "The work file " + file + " is not valid JSON, so the widget stays out of the bar.";
    }
    if (!work || work.day !== today)
        return "The work file " + file + " is not from today (it says " + (work && work.day ? work.day : "no day") + "), so the widget stays out of the bar.";
    return "";
}
