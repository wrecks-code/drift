"""drift-wallpaper-source: an online source fills a cache folder the rotation takes from.
A stand-in Wallhaven (a local HTTP server) answers the search and the downloads; no real network.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib.helpers import USER_AGENT  # noqa: E402
SOURCE = REPO / "parts" / "wallpaper" / "drift-wallpaper-source"
WALLPAPER = REPO / "bin" / "drift-wallpaper"

# Hyprland's monitors: the largest is a turned 4K one, so `atleast` is its long side first.
MONITORS = [{"name": "DP-1", "width": 2560, "height": 1440, "disabled": False},
            {"name": "DP-2", "width": 2160, "height": 3840, "disabled": False},
            {"name": "DP-3", "width": 7680, "height": 4320, "disabled": True}]


class StandIn(BaseHTTPRequestHandler):
    """/api/v1/search: 8 results (ids <q's first word, letters and digits><n>, the next 8 numbers for each
    search of that word, like Wallhaven's random order) whose path is a download here; /api/v1/w/<id>: one tag, 7<n> for an id ending in n; /full/<id>.jpg: bytes."""
    def do_GET(self):
        srv = self.server
        url = urlparse(self.path)
        srv.requests.append((url.path, parse_qs(url.query), self.headers.get("User-Agent")))
        if srv.down:
            self.send_error(503)
            return
        if url.path == "/api/v1/search":
            q = "".join(c for c in parse_qs(url.query)["q"][0].split()[0] if c.isalnum())
            base = f"http://127.0.0.1:{srv.server_port}/full"
            first = 8 * sum(1 for r in srv.requests if r[0] == url.path and r[1]["q"][0].split()[0] == parse_qs(url.query)["q"][0].split()[0]) - 8
            body = json.dumps({"data": [{"id": f"{q}{n}", "path": f"{base}/{q}{n}.jpg"} for n in range(first, first + 8)]}).encode()
        elif url.path.startswith("/api/v1/w/"):
            body = json.dumps({"data": {"id": url.path[10:], "tags": [{"id": int("7" + url.path[-1]), "name": "tag"}]}}).encode()
        elif url.path.startswith("/full/"):
            body = b"picture " + url.path.encode()
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


class Source(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-wp-src-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), StandIn)
        self.server.requests, self.server.down = [], False
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        hyprctl = self.root / "hyprctl"
        hyprctl.write_text(f"#!/bin/sh\necho '{json.dumps(MONITORS)}'\n")
        hyprctl.chmod(0o755)
        self.settings = self.root / "config" / "settings.json"
        self.session = self.root / "state" / "session.json"
        self.session.parent.mkdir()
        self.session.write_text("{}")
        self.keep = self.root / "Pictures" / "wallpapers"
        self.set(source="wallhaven")
        self.cache = self.root / "cache" / "drift" / "wallpapers" / "wallhaven"
        self.env = dict(os.environ, DRIFT_WALLPAPER_SETTINGS=str(self.settings), DRIFT_WALLPAPER_SESSION=str(self.session),
                        XDG_CACHE_HOME=str(self.root / "cache"), HYPRCTL=str(hyprctl), DRIFT_REPO=str(REPO),
                        DRIFT_WALLHAVEN_URL=f"http://127.0.0.1:{self.server.server_port}/api/v1/search",
                        DRIFT_WALLPAPER_GRACE="0")

    def set(self, **values):
        self.settings.parent.mkdir(exist_ok=True)
        self.settings.write_text(json.dumps({"$version": 1, "driftWallpaper": dict({"keepFolder": str(self.keep)}, **values)}))

    def run_source(self, *args):
        return subprocess.run([str(SOURCE), *args], env=self.env, capture_output=True, text=True, timeout=30)

    def searches(self):
        return [r for r in self.server.requests if r[0] == "/api/v1/search"]

    def pool(self):
        return sorted(p.name for p in (self.cache / "pool").glob("*.jpg"))

    def shown(self):
        return sorted(p.name for p in (self.cache / "shown").glob("*.jpg"))

    def test_one_search_fills_the_pool_safe_for_work_and_at_least_the_largest_screen(self):
        self.assertEqual(self.run_source("fill").returncode, 0)
        self.assertEqual(self.pool(), [f"wallhaven-landscape{n}.jpg" for n in range(5)])
        [(_, q, agent)] = self.searches()
        self.assertEqual({k: v[0] for k, v in q.items()}, {"q": "landscape", "categories": "100", "purity": "100",
                         "ratios": "landscape", "sorting": "random", "atleast": "3840x2160"})
        self.assertEqual({r[2] for r in self.server.requests}, {USER_AGENT}, "Drift's user agent, nothing personal")
        # Full again: nothing is asked.
        n = len(self.server.requests)
        self.run_source("fill")
        self.assertEqual(len(self.server.requests), n)

    def test_next_takes_the_oldest_new_one_and_fill_tops_up_without_searching_again(self):
        self.run_source("fill")
        out = self.run_source("next", "")
        self.assertEqual(out.returncode, 0, out.stderr)
        first = Path(out.stdout.strip())
        self.assertEqual(first, self.cache / "shown" / "wallhaven-landscape0.jpg")
        self.assertTrue(first.is_file())
        self.assertEqual(len(self.pool()), 4)
        self.run_source("fill")
        self.assertEqual(len(self.pool()), 5)
        self.assertEqual(len(self.searches()), 1, "the first search's results fill it again")

    def test_next_on_an_empty_pool_fetches_one_at_once(self):
        out = self.run_source("next", "")
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertTrue(Path(out.stdout.strip()).is_file())
        self.assertEqual(len(self.searches()), 1)

    def test_new_search_terms_drop_the_pool_and_fetch_their_own(self):
        self.run_source("fill")
        self.run_source("next", "")
        self.set(source="wallhaven", search="mountain +lake -people")
        self.run_source("fill")
        self.assertEqual(self.pool(), [f"wallhaven-mountain{n}.jpg" for n in range(5)])
        self.assertEqual(self.shown(), ["wallhaven-landscape0.jpg"], "what was shown stays")
        q = self.searches()[-1][1]
        self.assertEqual((q["q"], q["categories"], q["purity"]), (["mountain +lake -people"], ["100"], ["100"]))

    def keep_one(self):
        """Shows the next picture and keeps it: its path in the keep folder."""
        pic = Path(self.run_source("next", "").stdout.strip())
        self.session.write_text(json.dumps({"wallpaperPath": str(pic)}))
        out = self.run_source("keep")
        self.assertEqual(out.returncode, 0, out.stderr)
        return Path(out.stdout.strip())

    def test_a_kept_picture_makes_the_next_search_one_for_its_tag_then_terms_and_tags_take_turns(self):
        self.run_source("fill")
        kept = self.keep_one()
        self.assertEqual(kept.name, "wallhaven-landscape0.jpg", "the id stays in the kept picture's name")
        self.assertEqual(self.pool(), [], "the pool goes: what comes next is of the kept one's kind")
        out = self.run_source("next", "")
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertIn("/api/v1/w/landscape0", [r[0] for r in self.server.requests], "its tags are asked for")
        self.assertEqual(self.searches()[-1][1]["q"], ["id:70"])
        self.assertEqual(Path(out.stdout).name.strip(), "wallhaven-id700.jpg")
        # Both kinds get their turn, a few pictures each.
        state = self.cache / "state.json"
        for _ in range(3):
            for p in (self.cache / "pool").iterdir():
                p.unlink()
            state.write_text(json.dumps(dict(json.loads(state.read_text()), searchedAt=0)))
            self.run_source("fill")
        # The tag search's 6 fill the pool once, then the terms' 6, then the last of those and the tag's.
        self.assertEqual([r[1]["q"][0] for r in self.searches()], ["landscape", "id:70", "landscape", "id:70"])
        self.assertEqual(len(self.pool()), 5)
        self.assertEqual(len(json.loads(state.read_text())["results"]), 2, "6 of a search's 8 are taken")
        # A picture's tags are asked for once.
        self.assertEqual([r[0] for r in self.server.requests].count("/api/v1/w/landscape0"), 1)

    def test_kept_pictures_count_while_their_file_is_there_and_only_with_the_switch(self):
        self.run_source("fill")
        kept = self.keep_one()
        kept.unlink()
        self.run_source("fill")
        self.assertEqual([r[1]["q"][0] for r in self.searches()], ["landscape", "landscape"])
        self.assertFalse([r for r in self.server.requests if r[0].startswith("/api/v1/w/")])
        self.keep_one()
        self.set(source="wallhaven", moreLikeKept=False)
        self.run_source("fill")
        self.assertEqual(self.searches()[-1][1]["q"], ["landscape"])
        self.assertFalse([r for r in self.server.requests if r[0].startswith("/api/v1/w/")])

    def test_offline_logs_one_line_waits_and_goes_round_the_cache(self):
        self.run_source("fill")
        a = self.run_source("next", "").stdout.strip()
        b = self.run_source("next", a).stdout.strip()
        for p in (self.cache / "pool").iterdir():
            p.unlink()
        # All results taken, the last search long ago.
        (self.cache / "state.json").write_text(json.dumps(dict(json.loads((self.cache / "state.json").read_text()), results=[], searchedAt=0)))
        self.server.down = True
        out = self.run_source("fill")
        self.assertEqual(out.returncode, 0)
        self.assertEqual(len(out.stderr.strip().splitlines()), 1, out.stderr)
        self.assertIn("search failed", out.stderr)
        n = len(self.server.requests)
        self.run_source("fill")
        self.assertEqual(len(self.server.requests), n, "no new try right after a failure")
        # Next goes on over what is cached, never the same picture twice in a row.
        current = b
        for _ in range(4):
            out = self.run_source("next", current)
            self.assertEqual(out.returncode, 0, out.stderr)
            self.assertNotEqual(out.stdout.strip(), current)
            self.assertIn(out.stdout.strip(), (a, b))
            current = out.stdout.strip()

    def test_shown_ones_past_the_limit_go_but_never_the_current_picture(self):
        self.set(source="wallhaven", shownLimit=2)
        self.run_source("fill")
        taken = [self.run_source("next", "").stdout.strip() for _ in range(4)]
        self.session.write_text(json.dumps({"wallpaperPath": taken[0]}))
        self.run_source("fill")
        self.assertEqual(self.shown(), sorted(Path(p).name for p in (taken[0], taken[2], taken[3])))

    def test_keep_copies_the_current_picture_and_replaces_nothing(self):
        self.run_source("fill")
        pic = Path(self.run_source("next", "").stdout.strip())
        self.session.write_text(json.dumps({"wallpaperPath": str(pic)}))
        out = self.run_source("keep")
        self.assertEqual(out.returncode, 0, out.stderr)
        kept = self.keep / pic.name
        self.assertEqual(kept.read_bytes(), pic.read_bytes())
        kept.write_text("another file")
        self.run_source("keep")
        self.assertEqual(kept.read_text(), "another file")
        self.assertEqual(sorted(p.name for p in self.keep.iterdir()), [pic.name], "no leftovers")

    def test_drift_wallpaper_next_and_keep_go_through_the_source(self):
        out = subprocess.run([str(WALLPAPER), "next"], env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(out.returncode, 0, out.stderr)
        path = json.loads(self.session.read_text())["wallpaperPath"]
        self.assertTrue(path.startswith(str(self.cache / "shown")), path)
        out = subprocess.run([str(WALLPAPER), "keep"], env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertTrue((self.keep / Path(path).name).is_file())

    def test_folder_source_with_a_cached_picture_goes_back_to_the_keep_folder(self):
        self.keep.mkdir(parents=True)
        (self.keep / "mine.jpg").write_text("x")
        self.run_source("fill")
        cached = self.run_source("next", "").stdout.strip()
        self.session.write_text(json.dumps({"wallpaperPath": cached}))
        self.set(source="folder")
        out = subprocess.run([str(WALLPAPER), "next"], env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(out.returncode, 0, out.stderr)
        self.assertEqual(json.loads(self.session.read_text())["wallpaperPath"], str(self.keep / "mine.jpg"))


if __name__ == "__main__":
    unittest.main()
