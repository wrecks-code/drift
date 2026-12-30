"""drift-voicecall with a stand-in Discord client: what reaches the bar, what reaches the client,
and who is turned away.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import socket
import subprocess
import tempfile
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path

PROGRAM = Path(__file__).parents[2] / "parts/voiceCall/drift-voicecall"
DISCORD = {"Origin": "https://discord.com"}
SAID = {"mute": True, "deaf": False, "call": {"name": "Gaming", "members": [
    {"id": "1", "name": "Tami", "avatar": "https://cdn.discordapp.com/avatars/1/a.png", "talking": True, "volume": 79.6},
    {"id": "2", "name": "Benno", "avatar": "https://example.com/a.png", "mute": True, "volume": 900}]}}


class DiscordCall(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            self.port = s.getsockname()[1]
        self.p = subprocess.Popen([str(PROGRAM)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
                                  env={**os.environ, "XDG_RUNTIME_DIR": self.dir.name, "DRIFT_VOICECALL_PORT": str(self.port)})
        self.addCleanup(self.stop)
        self.assertEqual(self.line(), {"connected": False, "mute": False, "deaf": False, "call": None})
        for _ in range(100):
            with socket.socket() as s:
                if s.connect_ex(("127.0.0.1", self.port)) == 0:
                    return
            time.sleep(0.05)

    def stop(self):
        self.p.stdin.close()
        self.p.wait(5)
        self.p.stdout.close()

    def line(self):
        return json.loads(self.p.stdout.readline())

    def ask(self, path, headers=None, data=None):
        return urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:{self.port}{path}", data, headers or {}), timeout=5)

    def refused(self, *args, **kw):
        with self.assertRaises(urllib.error.HTTPError) as e:
            self.ask(*args, **kw)
        e.exception.close()
        return e.exception.code

    def wish(self, stream):
        for raw in stream:
            if raw.startswith(b"data: "):
                return json.loads(raw[6:])

    def tell(self, wish):
        self.p.stdin.write(json.dumps(wish) + "\n")
        self.p.stdin.flush()

    def test_state_goes_out_and_wishes_go_in(self):
        self.tell({"quiet": True})
        time.sleep(0.1)
        with self.ask("/events", DISCORD) as events:
            self.assertEqual(self.wish(events), {"client": "1", "quiet": True})
            self.ask("/state?client=1", DISCORD, json.dumps(SAID).encode()).close()
            now = self.line()
            self.assertEqual((now["connected"], now["mute"], now["call"]["name"]), (True, True, "Gaming"))
            tami, benno = now["call"]["members"]
            self.assertEqual((tami["talking"], tami["volume"], tami["avatar"]), (True, 80, SAID["call"]["members"][0]["avatar"]))
            self.assertEqual((benno["mute"], benno["volume"], benno["avatar"]), (True, 200, ""))
            self.assertEqual(json.loads((Path(self.dir.name) / "drift/voicecall/status.json").read_text()), {"connected": True, "call": True, "muted": False})
            self.tell({"do": "volume", "id": "1", "volume": 50})
            self.assertEqual(self.wish(events), {"do": "volume", "id": "1", "volume": 50})

    def test_a_client_that_leaves_takes_its_call_along(self):
        other = self.ask("/events", DISCORD)
        self.addCleanup(other.close)
        self.wish(other)
        with self.ask("/events", DISCORD) as events:
            me = self.wish(events)["client"]
            self.ask(f"/state?client={me}", DISCORD, json.dumps(SAID).encode()).close()
            self.assertEqual(self.line()["call"]["name"], "Gaming")
        self.assertEqual((self.line()["connected"], self.p.poll()), (False, None))
        self.ask(f"/state?client={me}", DISCORD, json.dumps(SAID).encode()).close()
        self.assertEqual(json.loads((Path(self.dir.name) / "drift/voicecall/status.json").read_text()), {"connected": False, "call": False, "muted": False})

    def test_only_a_mute_of_ones_own_counts(self):
        def status():
            return json.loads((Path(self.dir.name) / "drift/voicecall/status.json").read_text())["muted"]
        with self.ask("/events", DISCORD) as events:
            self.wish(events)
            for said, quiet, want in (({"mute": False}, None, False), ({"mute": True}, True, False), ({"mute": False}, False, False), ({"mute": True}, None, True),
                                      ({"mute": False, "deaf": True}, None, True), ({"mute": False, "deaf": True, "call": None}, None, False)):
                if quiet is not None:
                    self.tell({"quiet": quiet})
                    self.wish(events)
                self.ask("/state?client=1", DISCORD, json.dumps({**SAID, "deaf": False, **said}).encode()).close()
                self.line()
                self.assertEqual(status(), want, said)

    def test_muted_by_order_right_after_the_quiet_counts(self):
        path = Path(self.dir.name) / "drift/voicecall/status.json"
        with self.ask("/events", DISCORD) as events:
            self.wish(events)
            self.tell({"quiet": True})
            self.wish(events)
            self.ask("/state?client=1", DISCORD, json.dumps(SAID).encode()).close()
            self.line()
            self.assertFalse(json.loads(path.read_text())["muted"])
            self.tell({"quiet": False})
            for _ in range(60):
                if json.loads(path.read_text())["muted"]:
                    return
                time.sleep(0.05)
        self.fail("still said to be open")

    def test_other_pages_are_refused(self):
        for headers in ({"Origin": "https://example.com"}, {}):
            self.assertEqual(self.refused("/events", headers), 403)
            self.assertEqual(self.refused("/state", headers, b"{}"), 403)
        self.assertEqual(self.refused("/plugin.js", {"Origin": "https://example.com"}), 403)
        self.assertEqual(self.refused("/../part.json", DISCORD), 404)
        self.assertEqual(self.refused("/state", DISCORD, b'{"call": {"members": [1]}}'), 400)

    def test_plugin_is_served(self):
        with self.ask("/plugin.json", DISCORD) as r:
            self.assertEqual(json.load(r)["name"], "Drift Voice Call")
        with self.ask("/plugin.js") as r:
            self.assertIn(b"shelter", r.read())


if __name__ == "__main__":
    unittest.main()
