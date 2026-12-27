"""Drift's requests (docs/NETWORK.md): one honest user agent on both sides, no request to find the
location while that is switched off, and the lint rule that holds the page to the code. The QML side
of the second is tests/qml/barhost/noplace.qml.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib.helpers import PROJECT_URL, USER_AGENT  # noqa: E402
from drift_lib.lint_network import hosts_in, network_problems, page_hosts  # noqa: E402


class Proxy(BaseHTTPRequestHandler):
    """The only way out for the program under test: notes the host it wants and refuses."""
    def do_CONNECT(self):
        self.server.wanted.append(self.path)
        self.send_error(502)

    def log_message(self, *_):
        pass


class Lookup(unittest.TestCase):
    def wanted(self, region):
        """The hosts drift-night-light asks for with these Region & Location settings."""
        server = ThreadingHTTPServer(("127.0.0.1", 0), Proxy)
        server.wanted = []
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            with tempfile.TemporaryDirectory() as home:
                (Path(home) / "drift").mkdir()
                (Path(home) / "drift/settings.json").write_text(json.dumps({"driftNightLight": {"schedule": "sun"}, "driftRegion": region}))
                proxy = f"http://127.0.0.1:{server.server_port}"
                env = dict(os.environ, XDG_CONFIG_HOME=home, XDG_STATE_HOME=home + "/state", XDG_CACHE_HOME=home + "/cache",
                           DRIFT_OFFLINE="", https_proxy=proxy, http_proxy=proxy, no_proxy="", NO_PROXY="")
                out = subprocess.run([str(REPO / "parts/nightLight/drift-night-light"), "--print"], env=env, capture_output=True, text=True, timeout=30)
            self.assertEqual(out.returncode, 0, out.stderr)
            self.assertIn("-s", out.stdout.split(), "the fixed times hold")
            return server.wanted, out.stderr
        finally:
            server.shutdown()
            server.server_close()

    def test_switched_off_it_asks_nobody_and_says_nothing(self):
        self.assertEqual(self.wanted({}), ([], ""))
        self.assertEqual(self.wanted({"autoLocation": False}), ([], ""))

    def test_switched_on_it_asks_the_lookup(self):
        self.assertEqual(self.wanted({"autoLocation": True})[0], ["ipinfo.io:443"])


class Agent(unittest.TestCase):
    def test_python_and_qml_give_the_same_name(self):
        js = (REPO / "kit/qs/agent.js").read_text()
        self.assertEqual(re.search(r'PROJECT_URL = "([^"]+)"', js).group(1), PROJECT_URL)
        self.assertIn('USER_AGENT = "Drift (+" + PROJECT_URL + ")"', js)
        self.assertEqual(USER_AGENT, f"Drift (+{PROJECT_URL})")

    def test_every_request_goes_out_under_it(self):
        asked = 0
        for folder in ("kit", "parts", "surfaces", "bin"):
            for f in (REPO / folder).rglob("*"):
                if f.is_symlink() or not f.is_file() or f.suffix in (".png", ".pyc", ".qsb"):
                    continue
                text = f.read_text(errors="replace")
                with self.subTest(file=str(f.relative_to(REPO))):
                    if f.suffix in (".qml", ".js"):
                        n = text.count("new XMLHttpRequest(")
                        self.assertEqual(text.count("Agent.get("), n)
                    else:
                        n = text.count("urllib.request.Request(")
                        self.assertEqual(text.count('"User-Agent": USER_AGENT'), n)
                    asked += n
        self.assertGreaterEqual(asked, 7)


class Page(unittest.TestCase):
    PAGE = "| Host | Part |\n|---|---|\n| `a.example.org` (A), `b.example.org` | reads `deps.json` |\n"

    def test_what_counts_as_a_host(self):
        self.assertEqual(hosts_in('x = "https://a.example.org/x?y=1"\nping -c1 -W1 192.0.2.1 >/dev/null'), {"a.example.org", "192.0.2.1"})
        self.assertEqual(hosts_in('"$schema": "https://json-schema.org/x"\nplaceholderText: "https://a.example.org/x"\n'
                                  '"http://www.example.org/busconfig.dtd"\nDocumentation=https://b.example.org\n"http://" + host\nhttp://127.0.0.1:8080/x'), set())

    def test_the_page_names_every_host_and_no_other(self):
        self.assertEqual(page_hosts(self.PAGE), {"a.example.org", "b.example.org"})
        self.assertEqual(network_problems({"f": {"a.example.org"}, "g": {"b.example.org"}}, self.PAGE), [])
        problems = network_problems({"f": {"a.example.org", "new.example.org"}}, self.PAGE)
        self.assertEqual(len(problems), 2)
        self.assertIn("f: new.example.org is in no table", problems[0])
        self.assertIn("no code names b.example.org", problems[1])


if __name__ == "__main__":
    unittest.main()
