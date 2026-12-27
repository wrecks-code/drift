"""`drift settings sync`: two machines (two sandbox settings files) and one bare git repo.
A shared key changed on one shows up on the other after its sync; machine keys stay where they are;
the newer change wins and a change on both sides is listed; the first machine seeds the second; a
sync that cannot fetch leaves settings.json alone; `drift settings restore 1` undoes a sync.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
sys.path.insert(0, str(BIN))
from drift_lib import sync as S  # noqa: E402
from drift_lib.settings import versions  # noqa: E402


class Machine:
    def __init__(self, base, name, url):
        self.dir = base / name
        self.dir.mkdir()
        self.file = self.dir / "settings.json"
        self.root = self.dir / "sync"
        self.name = name
        self.url = url
        self.clock = 1000.0

    def write(self, store):
        self.clock += 100
        self.file.write_text(json.dumps({"$version": 1, **store}))
        os.utime(self.file, (self.clock, self.clock))

    def edit(self, sid, key, value):
        d = self.read()
        d.setdefault(sid, {})[key] = value
        self.write({k: v for k, v in d.items() if k != "$version"})

    def read(self):
        return json.loads(self.file.read_text())

    def sync(self):
        self.clock += 100
        kw = dict(path=self.file, root=self.root, me=self.name, now=self.clock, apply_after=False)
        if not (self.root / "repo/.git").exists():
            return S.setup(self.url, **kw)
        return S.sync(**kw)


class Sync(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        base = Path(self.tmp.name)
        bare = base / "shared.git"
        subprocess.run(["git", "init", "-q", "--bare", "-b", "main", str(bare)], check=True)
        self.a = Machine(base, "machine-a", str(bare))
        self.b = Machine(base, "machine-b", str(bare))

    def test_shared_keys_travel_machine_keys_stay(self):
        self.a.write({"driftHypr": {"gapsOut": 13}, "driftDock": {"monitors": "focused"}, "driftIdle": {"lidClosed": "lock"}})
        self.assertEqual(self.a.sync(), 0)
        self.b.write({"driftDock": {"monitors": "all"}, "driftTime": {"showSeconds": True}})
        self.assertEqual(self.b.sync(), 0)
        # The first machine seeded the repo; the second took its shared keys and kept its own.
        self.assertEqual(self.b.read()["driftHypr"], {"gapsOut": 13})
        self.assertEqual(self.b.read()["driftDock"], {"monitors": "all"})
        self.assertNotIn("driftIdle", self.b.read())
        shared = json.loads((self.b.root / "repo" / S.FILE).read_text())
        self.assertNotIn("driftDock.monitors", shared)
        self.assertNotIn("driftIdle.lidClosed", shared)
        # The second's own shared key reaches the first.
        self.assertEqual(self.a.sync(), 0)
        self.assertEqual(self.a.read()["driftTime"], {"showSeconds": True})
        self.assertEqual(self.a.read()["driftDock"], {"monitors": "focused"})
        # A change later on one machine reaches the other; a key put back to its default too.
        self.b.edit("driftHypr", "gapsOut", 20)
        self.b.sync()
        self.a.sync()
        self.assertEqual(self.a.read()["driftHypr"], {"gapsOut": 20})
        d = self.a.read()
        del d["driftTime"]
        self.a.write({k: v for k, v in d.items() if k != "$version"})
        self.a.sync()
        self.b.sync()
        self.assertNotIn("driftTime", self.b.read())
        # A sync with nothing new changes nothing.
        before = self.b.file.read_text()
        self.assertEqual(self.b.sync(), 0)
        self.assertEqual(self.b.file.read_text(), before)

    def test_newest_wins_and_both_sides_are_listed(self):
        self.a.write({"driftHypr": {"gapsOut": 13}})
        self.a.sync()
        self.b.write({})
        self.b.sync()
        self.a.edit("driftHypr", "gapsOut", 14)
        self.b.clock = self.a.clock + 50
        self.b.edit("driftHypr", "gapsOut", 15)
        self.a.sync()
        self.b.sync()
        self.a.sync()
        self.assertEqual(self.a.read()["driftHypr"]["gapsOut"], 15)
        self.assertEqual(self.b.read()["driftHypr"]["gapsOut"], 15)
        conflicts = S.read_status(self.b.root).get("conflicts", [])
        self.assertEqual([(c["key"], c["mine"], c["theirs"], c["kept"]) for c in conflicts], [("driftHypr.gapsOut", 15, 14, "mine")])

    def test_restore_undoes_and_failure_leaves_settings(self):
        self.a.write({"driftHypr": {"gapsOut": 13}})
        self.a.sync()
        self.b.write({"driftHypr": {"gapsIn": 2}})
        before = self.b.file.read_text()
        self.b.sync()
        self.assertEqual(self.b.read()["driftHypr"], {"gapsIn": 2, "gapsOut": 13})
        kept = versions(self.b.dir / "versions")
        self.assertTrue(kept and kept[0][0].read_text() == before)
        # No repo to reach: settings.json stays, the status says why.
        self.a.edit("driftHypr", "gapsOut", 30)
        subprocess.run(["git", "-C", str(self.b.root / "repo"), "remote", "set-url", "origin", str(self.b.dir / "gone.git")], check=True)
        now = self.b.file.read_text()
        self.assertEqual(self.b.sync(), 1)
        self.assertEqual(self.b.file.read_text(), now)
        self.assertIn("fetch", S.read_status(self.b.root)["problem"])

    def test_use_the_other_or_keep(self):
        self.a.write({"driftHypr": {"gapsOut": 13}})
        self.a.sync()
        self.b.write({})
        self.b.sync()
        self.a.edit("driftHypr", "gapsOut", 14)
        self.b.clock = self.a.clock + 50
        self.b.edit("driftHypr", "gapsOut", 15)
        self.a.sync()
        self.b.sync()
        self.assertEqual(self.b.read()["driftHypr"]["gapsOut"], 15)
        # The other value here, dated now, so it goes to the repo and the conflict is off the list.
        self.b.clock += 100
        self.assertEqual(S.use_other("driftHypr.gapsOut", path=self.b.file, root=self.b.root, me="machine-b", now=self.b.clock, apply_after=False), 0)
        self.assertEqual(self.b.read()["driftHypr"]["gapsOut"], 14)
        self.assertEqual(S.read_status(self.b.root)["conflicts"], [])
        self.a.sync()
        self.assertEqual(self.a.read()["driftHypr"]["gapsOut"], 14)
        self.assertIsNone(S.forget("driftHypr.gapsOut", self.b.root))

    def test_not_set_up(self):
        self.a.write({})
        self.assertEqual(S.sync(path=self.a.file, root=self.a.root, apply_after=False), 3)


if __name__ == "__main__":
    unittest.main()
