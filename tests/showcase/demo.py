#!/usr/bin/python3
"""The showcase's made-up day, written into the demo home by make.sh, around the time it
runs: what the calendar, work time and update widgets read on a real machine, in the shape their
writers give it. Nothing of the machine is read.

    demo.py <demo home>

- ~/.config/drift/calendar-url and the ICS it names, which the real drift-calendar reads: a meeting
  running now, one in 20 minutes with a video link, a cancelled one, a past one, two all-day
  events (one of them a three-day conference)
- ~/.local/state/worktime/work.json: checked in since 5 h 24 min ago, no break yet (due in 36 min)
- ~/.local/state/auto-updates/news.json (the weekly auto-updates task): two apps with something new,
  one thing that needs the user, a restart recommended, the last run
- ~/.local/state/drift/updates/system.json (drift-sysupdates): 15 updates, a restart pending
"""
import json
import sys
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

home = Path(sys.argv[1])
now = datetime.now(timezone.utc).replace(second=0, microsecond=0)
today = datetime.now().date()


def write(rel, text):
    path = home / rel
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)
    return path


def stamp(t):
    return t.strftime("%Y%m%dT%H%M%SZ")


def event(uid, summary, start, end, location="", description=""):
    lines = ["BEGIN:VEVENT", f"UID:{uid}@fieldnotes.example", f"DTSTAMP:{stamp(now)}", f"SUMMARY:{summary}"]
    if isinstance(start, datetime):
        lines += [f"DTSTART:{stamp(start)}", f"DTEND:{stamp(end)}"]
    else:
        lines += [f"DTSTART;VALUE=DATE:{start:%Y%m%d}", f"DTEND;VALUE=DATE:{end:%Y%m%d}", "TRANSP:TRANSPARENT"]
    if location:
        lines.append(f"LOCATION:{location}")
    if description:
        lines.append(f"DESCRIPTION:{description}")
    return lines + ["END:VEVENT"]


m = timedelta(minutes=1)
ics = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Field Notes//Showcase//EN", "CALSCALE:GREGORIAN"]
ics += event("standup", "Team stand-up", now - 190 * m, now - 175 * m, "Harbour Office, Room 2")
ics += event("review", "Design review: tide tables", now - 25 * m, now + 5 * m, "Harbour Office, Room 4")
ics += event("lunch", "Lunch with Sam", now + 20 * m, now + 65 * m, "https://meet.google.com/abc-mnop-xyz",
             "Video call. Join: https://meet.google.com/abc-mnop-xyz")
ics += event("budget", "Cancelled: Budget sync", now + 90 * m, now + 120 * m, "Harbour Office, Room 1")
ics += event("onCall", "On call: Harbour Lights support", today, today + timedelta(days=1))
ics += event("conf", "Open Water Days 2026", today - timedelta(days=1), today + timedelta(days=2))
ics.append("END:VCALENDAR")
feed = write(".local/share/demo/calendar.ics", "\r\n".join(ics) + "\r\n")
write(".config/drift/calendar-url", f"{feed}\n")

epoch = int(time.time())
since = epoch - (5 * 60 + 24) * 60
write(".local/state/worktime/work.json", json.dumps({
    "day": today.isoformat(), "hours": round((epoch - since) / 3600, 2), "at": epoch, "checked_in": True,
    "since": since, "break_minutes": 0, "last_in": since}) + "\n")


def iso(t):
    return t.isoformat().replace("+00:00", "Z")


write(".local/state/auto-updates/news.json", json.dumps({
    "items": [
        {"app": "Ghostty", "version": "1.3", "icon": "com.mitchellh.ghostty", "time": iso(now - 26 * 60 * m),
         "text": "Search the scrollback: every line the terminal has kept, not only what is on screen.",
         "tryIt": "Ctrl+Shift+F in a terminal"},
        {"app": "Files", "version": "50.1", "icon": "org.gnome.Nautilus", "time": iso(now - 3 * 24 * 60 * m),
         "text": "Thumbnails for folders of photos come up faster."},
    ],
    "attention": [
        {"title": "Text Editor: allow large files again",
         "text": "Text Editor 50 no longer opens files over 50 MB by default. Turn it back on under Preferences → Large files."},
    ],
    "rebootRecommendedAt": iso(now),
    "rebootReason": "A new kernel was installed",
    "lastRun": {"time": iso(now - 26 * 60 * m), "status": "ok", "counts": {"repo": 23, "flatpak": 4}},
}, indent=1) + "\n")
write(".local/state/drift/updates/system.json", json.dumps({
    "checked": epoch, "total": 15,
    "packages": {"count": 12, "ok": epoch}, "flatpak": {"count": 2, "names": ["Amberol", "Loupe"], "runtimes": 0, "ok": epoch}, "firmware": {"count": 1, "ok": epoch},
    "restart": {"needed": True, "why": "a new kernel is installed (running 7.0.0-48-generic)"},
}, indent=1) + "\n")
