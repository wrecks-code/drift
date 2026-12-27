"""The lock on settings.json and session.json: two writers that read, change and write the
file at the same time lose no key, and the lock names its holder for the QML side.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import multiprocessing
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import settings  # noqa: E402
from drift_lib.settings import drift_lock, lock_of, parse_store, write_settings  # noqa: E402

ROUNDS = 30


def writer(path, folder, name):
    """One writer the way every Python writer goes: read, change, write, all under the lock."""
    settings.GRACE = 0
    for i in range(ROUNDS):
        with drift_lock(lock_of(path)):
            store = parse_store(path.read_text()) if path.exists() else {}
            store.setdefault(name, {})[f"k{i}"] = i
            # Widen the window between read and write: without the lock the other one writes here.
            time.sleep(0.002)
            write_settings(store, path, folder)


def hold(lock, seconds):
    with drift_lock(lock):
        time.sleep(seconds)


class SettingsLock(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-settings-lock-")
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.file = self.dir / "settings.json"
        self.folder = self.dir / "versions"
        self.ctx = multiprocessing.get_context("fork")

    def test_two_concurrent_writers_lose_no_key(self):
        procs = [self.ctx.Process(target=writer, args=(self.file, self.folder, name)) for name in ("driftA", "driftB")]
        for p in procs:
            p.start()
        for p in procs:
            p.join(60)
            self.assertEqual(p.exitcode, 0)
        store = json.loads(self.file.read_text())
        for name in ("driftA", "driftB"):
            self.assertEqual(store[name], {f"k{i}": i for i in range(ROUNDS)})

    def test_the_lock_names_its_holder_while_held(self):
        lock = self.dir / ".lock"
        p = self.ctx.Process(target=hold, args=(lock, 0.6))
        p.start()
        self.addCleanup(p.join)
        deadline = time.time() + 5
        while time.time() < deadline and not (lock.exists() and lock.read_text().strip()):
            time.sleep(0.01)
        self.assertEqual(lock.read_text().strip(), str(p.pid))
        # A second writer waits for it.
        start = time.time()
        with mock.patch.object(settings, "GRACE", 0), drift_lock(lock):
            self.assertGreater(time.time() - start, 0.2)
            self.assertEqual(lock.read_text().strip(), str(os.getpid()))
        self.assertEqual(lock.read_text(), "")

    def test_held_twice_in_one_process(self):
        lock = self.dir / ".lock"
        with mock.patch.object(settings, "GRACE", 0), drift_lock(lock), drift_lock(lock):
            self.assertEqual(lock.read_text().strip(), str(os.getpid()))
        self.assertEqual(lock.read_text(), "")


if __name__ == "__main__":
    unittest.main()
