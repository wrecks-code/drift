"""drift-clip-share (parts/clipboard): text copied on one of two paired machines can be pasted on the
other. Two machines on 127.0.0.1: two temp homes, each with a headless sway and real wl-copy and
wl-paste of its own; no other address and never the session's clipboard.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import asyncio
import contextlib
from importlib.machinery import SourceFileLoader
import importlib.util
import json
import os
from pathlib import Path
import shutil
import socket
import ssl
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import testing  # noqa: E402

TOOL = ROOT / "parts/clipboard/drift-clip-share"
HINT = "x-kde-passwordManagerHint"
_HELP = subprocess.run(["wl-copy", "--help"], capture_output=True, text=True).stdout if shutil.which("wl-copy") else ""
SECRET_COPY = ["wl-copy", "--sensitive"] if "--sensitive" in _HELP else ["wl-copy", "--type", HINT]


def load_tool(home):
    """The helper as a module, its files in `home`."""
    keep = {k: os.environ.get(k) for k in ("DRIFT_HOME", "XDG_RUNTIME_DIR", "XDG_STATE_HOME")}
    os.environ.update(DRIFT_HOME=str(home), XDG_RUNTIME_DIR=str(home))
    os.environ.pop("XDG_STATE_HOME", None)
    for name in [n for n in sys.modules if n == "drift_lib.paths"]:
        del sys.modules[name]
    try:
        loader = SourceFileLoader("clip_share", str(TOOL))
        mod = importlib.util.module_from_spec(importlib.util.spec_from_loader("clip_share", loader))
        loader.exec_module(mod)
        return mod
    finally:
        for k, v in keep.items():
            os.environ.pop(k, None) if v is None else os.environ.__setitem__(k, v)


def free_port():
    with socket.create_server(("127.0.0.1", 0)) as s:
        return s.getsockname()[1]


def wait_for(check, seconds=15):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        value = check()
        if value:
            return value
        time.sleep(0.02)
    return check()


class Machine:
    """One home with its own compositor. Every program it starts gets this environment, whose
    Wayland socket and runtime folder are inside the home."""

    def __init__(self, port, args):
        self.env = {**os.environ, **dict(a.split("=", 1) for a in args)}
        self.home = Path(self.env["HOME"])
        self.env.update(DRIFT_HOME=str(self.home), XDG_RUNTIME_DIR=str(self.home / "run"), XDG_STATE_HOME=str(self.home / ".local/state"),
                        DRIFT_CLIP_SHARE_LOOPBACK="127.0.0.1", DRIFT_CLIP_SHARE_PORT=str(port))
        (self.home / "run").mkdir(mode=0o700)
        # Not the session's display, whatever temp_home may do one day.
        assert self.env["WAYLAND_DISPLAY"].startswith((str(self.home) + "/", "/tmp/drift-wl-")), self.env["WAYLAND_DISPLAY"]
        self.key = self.home / ".local/state/drift/clipboard/share.json"
        self.service = None
        self.log = open(self.home / "service.log", "w+")

    def tool(self, *args):
        return subprocess.Popen([str(TOOL), *args], env=self.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

    def start(self):
        self.service = subprocess.Popen([str(TOOL)], env=self.env, stdin=subprocess.DEVNULL, stderr=self.log)

    def end(self):
        if self.service:
            self.service.terminate()
            self.service.wait(10)
            self.service = None

    def connected(self):
        try:
            return json.loads((self.home / "run/drift/clip-share/status.json").read_text())["connected"]
        except (OSError, ValueError):
            return False

    def copy(self, text, argv=("wl-copy", "--type", "text/plain;charset=utf-8")):
        subprocess.run(argv, input=text.encode(), env=self.env, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def paste(self):
        p = subprocess.run(["wl-paste", "--no-newline", "--type", "text"], env=self.env, capture_output=True)
        return p.stdout.decode() if p.returncode == 0 else None

    def close(self):
        if self.service and self.service.poll() is not None:
            self.service = None
        self.end()
        subprocess.run(["wl-copy", "--clear"], env=self.env, stderr=subprocess.DEVNULL)
        self.log.close()


@contextlib.contextmanager
def machines():
    port = free_port()
    with testing.temp_home({}, compositor=True) as a, testing.temp_home({}, compositor=True) as b:
        one, two = Machine(port, a), Machine(port, b)
        try:
            yield one, two
        finally:
            one.close()
            two.close()


def pair(one, two):
    """`one` shows the code, `two` types it; the code."""
    show = one.tool("show")
    code = json.loads(show.stdout.readline())["code"]
    out = two.tool("join").communicate(code.lower().replace("-", " ") + "\n", timeout=30)[0]
    rest = show.communicate(timeout=30)[0]
    assert "paired" in json.loads(out) and "paired" in json.loads(rest), (out, rest)
    return code


@unittest.skipUnless(shutil.which("sway") and shutil.which("wl-copy"), "sway or wl-clipboard missing (drift deps)")
class Sharing(unittest.TestCase):
    def up(self, *both):
        for m in both:
            m.start()
        self.assertTrue(wait_for(lambda: all(m.connected() for m in both)), "not connected")
        # wl-paste --watch reports what is in the clipboard only once it is up itself.
        time.sleep(0.3)

    def arrives(self, text, there):
        self.assertTrue(wait_for(lambda: there.paste() == text), f"{len(text)} characters did not arrive")

    def test_sharing(self):
        with machines() as (one, two):
            code = pair(one, two)
            for m in (one, two):
                self.assertEqual(m.key.stat().st_mode & 0o777, 0o600)
            self.up(one, two)

            for there, here, text in ((two, one, "from one"), (one, two, "from two"), (two, one, "Grüße, 日本語, 🐕‍🦺 שלום\n\ttab\r\nend\n"),
                                      (one, two, "ä" * 500_000)):
                here.copy(text)
                self.arrives(text, there)

            # Quick copies one after the other: the last one stays on both, and nothing goes round.
            for i in range(8):
                one.copy(f"quick {i}")
            self.arrives("quick 7", two)
            time.sleep(1)
            self.assertEqual((one.paste(), two.paste()), ("quick 7", "quick 7"))
            changes = subprocess.Popen(["wl-paste", "--watch", "echo", "x"], env=one.env, stdout=subprocess.PIPE)
            time.sleep(1.5)
            changes.terminate()
            self.assertEqual(changes.communicate()[0].count(b"x"), 1, "the clipboard goes on changing")

            # What stays: a password manager's copy, and text over the limit.
            one.copy("hunter2-secret", SECRET_COPY)
            time.sleep(1)
            self.assertEqual(two.paste(), "quick 7")
            one.copy("z" * ((1 << 20) + 1))
            time.sleep(1)
            self.assertEqual(two.paste(), "quick 7")
            one.copy("after both")
            self.arrives("after both", two)

            # Away and back, each side once; what was copied meanwhile stays where it is.
            for gone, here, text in ((two, one, "while two is away"), (one, two, "while one is away")):
                gone.end()
                self.assertTrue(wait_for(lambda: not here.connected()))
                here.copy(text)
                gone.start()
                self.assertTrue(wait_for(lambda: one.connected() and two.connected(), 40))
                time.sleep(0.5)
                self.assertNotEqual(gone.paste(), text)
                here.copy("back again")
                self.arrives("back again", gone)
                here.copy(text)
                self.arrives(text, gone)

            # The logs name no content, code or key.
            for m in (one, two):
                log = (m.home / "service.log").read_text()
                for word in ("from one", "quick", "secret", "is away", code, json.loads(m.key.read_text())["key"]):
                    self.assertNotIn(word, log)
                self.assertNotIn("Traceback", log)

            # Unpairing on one side (systemd's stop is SIGTERM) unpairs the other.
            subprocess.run([str(TOOL), "unpair"], env=two.env, check=True)
            two.end()
            self.assertEqual(one.service.wait(10), 0)
            self.assertFalse(one.key.exists() or two.key.exists())
            one.service = None

    def test_strangers(self):
        """A running listener: whoever has no key or another one gets no byte of content, and the
        paired machine is served all the while."""
        with machines() as (one, two):
            pair(one, two)
            keys = json.loads(two.key.read_text())
            port = int(one.env["DRIFT_CLIP_SHARE_PORT"])
            mod = load_tool(two.home)
            self.up(one, two)

            def attempt(ctx):
                """What a client with `ctx` reads while text is copied; None when it is refused."""
                try:
                    with socket.create_connection(("127.0.0.1", port), 5) as raw, ctx.wrap_socket(raw) as tls:
                        one.copy("private words")
                        return tls.recv(100) or None
                except OSError:
                    return None
            no_key = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
            no_key.check_hostname, no_key.verify_mode = False, ssl.CERT_NONE
            for ctx in (no_key, mod.client_context(keys["id"], b"x" * 32), mod.client_context("other", bytes.fromhex(keys["key"])),
                        mod.client_context("pair", bytes.fromhex(keys["key"]))):
                self.assertIsNone(attempt(ctx))

            # Garbage, and more silent connections than may wait: closed, the service goes on.
            with socket.create_connection(("127.0.0.1", port), 5) as raw:
                raw.sendall(os.urandom(4000))
                raw.settimeout(10)
                with contextlib.suppress(ConnectionError):
                    self.assertNotIn(b"private", raw.recv(4000))
            silent = [socket.create_connection(("127.0.0.1", port), 5) for _ in range(12)]
            time.sleep(0.5)
            closed = 0
            for s in silent:
                s.setblocking(False)
                try:
                    closed += s.recv(1) == b""
                except BlockingIOError:
                    pass
                except ConnectionError:
                    closed += 1
                s.close()
            self.assertEqual(closed, 12 - mod.PENDING)
            self.assertTrue(one.connected() and two.connected())
            one.copy("still here")
            self.arrives("still here", two)

    def test_replay(self):
        """What went over the wire, sent again, is no connection: a relay records one side."""
        with machines() as (one, two):
            pair(one, two)
            port = int(one.env["DRIFT_CLIP_SHARE_PORT"])
            relay = socket.create_server(("127.0.0.1", 0))
            two.env["DRIFT_CLIP_SHARE_PORT"] = str(relay.getsockname()[1])
            recorded = bytearray()

            def pump(source, sink, keep):
                with contextlib.suppress(OSError):
                    while data := source.recv(65536):
                        if keep:
                            recorded.extend(data)
                        sink.sendall(data)

            one.start()
            two.start()
            relay.settimeout(15)
            near = relay.accept()[0]
            self.assertTrue(wait_for(lambda: (one.home / "run/drift/clip-share/status.json").exists()))
            time.sleep(0.5)
            far = socket.create_connection(("127.0.0.1", port), 5)
            for args in ((near, far, True), (far, near, False)):
                threading.Thread(target=pump, args=args, daemon=True).start()
            self.assertTrue(wait_for(lambda: one.connected() and two.connected()))
            time.sleep(0.3)
            two.copy("words to record")
            self.arrives("words to record", one)
            self.assertNotIn(b"words to record", bytes(recorded))
            one.copy("newer words")
            self.arrives("newer words", two)
            two.end()
            near.close()
            far.close()
            relay.close()
            self.assertTrue(wait_for(lambda: not one.connected()))
            with socket.create_connection(("127.0.0.1", port), 5) as raw, contextlib.suppress(ConnectionError):
                raw.sendall(bytes(recorded))
                raw.settimeout(10)
                while raw.recv(4096):
                    pass
            time.sleep(0.5)
            self.assertFalse(one.connected())
            self.assertEqual(one.paste(), "newer words")

    def test_pairing_refuses(self):
        """A wrong code gets nothing and leaves the right one good; a used one is worth nothing."""
        with machines() as (one, two):
            show = one.tool("show")
            code = json.loads(show.stdout.readline())["code"]

            def join(text):
                p = two.tool("join")
                return json.loads(p.communicate(text + "\n", timeout=30)[0]), p.returncode
            wrong = code[:-4] + ("AAAA" if code[-4:] != "AAAA" else "BBBB")
            for text, why in ((wrong, "did not accept"), (code[:-5], "not a complete code"), ("nonsense!", "not a complete code"),
                              ("YCUAA" + code.replace("-", "")[5:], "another network")):
                answer, status = join(text)
                self.assertIn(why, answer["failed"])
                self.assertEqual(status, 1)
            self.assertFalse(one.key.exists() or two.key.exists())
            self.assertIn("paired", join(code)[0])
            show.communicate(timeout=30)
            two.key.unlink()
            self.assertIn("failed", join(code)[0])
            one.start()
            self.assertIn("failed", join(code)[0])


@unittest.skipUnless(shutil.which("sway") and shutil.which("wl-copy") and shutil.which("qs"), "sway, wl-clipboard or qs missing (drift deps)")
class Page(unittest.TestCase):
    def test_page(self):
        """The settings page with the real helper against peer.py (tests/qml/clipboard/page.qml).
        DRIFT_SHOT=<folder>: its pictures."""
        with tempfile.TemporaryDirectory(prefix="drift-clipshare-") as tmp, testing.temp_home({}, compositor=True) as args:
            m = Machine(free_port(), args)
            for f in (ROOT / "surfaces/settings").iterdir():
                if f.name != "shell.qml":
                    os.symlink(f.resolve(), Path(tmp) / f.name)
            for f, name in (("clipboard/page.qml", "shell.qml"), ("TestRun.qml", "TestRun.qml"), ("Shot.qml", "Shot.qml")):
                shutil.copy(ROOT / "tests/qml" / f, Path(tmp) / name)
            os.symlink(TOOL, m.home / ".local/bin/drift-clip-share")
            env = {**m.env, "DRIFT_CLIP_PEER": str(ROOT / "tests/qml/clipboard/peer.py")}
            try:
                out = subprocess.run(["qs", "-p", str(Path(tmp) / "shell.qml")], env=env, text=True, timeout=90,
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT).stdout
            finally:
                m.close()
        self.assertRegex(out, r"DRIFT-TEST RESULT pass=9 fail=0", out[-3000:])
        self.assertNotRegex(out, testing.HEADLESS_ERRORS + "|Traceback")


class Logic(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="drift-clip-share-")
        self.addCleanup(self.tmp.cleanup)
        self.mod = load_tool(self.tmp.name)

    def test_code(self):
        secret = bytes(range(11))
        code = self.mod.make_code("192.168.4.20", secret)
        self.assertRegex(code, r"^([A-Z2-7]{4}-){5}[A-Z2-7]{4}$")
        for typed in (code, code.lower(), code.replace("-", ""), f" {code.replace('-', ' ')} "):
            self.assertEqual(self.mod.read_code(typed), ("192.168.4.20", secret))
        for typed in ("", code[:-1], code + "AAAAAAAA", "ü" * 24, "1" * 24):
            self.assertIsNone(self.mod.read_code(typed))

    def test_key_file(self):
        pair = {"id": "a", "key": "00" * 32, "role": "dial", "address": "192.168.4.20", "name": "study"}
        self.mod.save(pair)
        self.assertEqual(self.mod.KEYFILE.stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.mod.load(), pair)
        self.mod.KEYFILE.chmod(0o644)
        self.assertIsNone(self.mod.load())
        self.mod.KEYFILE.chmod(0o600)
        for text in ("", "[]", "{}", json.dumps({**pair, "key": "00"}), json.dumps({**pair, "role": "x"})):
            self.mod.KEYFILE.write_text(text)
            self.assertIsNone(self.mod.load())

    def test_loopback_only_for_tests(self):
        """The tests' address can't be used to listen anywhere else."""
        keep = os.environ.get("DRIFT_CLIP_SHARE_LOOPBACK")
        self.addCleanup(lambda: os.environ.pop("DRIFT_CLIP_SHARE_LOOPBACK", None) if keep is None else None)
        for value, good in (("127.0.0.1", True), ("0.0.0.0", False), ("192.168.4.20", False)):
            os.environ["DRIFT_CLIP_SHARE_LOOPBACK"] = value
            self.assertEqual(self.mod.home_network() is not None, good, value)

    def test_a_server_with_a_certificate_is_no_peer(self):
        """Somebody at the paired address who offers a certificate instead of proving the key."""
        cert, key = Path(self.tmp.name) / "c.pem", Path(self.tmp.name) / "k.pem"
        if not shutil.which("openssl"):
            self.skipTest("openssl missing")
        subprocess.run(["openssl", "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes", "-keyout", key,
                        "-out", cert, "-days", "2", "-subj", "/CN=x"], check=True, capture_output=True)

        async def run():
            ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            ctx.load_cert_chain(cert, key)
            server = await asyncio.start_server(lambda r, w: None, "127.0.0.1", 0, ssl=ctx)
            self.mod.PORT = server.sockets[0].getsockname()[1]
            with self.assertRaises(ssl.SSLError):
                await self.mod.dial("127.0.0.1", self.mod.client_context("a", b"k" * 32))
            server.close()
        asyncio.run(run())

    def test_a_long_message_ends_the_connection(self):
        async def run():
            reader = asyncio.StreamReader()
            reader.feed_data(b"T" + struct.pack(">I", self.mod.LIMIT + 1))
            with self.assertRaises(ValueError):
                await self.mod.receive(reader, self.mod.LIMIT)
        asyncio.run(run())

    def test_apply(self):
        spec = importlib.util.spec_from_file_location("clip_apply", ROOT / "parts/clipboard/apply.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        values = {"maxItems": 250, "leaveOutPasswords": True}
        self.assertIsNone(mod.generate({**values, "sharing": False}, None)["clip-share-on"])
        self.assertTrue(mod.generate({**values, "sharing": True}, None)["clip-share-on"])
        mod.off_ids = lambda: []
        self.assertEqual(mod.units({"sharing": True}), [("enable", mod.UNIT), ("start", mod.UNIT)])
        self.assertEqual(mod.units({"sharing": False}), [("stop", mod.UNIT)])
        mod.off_ids = lambda: ["clipboard"]
        self.assertEqual(mod.units({"sharing": True}), [("stop", mod.UNIT)])


if __name__ == "__main__":
    unittest.main()
