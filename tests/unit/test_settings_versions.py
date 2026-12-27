"""Older versions of settings.json: kept before a write, at most one a minute, the last KEEP,
put back by `drift settings restore`, named by `drift doctor` when the file does not parse.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import json
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import doctor  # noqa: E402
from drift_lib.registry import registry  # noqa: E402
from drift_lib import settings  # noqa: E402
from drift_lib.settings import keep_broken, keep_version, newest_good, restore, versions, write_settings  # noqa: E402

# In the past, so a version kept by `restore` (now) is the newest.
T0 = 1_700_000_000.0


def store(**groups):
    return json.dumps({"$version": 1, **groups}, indent=2) + "\n"


class Versions(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.folder = Path(self.tmp.name) / "versions"
        self.file = Path(self.tmp.name) / "settings.json"

    def kept(self):
        return [f.read_text() for f, _ in versions(self.folder)]

    def test_newest_first_within_one_second(self):
        # Three versions in the same second (a restore right after other writes): <stamp>.json,
        # <stamp>-1.json, … the last one kept is the newest, also past -9.
        for i in range(12):
            keep_version(store(driftTime={"n": i}), now=T0, folder=self.folder, gap=0)
        self.assertEqual([json.loads(t)["driftTime"]["n"] for t in self.kept()], list(range(11, -1, -1)))

    def test_keep(self):
        f = keep_version(store(driftTime={"seconds": True}), now=T0, folder=self.folder)
        self.assertTrue(f.exists())
        self.assertEqual(self.kept(), [store(driftTime={"seconds": True})])

    def test_one_a_minute(self):
        keep_version(store(a={"x": 1}), now=T0, folder=self.folder)
        # A slider drag: every step within the minute keeps nothing.
        for i in range(1, 6):
            self.assertIsNone(keep_version(store(a={"x": 1 + i}), now=T0 + i * 5, folder=self.folder))
        self.assertIsNotNone(keep_version(store(a={"x": 9}), now=T0 + 61, folder=self.folder))
        self.assertEqual(self.kept(), [store(a={"x": 9}), store(a={"x": 1})])

    def test_same_text_and_broken_text_are_not_kept(self):
        keep_version(store(a={}), now=T0, folder=self.folder)
        self.assertIsNone(keep_version(store(a={}), now=T0 + 120, folder=self.folder))
        self.assertIsNone(keep_version('{"a": ', now=T0 + 240, folder=self.folder))
        self.assertIsNone(keep_version("[]", now=T0 + 360, folder=self.folder))
        self.assertIsNone(keep_version("", now=T0 + 480, folder=self.folder))
        self.assertEqual(len(self.kept()), 1)

    def test_limit(self):
        for i in range(25):
            keep_version(store(a={"x": i}), now=T0 + i * 60, folder=self.folder, limit=20)
        kept = self.kept()
        self.assertEqual(len(kept), 20)
        self.assertEqual(kept[0], store(a={"x": 24}))
        self.assertEqual(kept[-1], store(a={"x": 5}))

    def test_python_writer_keeps_and_replaces_atomically(self):
        self.file.write_text(store(a={"x": 1}))
        self.file.chmod(0o640)
        inode = self.file.stat().st_ino
        self.assertTrue(write_settings({"a": {"x": 2}}, path=self.file, folder=self.folder))
        # A new file renamed over the old one: its mode kept, no temp file left.
        self.assertNotEqual(self.file.stat().st_ino, inode)
        self.assertEqual(self.file.stat().st_mode & 0o777, 0o640)
        self.assertEqual(sorted(p.name for p in self.file.parent.iterdir() if p.is_file()), [".lock", "settings.json"])
        self.assertEqual((self.file.parent / ".lock").read_text(), "")
        self.assertEqual(json.loads(self.file.read_text()), {"$version": 1, "a": {"x": 2}})
        self.assertEqual(self.kept(), [store(a={"x": 1})])
        # Nothing changes: nothing written, nothing kept.
        self.assertFalse(write_settings({"$version": 1, "a": {"x": 2}}, path=self.file, folder=self.folder))

    def run_restore(self, *rest):
        out = io.StringIO()
        with redirect_stdout(out):
            code = restore(list(rest), path=self.file, folder=self.folder)
        return code, out.getvalue()

    def test_restore_lists_and_puts_back(self):
        keep_version(store(a={"x": 1}), now=T0, folder=self.folder)
        keep_version(store(a={"x": 2}), now=T0 + 120, folder=self.folder)
        self.file.write_text(store(a={"x": 3}))
        code, out = self.run_restore()
        self.assertEqual(code, 0)
        self.assertIn(" 1  ", out)
        self.assertIn(" 2  ", out)
        code, out = self.run_restore("2")
        self.assertEqual(code, 0, out)
        self.assertEqual(self.file.read_text(), store(a={"x": 1}))
        # The file it replaced is the newest version now, so the restore can be undone.
        self.assertEqual(self.kept()[0], store(a={"x": 3}))
        code, _ = self.run_restore("1")
        self.assertEqual(self.file.read_text(), store(a={"x": 3}))

    def test_keep_broken_text(self):
        # `drift settings keep` with text the settings app refused to write over.
        with mock.patch.object(settings, "VERSIONS", self.folder):
            settings.open_settings({}, ["keep", '{"a": 1,'])
            settings.open_settings({}, ["keep", '{"a": 1,']) # the same text again: kept once
        self.assertEqual([f.read_text() for f in self.folder.glob("broken-*.txt")], ['{"a": 1,'])
        self.assertEqual(versions(self.folder), [])
        self.assertIsNone(keep_broken(store(a={}), folder=self.folder))
        self.assertIsNone(keep_broken("", folder=self.folder))

    def test_python_writer_keeps_a_broken_file_it_replaces(self):
        self.file.write_text('{"a": ')
        self.assertTrue(write_settings({"a": {"x": 2}}, path=self.file, folder=self.folder))
        self.assertEqual([f.read_text() for f in self.folder.glob("broken-*.txt")], ['{"a": '])

    def test_restore_json_lists_what_each_next_write_changed(self):
        # The settings app's earlier settings under Updates → Advanced.
        keep_version(store(a={"x": 1}, b={"y": 1}), now=T0, folder=self.folder)
        keep_version(store(a={"x": 2}, b={"y": 1}), now=T0 + 120, folder=self.folder)
        self.file.write_text(store(a={"x": 2}, b={"y": 2}, c={}))
        code, out = self.run_restore("--json")
        self.assertEqual(code, 0)
        listed = json.loads(out)
        self.assertEqual([(v["n"], v["good"], v["groups"], v["changed"]) for v in listed],
                         [(1, True, 2, ["b", "c"]), (2, True, 2, ["a"])])
        self.assertEqual(listed[1]["when"], int(T0))

    def test_restore_good(self):
        # The "Changes are not saved" row: the app's last read values when they parse,
        # else the newest good version; the broken file kept aside either way.
        keep_version(store(a={"x": 1}), now=T0, folder=self.folder)
        self.file.write_text('{"a": ')
        code, out = self.run_restore("good", json.dumps({"$version": 1, "a": {"x": 5}}))
        self.assertEqual(code, 0, out)
        self.assertEqual(json.loads(self.file.read_text()), {"$version": 1, "a": {"x": 5}})
        self.assertEqual([f.read_text() for f in self.folder.glob("broken-*.txt")], ['{"a": '])
        self.file.write_text('{"a": 2')
        for given in ([], ["not json"], ["[]"]):
            code, out = self.run_restore("good", *given)
            self.assertEqual(code, 0, out)
            self.assertEqual(self.file.read_text(), store(a={"x": 1}), given)
            self.file.write_text('{"a": 3')
        with redirect_stdout(io.StringIO()):
            self.assertEqual(restore(["good"], path=self.file, folder=Path(self.tmp.name) / "none"), 1)

    def test_restore_bad_number(self):
        keep_version(store(a={}), now=T0, folder=self.folder)
        for n in ("0", "2", "x"):
            code, out = self.run_restore(n)
            self.assertEqual(code, 2)
            self.assertIn("FAIL", out)

    def test_a_version_that_does_not_parse_is_a_failure_not_a_usage_error(self):
        keep_version(store(a={}), now=T0, folder=self.folder)
        versions(self.folder)[0][0].write_text("{")
        code, out = self.run_restore("1")
        self.assertEqual(code, 1, out)
        self.assertIn("does not parse", out)

    def test_restore_over_a_broken_file_keeps_it_aside(self):
        keep_version(store(a={"x": 1}), now=T0, folder=self.folder)
        self.file.write_text('{"a": ')
        code, out = self.run_restore("1")
        self.assertEqual(code, 0, out)
        self.assertEqual(self.file.read_text(), store(a={"x": 1}))
        self.assertEqual([f.read_text() for f in self.folder.glob("broken-*")], ['{"a": '])

    def test_broken_file_doctor_names_the_newest_good_version(self):
        keep_version(store(a={"x": 1}), now=T0, folder=self.folder)
        keep_version(store(a={"x": 2}), now=T0 + 120, folder=self.folder)
        # A version broken by hand is skipped.
        newest = versions(self.folder)[0][0]
        newest.write_text("{")
        self.assertEqual(newest_good(self.folder)[0], 2)
        self.file.write_text("{ not json")
        out = io.StringIO()
        with mock.patch.object(doctor, "DRIFT_SETTINGS", self.file), mock.patch.object(doctor, "VERSIONS", self.folder), \
                mock.patch.object(doctor, "newest_good", lambda folder=None: newest_good(self.folder)), redirect_stdout(out):
            doctor.check_settings(registry())
        self.assertIn("FAIL", out.getvalue())
        self.assertIn("unreadable", out.getvalue())
        self.assertIn("`drift settings restore 2`", out.getvalue())

    def test_broken_file_without_versions(self):
        self.assertIn("no good older version", doctor.good_version_hint(self.folder))


if __name__ == "__main__":
    unittest.main()
