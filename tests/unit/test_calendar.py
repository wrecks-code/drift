"""drift-calendar against a made-up ICS feed (no real calendar data in the repo).
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import http.server
import json
import os
import subprocess
import tempfile
import threading
import time
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "parts" / "calendar" / "drift-calendar"

FEED = """BEGIN:VCALENDAR
VERSION:2.0
PRODID:-//drift test//EN
BEGIN:VTIMEZONE
TZID:Europe/Berlin
BEGIN:STANDARD
DTSTART:19701025T030000
TZOFFSETFROM:+0200
TZOFFSETTO:+0100
RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU
END:STANDARD
BEGIN:DAYLIGHT
DTSTART:19700329T020000
TZOFFSETFROM:+0100
TZOFFSETTO:+0200
RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU
END:DAYLIGHT
END:VTIMEZONE
BEGIN:VEVENT
UID:utc-1
DTSTART:20300107T090000Z
DTEND:20300107T093000Z
SUMMARY:Planning
LOCATION:Room 1
DESCRIPTION:Join: <https://teams.microsoft.com/meet/123456?p=abc>\\nbye
END:VEVENT
BEGIN:VEVENT
UID:linked-1
DTSTART:20300107T150000Z
DTEND:20300107T153000Z
SUMMARY:Linked
URL:https://calendar.example/event/42
END:VEVENT
BEGIN:VEVENT
UID:berlin-1
DTSTART;TZID=Europe/Berlin:20300108T100000
DTEND;TZID=Europe/Berlin:20300108T110000
SUMMARY:Winter meeting
END:VEVENT
BEGIN:VEVENT
UID:berlin-2
DTSTART;TZID=Europe/Berlin:20300709T100000
DTEND;TZID=Europe/Berlin:20300709T110000
SUMMARY:Summer meeting
END:VEVENT
BEGIN:VEVENT
UID:allday-1
DTSTART;VALUE=DATE:20300109
DTEND;VALUE=DATE:20300110
SUMMARY:Birthday
END:VEVENT
BEGIN:VEVENT
UID:multi-1
DTSTART;VALUE=DATE:20300110
DTEND;VALUE=DATE:20300113
SUMMARY:Offsite
STATUS:TENTATIVE
END:VEVENT
BEGIN:VEVENT
UID:weekly-1
DTSTART:20300107T130000Z
DTEND:20300107T133000Z
RRULE:FREQ=WEEKLY;COUNT=3
EXDATE:20300114T130000Z
SUMMARY:Standup
END:VEVENT
END:VCALENDAR
"""


def run(*args, env=None):
    e = {**os.environ, "XDG_CONFIG_HOME": "/nonexistent", "XDG_CACHE_HOME": "/nonexistent", **(env or {})}
    e.pop("DRIFT_CALENDAR_SOURCE", None) if not (env and "DRIFT_CALENDAR_SOURCE" in env) else None
    p = subprocess.run([str(BIN), *args], capture_output=True, text=True, env=e)
    return p.returncode, json.loads(p.stdout), p.stderr


class CalendarTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-calendar-")
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.feed = self.dir / "feed.ics"
        self.feed.write_text(FEED)

    def events(self, start, end, **kw):
        rc, out, err = run("--source", str(self.feed), "--from", start, "--to", end, **kw)
        self.assertEqual(rc, 0, err)
        return out["events"]

    def test_shape_and_sorting(self):
        ev = self.events("2030-01-07T00:00:00Z", "2030-01-08T00:00:00Z")
        first = ev[0]
        self.assertEqual(first["summary"], "Planning")
        self.assertEqual(first["start"], "2030-01-07T09:00:00Z")
        self.assertEqual(first["end"], "2030-01-07T09:30:00Z")
        self.assertEqual(first["location"], "Room 1")
        self.assertEqual(first["meetingUrl"], "https://teams.microsoft.com/meet/123456?p=abc")
        self.assertEqual(first["url"], "")
        self.assertEqual(first["uid"], "utc-1")
        self.assertEqual(first["status"], "confirmed")
        self.assertIs(first["allDay"], False)
        self.assertEqual([e["start"] for e in ev], sorted(e["start"] for e in ev))

    def test_an_events_own_url_is_passed_through(self):
        by = {e["summary"]: e for e in self.events("2030-01-07T00:00:00Z", "2030-01-08T00:00:00Z")}
        self.assertEqual(by["Linked"]["url"], "https://calendar.example/event/42")
        self.assertEqual(by["Linked"]["meetingUrl"], "")

    def test_timezones_follow_daylight_saving(self):
        by = {e["summary"]: e for e in self.events("2030-01-01T00:00:00Z", "2030-12-31T00:00:00Z")}
        self.assertEqual(by["Winter meeting"]["start"], "2030-01-08T09:00:00Z")
        self.assertEqual(by["Summer meeting"]["start"], "2030-07-09T08:00:00Z")

    def test_all_day_is_utc_midnight_of_the_calendar_day(self):
        by = {e["summary"]: e for e in self.events("2030-01-09T00:00:00Z", "2030-01-12T00:00:00Z")}
        self.assertTrue(by["Birthday"]["allDay"])
        self.assertEqual((by["Birthday"]["start"], by["Birthday"]["end"]), ("2030-01-09T00:00:00Z", "2030-01-10T00:00:00Z"))
        self.assertEqual((by["Offsite"]["start"], by["Offsite"]["end"]), ("2030-01-10T00:00:00Z", "2030-01-13T00:00:00Z"))
        self.assertEqual(by["Offsite"]["status"], "tentative")
        self.assertEqual(by["Birthday"]["meetingUrl"], "")

    def test_recurrence_is_expanded_and_exdate_skipped(self):
        starts = [e["start"] for e in self.events("2030-01-01T00:00:00Z", "2030-02-01T00:00:00Z") if e["summary"] == "Standup"]
        self.assertEqual(starts, ["2030-01-07T13:00:00Z", "2030-01-21T13:00:00Z"])

    def test_window_excludes_other_days(self):
        self.assertEqual(self.events("2031-01-01T00:00:00Z", "2031-02-01T00:00:00Z"), [])

    def test_no_source_prints_empty_list_and_fails(self):
        rc, out, err = run()
        self.assertEqual((rc, out), (1, {"events": []}))
        self.assertIn("calendar-url", err)

    def test_source_from_config_file(self):
        cfg = self.dir / "drift"
        cfg.mkdir()
        (cfg / "calendar-url").write_text(str(self.feed) + "\n")
        rc, out, _ = run("--from", "2030-01-07T00:00:00Z", "--to", "2030-01-08T00:00:00Z", env={"XDG_CONFIG_HOME": str(self.dir)})
        self.assertEqual(rc, 0)
        self.assertEqual(out["events"][0]["summary"], "Planning")

    def test_url_is_cached_and_stale_copy_survives_an_outage(self):
        served = []

        class H(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                served.append(self.path)
                body = FEED.encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/calendar")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *a):
                pass

        srv = http.server.HTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        url = f"http://127.0.0.1:{srv.server_port}/feed.ics"
        env = {"XDG_CACHE_HOME": str(self.dir / "cache")}
        args = ["--source", url, "--from", "2030-01-07T00:00:00Z", "--to", "2030-01-08T00:00:00Z"]
        self.assertEqual(run(*args, env=env)[0], 0)
        self.assertEqual(run(*args, env=env)[0], 0)
        self.assertEqual(len(served), 1, "second call comes from the cache")
        for f in (self.dir / "cache").rglob("*.ics"):
            os.utime(f, (1, 1))  # expired
        srv.shutdown()
        srv.server_close()
        rc, out, _ = run(*args, env=env)
        self.assertEqual(rc, 0, "server gone: the last copy is used")
        self.assertEqual(out["events"][0]["summary"], "Planning")

    def test_fetch_every_comes_from_the_calendar_page(self):
        served = []

        class H(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                served.append(self.path)
                body = FEED.encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *a):
                pass

        srv = http.server.HTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)
        config = self.dir / "config"
        (config / "drift").mkdir(parents=True)
        env = {"XDG_CACHE_HOME": str(self.dir / "cache"), "XDG_CONFIG_HOME": str(config)}
        args = ["--source", f"http://127.0.0.1:{srv.server_port}/feed.ics", "--from", "2030-01-07T00:00:00Z", "--to", "2030-01-08T00:00:00Z"]

        def two_minutes_old():
            for f in (self.dir / "cache").rglob("*.ics"):
                t = time.time() - 120
                os.utime(f, (t, t))

        self.assertEqual(run(*args, env=env)[0], 0)
        two_minutes_old()
        run(*args, env=env)
        self.assertEqual(len(served), 1, "no setting: the default 5 minutes, the copy is fresh")
        for stored in ({"refreshMinutes": 1}, {"refreshMinutes": "1"}):
            (config / "drift" / "settings.json").write_text(json.dumps({"driftCalendar": stored}))
            two_minutes_old()
            run(*args, env=env)
        self.assertEqual(len(served), 3, "Fetch every 1 min: a two minutes old copy is fetched again")
        (config / "drift" / "settings.json").write_text(json.dumps({"driftCalendar": {"refreshMinutes": "garbage"}}))
        two_minutes_old()
        run(*args, env=env)
        self.assertEqual(len(served), 3, "an unusable value: the default")


    def test_write_parses_once_into_events_json(self):
        cache = self.dir / "cache"
        env = {"XDG_CACHE_HOME": str(cache), "XDG_CONFIG_HOME": str(self.dir / "config")}
        out = cache / "drift" / "calendar" / "events.json"
        p = subprocess.run([str(BIN), "--write", "--source", str(self.feed)], capture_output=True, text=True, env={**os.environ, **env})
        self.assertEqual((p.returncode, p.stdout), (0, ""), p.stderr)
        first = json.loads(out.read_text())
        self.assertEqual((first["error"], first["day"]), ("", time.strftime("%Y-%m-%d")))
        self.assertTrue(first["fetched"].endswith("Z"))
        self.assertEqual(oct(out.stat().st_mode & 0o777), "0o600")
        # The fixture lies in 2030: outside the window, so the list is empty but the file is valid.
        self.assertEqual(first["events"], [])
        mtime = out.stat().st_mtime_ns
        time.sleep(0.05)
        subprocess.run([str(BIN), "--write", "--source", str(self.feed)], check=True, env={**os.environ, **env})
        self.assertEqual(out.stat().st_mtime_ns, mtime, "an up-to-date file is left alone (no parse)")
        subprocess.run([str(BIN), "--write", "--no-cache", "--source", str(self.feed)], check=True, env={**os.environ, **env})
        self.assertNotEqual(out.stat().st_mtime_ns, mtime, "--no-cache parses again")

    def test_write_holds_todays_window(self):
        from datetime import date, timedelta
        day = date.today()
        feed = self.dir / "today.ics"
        # "Birthday" moved to today (DTEND first: the multi-day event starts where it ends).
        feed.write_text(FEED.replace("DTEND;VALUE=DATE:20300110", "DTEND;VALUE=DATE:" + (day + timedelta(days=1)).strftime("%Y%m%d")).replace("20300109", day.strftime("%Y%m%d")))
        cache = self.dir / "cache"
        subprocess.run([str(BIN), "--write", "--source", str(feed)], check=True, env={**os.environ, "XDG_CACHE_HOME": str(cache)})
        events = json.loads((cache / "drift" / "calendar" / "events.json").read_text())["events"]
        self.assertIn("Birthday", [e["summary"] for e in events])

    def test_write_says_why_a_fetch_failed_and_keeps_the_last_copy(self):
        served = []

        class H(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                served.append(self.path)
                if len(served) > 1:
                    self.send_response(503)
                    self.end_headers()
                    return
                body = FEED.encode()
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *a):
                pass

        srv = http.server.HTTPServer(("127.0.0.1", 0), H)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        self.addCleanup(srv.server_close)
        self.addCleanup(srv.shutdown)
        cache = self.dir / "cache"
        env = {**os.environ, "XDG_CACHE_HOME": str(cache), "XDG_CONFIG_HOME": str(self.dir / "config")}
        url = f"http://127.0.0.1:{srv.server_port}/secret-token/feed.ics"
        out = cache / "drift" / "calendar" / "events.json"
        self.assertEqual(subprocess.run([str(BIN), "--write", "--source", url], env=env).returncode, 0)
        good = json.loads(out.read_text())
        p = subprocess.run([str(BIN), "--write", "--no-cache", "--source", url], capture_output=True, text=True, env=env)
        self.assertEqual(p.returncode, 1)
        bad = json.loads(out.read_text())
        self.assertIn("503", bad["error"])
        self.assertNotIn("secret-token", bad["error"] + p.stderr, "the feed's URL stays out of the message")
        self.assertEqual(bad["fetched"], good["fetched"], "the last copy is still in use")
        env.pop("DRIFT_CALENDAR_SOURCE", None)
        p = subprocess.run([str(BIN), "--write"], capture_output=True, text=True, env={**env, "XDG_CONFIG_HOME": "/nonexistent"})
        self.assertEqual(p.returncode, 1)
        self.assertIn("calendar-url", json.loads(out.read_text())["error"])

    # ---- several feeds, set from the Calendar page ----

    def feeds_env(self):
        cfg = self.dir / "config"
        return cfg, {**os.environ, "XDG_CACHE_HOME": str(self.dir / "cache"), "XDG_CONFIG_HOME": str(cfg)}

    def test_set_feeds_writes_the_file_0600_from_stdin(self):
        cfg, env = self.feeds_env()
        secret = "https://calendar.example/secret-token-123/feed.ics"
        p = subprocess.run([str(BIN), "--set-feeds"], input=f"{secret} Work\n\n# a comment\n{self.feed}\n", capture_output=True, text=True, env=env)
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertEqual(json.loads(p.stdout), {"feeds": 2})
        path = cfg / "drift" / "calendar-url"
        self.assertEqual(path.read_text(), f"{secret} Work\n{self.feed}\n")
        self.assertEqual(oct(path.stat().st_mode & 0o777), "0o600")
        self.assertNotIn("secret-token", p.stdout + p.stderr)
        p = subprocess.run([str(BIN), "--set-feeds"], input="not a feed\n", capture_output=True, text=True, env=env)
        self.assertEqual(p.returncode, 2)
        self.assertEqual(path.read_text(), f"{secret} Work\n{self.feed}\n", "a bad line changes nothing")

    def test_two_feeds_merge_and_a_failing_one_names_itself(self):
        from datetime import date
        cfg, env = self.feeds_env()
        day = date.today().strftime("%Y%m%d")
        second = self.dir / "second.ics"
        second.write_text(FEED.replace("UID:allday-1\nDTSTART;VALUE=DATE:20300109", "UID:allday-1\nDTSTART;VALUE=DATE:" + day)
                          .replace("DTEND;VALUE=DATE:20300110\nSUMMARY:Birthday", "DTEND;VALUE=DATE:20991231\nSUMMARY:Renovation"))
        first = self.dir / "first.ics"
        first.write_text(FEED.replace("DTSTART:20300107T130000Z", f"DTSTART:{day}T130000Z").replace("DTEND:20300107T133000Z", f"DTEND:{day}T133000Z"))
        (cfg / "drift").mkdir(parents=True)
        (cfg / "drift" / "calendar-url").write_text(f"{first} Work\n{second} Home\n")
        self.assertEqual(subprocess.run([str(BIN), "--write"], env=env).returncode, 0)
        out = json.loads((self.dir / "cache" / "drift" / "calendar" / "events.json").read_text())
        got = {(e["summary"], e["feed"]) for e in out["events"]}
        self.assertIn(("Standup", "Work"), got)
        self.assertIn(("Renovation", "Home"), got)
        self.assertEqual([f["name"] for f in out["feeds"]], ["Work", "Home"])
        (cfg / "drift" / "calendar-url").write_text(f"{first} Work\n{self.dir / 'gone.ics'}\n")
        p = subprocess.run([str(BIN), "--write", "--no-cache"], capture_output=True, text=True, env=env)
        self.assertEqual(p.returncode, 1)
        out = json.loads((self.dir / "cache" / "drift" / "calendar" / "events.json").read_text())
        self.assertTrue(out["error"].startswith("feed 2: "), out["error"])
        self.assertIn(("Standup", "Work"), {(e["summary"], e["feed"]) for e in out["events"]}, "the feed that works still shows")
        p = subprocess.run([str(BIN), "--test"], capture_output=True, text=True, env=env)
        self.assertEqual(p.returncode, 1)
        rows = json.loads(p.stdout)["feeds"]
        self.assertEqual([r["name"] for r in rows], ["Work", "feed 2"])
        self.assertGreater(rows[0]["events"], 0)
        self.assertEqual(rows[0]["error"], "")
        self.assertIn("No such file", rows[1]["error"])
        self.assertNotIn(str(self.dir), p.stdout + p.stderr + out["error"], "no address in any message")


if __name__ == "__main__":
    unittest.main()
