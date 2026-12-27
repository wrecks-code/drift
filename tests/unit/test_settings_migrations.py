"""Key migrations: a part's `migrations` list in part.json (rename, move to another store, value
map, removal), run by `drift migrate` once and idempotent, checked by `drift lint`; `drift doctor`
names keys no part reads and `drift settings prune` removes them. Fixtures only: no real part's keys.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import copy
import io
import json
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import doctor, migrate, settings  # noqa: E402
from drift_lib.settings import (declared_migrations, migration_problems, migration_shape, pending_migrations,  # noqa: E402
                                prune, run_migrations, unread_keys, versions)


def reg(*parts):
    """A registry of fixture parts: (id, store, migrations[, kind])."""
    ps = [dict(id=i, store=s, kind=(k[0] if k else "widget"), name=i, what=i, **({"migrations": m} if m is not None else {}))
          for i, s, m, *k in parts]
    return {"core": dict(id="style", store="driftStyle", kind="core", name="s", what="s"), "parts": ps}


# The keys each fixture store is read with (what part_keys gives for real parts).
KNOWN = {
    "driftStyle": {"font"},
    "driftClock": {"display", "format", "seconds"},
    "driftRegion": {"latitude", "longitude", "fahrenheit"},
    "driftNight": {"nightTemp"},
}

CLOCK = [
    {"from": "showSeconds", "to": "seconds"},
    {"from": "format", "values": {"dms": "host", "24": "long"}},
    {"from": "compact", "to": "display", "values": {"true": "compact", "false": "full"}},
    {"from": "legacy", "removed": True},
]
NIGHT = [
    {"from": "latitude", "to": "driftRegion.latitude"},
    {"from": "longitude", "to": "driftRegion.longitude"},
]
REGION = [
    {"from": "driftServices.useFahrenheit", "to": "fahrenheit"},
]
REG = reg(("clock", "driftClock", CLOCK), ("nightLight", "driftNight", NIGHT), ("region", "driftRegion", REGION, "page"))

OLD = {
    "$version": 1,
    "driftClock": {"showSeconds": True, "format": "dms", "compact": "true", "legacy": 3},
    "driftNight": {"nightTemp": 4000, "latitude": 41.9, "longitude": 12.5},
    "driftServices": {"useFahrenheit": True, "appIdSubstitutions": []},
}


def migrated(store=OLD, r=REG):
    s = copy.deepcopy(store)
    return s, run_migrations(s, declared_migrations(r))


class Run(unittest.TestCase):
    def test_rename(self):
        s, done = migrated()
        self.assertEqual(s["driftClock"]["seconds"], True)
        self.assertNotIn("showSeconds", s["driftClock"])
        self.assertIn("driftClock.showSeconds -> driftClock.seconds", done)

    def test_move_to_another_store(self):
        s, _ = migrated()
        self.assertEqual(s["driftRegion"], {"latitude": 41.9, "longitude": 12.5, "fahrenheit": True})
        self.assertEqual(s["driftNight"], {"nightTemp": 4000})

    def test_move_into_own_store_from_another(self):
        s, _ = migrated()
        self.assertEqual(s["driftServices"], {"appIdSubstitutions": []})

    def test_value_map_same_key(self):
        s, done = migrated()
        self.assertEqual(s["driftClock"]["format"], "host")
        self.assertIn('driftClock.format: "dms" -> "host"', done)

    def test_value_map_on_rename_and_text_lookup(self):
        # "true" as text and true as JSON both hit the map's "true".
        s, _ = migrated()
        self.assertEqual(s["driftClock"]["display"], "compact")
        s, _ = migrated({"driftClock": {"compact": False}})
        self.assertEqual(s["driftClock"]["display"], "full")

    def test_a_star_takes_every_other_text(self):
        r = reg(("clock", "driftClock", [{"from": "monitor", "to": "display", "values": {"": "focused", "*": ["*"]}}]))
        for old, new in (("", "focused"), ("Any Model", ["Any Model"]), (3, 3)):
            s, _ = migrated({"driftClock": {"monitor": old}}, r)
            self.assertEqual(s["driftClock"]["display"], new)

    def test_unmapped_value_carries_over(self):
        s, _ = migrated({"driftClock": {"format": "custom"}})
        self.assertEqual(s["driftClock"]["format"], "custom")

    def test_removed(self):
        s, done = migrated()
        self.assertNotIn("legacy", s["driftClock"])
        self.assertIn("driftClock.legacy removed", done)

    def test_second_run_changes_nothing(self):
        s, done = migrated()
        self.assertTrue(done)
        again = copy.deepcopy(s)
        self.assertEqual(run_migrations(again, declared_migrations(REG)), [])
        self.assertEqual(again, s)

    def test_new_key_already_set_wins(self):
        s, done = migrated({"driftClock": {"showSeconds": False, "seconds": True}})
        self.assertEqual(s["driftClock"], {"seconds": True})
        self.assertIn("driftClock.showSeconds dropped, driftClock.seconds is already set", done)

    def test_emptied_store_goes(self):
        s, _ = migrated({"driftNight": {"latitude": 1}})
        self.assertNotIn("driftNight", s)

    def test_chain_declared_in_any_order(self):
        # b -> c in one part, a -> b in a later one: one run still ends at c.
        r = reg(("one", "driftOne", [{"from": "b", "to": "c"}]), ("two", "driftTwo", [{"from": "a", "to": "driftOne.b"}]))
        s, _ = migrated({"driftTwo": {"a": 1}}, r)
        self.assertEqual(s, {"driftOne": {"c": 1}})

    def test_nothing_to_do(self):
        s, done = migrated({"driftClock": {"seconds": True}})
        self.assertEqual(done, [])
        self.assertEqual(s, {"driftClock": {"seconds": True}})

    def test_keep_copies_and_leaves_the_old_key(self):
        # A setting split in two: the new key starts from the old one's value, the old one stays.
        r = reg(("clock", "driftClock", [{"from": "format", "to": "seconds", "keep": True, "values": {"dms": "host"}}]))
        s, done = migrated({"driftClock": {"format": "dms"}}, r)
        self.assertEqual(s["driftClock"], {"format": "dms", "seconds": "host"})
        self.assertEqual(done, ['driftClock.format copied to driftClock.seconds ("dms" -> "host")'])
        again = copy.deepcopy(s)
        self.assertEqual(run_migrations(again, declared_migrations(r)), [], "a second run changes nothing")
        s, done = migrated({"driftClock": {"format": "dms", "seconds": "own"}}, r)
        self.assertEqual((s["driftClock"]["seconds"], done), ("own", []), "a value set already stays")
        s, done = migrated({"driftClock": {"seconds": "own"}}, r)
        self.assertEqual(done, [])

    def test_list_turns_comma_text_into_an_array(self):
        # Lists are arrays; the comma text of before converts once, the rest stays.
        r = reg(("clock", "driftClock", [{"from": "format", "list": True}]))
        cases = [(" a, b ,, c ", ["a", "b", "c"]), (",", []), ('["sda1", "nvme0n1p2"]', ["sda1", "nvme0n1p2"])]
        for before, after in cases:
            with self.subTest(before=before):
                s, done = migrated({"driftClock": {"format": before}}, r)
                self.assertEqual(s["driftClock"]["format"], after)
                self.assertEqual(len(done), 1)
                self.assertEqual(run_migrations(s, declared_migrations(r)), [], "a second run changes nothing")
        for kept in ("", ["x, y"], []):
            with self.subTest(kept=kept):
                s, done = migrated({"driftClock": {"format": kept}}, r)
                self.assertEqual((s["driftClock"]["format"], done), (kept, []))

    def test_a_list_after_a_move_and_beside_a_pin(self):
        r = reg(("clock", "driftClock", [{"from": "old", "to": "format"}, {"from": "format", "list": True}, {"from": "format", "pin": ["de"]}]))
        s, _ = migrated({"driftClock": {"old": "de,us"}}, r)
        self.assertEqual(s["driftClock"], {"format": ["de", "us"]})
        self.assertEqual(migration_problems(declared_migrations(r), KNOWN), [])


class Lint(unittest.TestCase):
    def problems(self, r):
        return migration_problems(declared_migrations(r), KNOWN)

    def test_fixtures_are_clean(self):
        self.assertEqual(self.problems(REG), [])

    def test_shape(self):
        p = {"store": "driftClock"}
        self.assertIn("unknown fields", migration_shape({"from": "a", "into": "b"}, p))
        self.assertIn("needs `from`", migration_shape({"to": "b"}, p))
        self.assertIn("needs `to`", migration_shape({"from": "a"}, p))
        self.assertIn("alone", migration_shape({"from": "a", "removed": True, "to": "b"}, p))
        self.assertIn("`values` is an object", migration_shape({"from": "a", "values": ["x"]}, p))
        self.assertIn('with "*" needs `to`', migration_shape({"from": "a", "values": {"*": ["*"]}}, p))
        self.assertIn("<store>.<key>", migration_shape({"from": "a", "to": "driftClock.b"}, {}))
        self.assertEqual(migration_shape({"from": "driftX.a", "to": "driftClock.b"}, {}), "")
        self.assertIn("`keep: true` needs `to`", migration_shape({"from": "a", "keep": True, "values": {}}, p))
        self.assertIn("`keep: true` needs `to`", migration_shape({"from": "a", "to": "a", "keep": True}, p))
        self.assertEqual(migration_shape({"from": "a", "to": "b", "keep": True}, p), "")
        self.assertEqual(migration_shape({"from": "a", "list": True}, p), "")
        self.assertIn("`list: true` goes alone", migration_shape({"from": "a", "to": "b", "list": True}, p))
        self.assertIn("`list: true` goes alone", migration_shape({"from": "a", "list": False}, p))

    def test_a_kept_old_key_may_still_be_read(self):
        r = reg(("clock", "driftClock", [{"from": "format", "to": "seconds", "keep": True}]))
        self.assertEqual(self.problems(r), [])

    def test_new_key_must_be_read(self):
        out = self.problems(reg(("clock", "driftClock", [{"from": "old", "to": "secs"}])))
        self.assertTrue(any("driftClock.secs is not a key" in o for o in out), out)

    def test_old_key_must_be_gone(self):
        out = self.problems(reg(("clock", "driftClock", [{"from": "format", "removed": True}])))
        self.assertTrue(any("format is still read" in o for o in out), out)

    def test_loop(self):
        out = self.problems(reg(("clock", "driftClock", [{"from": "a", "to": "b"}, {"from": "b", "to": "a"}])))
        self.assertTrue(any("loop" in o for o in out), out)

    def test_chain_ending_at_a_read_key_is_fine(self):
        self.assertEqual(self.problems(reg(("clock", "driftClock", [{"from": "a", "to": "b"}, {"from": "b", "to": "seconds"}]))), [])

    def test_value_map_that_maps_its_own_result(self):
        out = self.problems(reg(("clock", "driftClock", [{"from": "format", "values": {"a": "b", "b": "c"}}])))
        self.assertTrue(any("mapped and a result" in o for o in out), out)

    def test_a_list_on_a_key_that_is_not_read(self):
        out = self.problems(reg(("clock", "driftClock", [{"from": "gone", "list": True}])))
        self.assertTrue(any("list step on a key that is not read" in o for o in out), out)

    def test_declared_twice(self):
        out = self.problems(reg(("clock", "driftClock", [{"from": "x", "removed": True}]),
                                ("other", "driftOther", [{"from": "driftClock.x", "removed": True}])))
        self.assertTrue(any("declared twice" in o for o in out), out)

    def test_real_parts_pass(self):
        from drift_lib.registry import registry
        r = registry()
        self.assertEqual(migration_problems(declared_migrations(r), settings.part_keys(r)), [])


class Unread(unittest.TestCase):
    def test_keys_and_groups_no_part_reads(self):
        store = {"$version": 1, "driftClock": {"seconds": True, "tick": 1}, "driftGone": {"x": 1}}
        self.assertEqual(unread_keys(store, KNOWN), ["driftClock.tick", "driftGone"])

    def test_pending_old_keys_are_not_unread(self):
        store = {"driftClock": {"showSeconds": True}, "driftServices": {"useFahrenheit": True}}
        known = dict(KNOWN, driftServices={"appIdSubstitutions"})
        self.assertEqual(unread_keys(store, known, declared_migrations(REG)), [])

    def test_unparsed_drop_in_is_not_checked(self):
        self.assertEqual(unread_keys({"widget:mine": {"anything": 1}}, {"widget:mine": None}), [])

    def test_real_part_keys(self):
        from drift_lib.registry import registry
        keys = settings.part_keys(registry())
        self.assertIn("display", keys["driftTime"])
        self.assertEqual(keys["driftServices"], {"appIdSubstitutions"})

    def test_real_time_bar_default_is_24h(self):
        from drift_lib.registry import registry
        s = {"driftTime": {"format": "host", "showSeconds": True}}
        run_migrations(s, declared_migrations(registry()))
        self.assertEqual(s["driftTime"], {"showSeconds": True})
        self.assertEqual(s["driftRegion"], {"timeFormat": "HH:mm"})

    def test_real_time_format_moves_to_region(self):
        """the Time widget's format is the time format of all of Drift, on Region & Location."""
        from drift_lib.registry import registry
        s = {"driftTime": {"format": "h:mm AP"}, "driftRegion": {"holidays": "off"}}
        run_migrations(s, declared_migrations(registry()))
        self.assertNotIn("driftTime", s)
        self.assertEqual(s["driftRegion"], {"holidays": "off", "timeFormat": "h:mm AP"})

    def test_real_corner_rounding_keeps_its_value(self):
        """Appearance's "Corner rounding" is stored as cornerRounding, no longer cornerRadius."""
        from drift_lib.registry import registry
        s = {"driftStyle": {"cornerRadius": 40, "font": "Inter"}}
        run_migrations(s, declared_migrations(registry()))
        self.assertEqual(s["driftStyle"], {"cornerRounding": 40, "font": "Inter"})


class FileCase(unittest.TestCase):
    """A settings.json in a temporary folder; versions are kept there too."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.file = self.dir / "settings.json"
        self.versions = self.dir / "versions"
        self.write(OLD)
        known = dict(KNOWN, driftServices={"appIdSubstitutions"})
        for target in (settings, doctor):
            p = mock.patch.object(target, "known_keys", lambda reg, widgets=None: known)
            p.start()
            self.addCleanup(p.stop)

    def write(self, store):
        self.file.write_text(json.dumps(store, indent=2) + "\n")

    def read(self):
        return json.loads(self.file.read_text())

    def run_quiet(self, f, *a, **kw):
        out = io.StringIO()
        with redirect_stdout(out):
            r = f(*a, **kw)
        return r, out.getvalue()


class Files(FileCase):
    """`drift migrate`'s step, `drift settings prune` and the doctor report."""

    def test_migrate_writes_once_and_keeps_the_file_before(self):
        before = self.file.read_text()
        _, out = self.run_quiet(migrate.key_migrations, REG, self.file, self.versions)
        self.assertIn("driftClock.showSeconds -> driftClock.seconds", out)
        self.assertEqual(self.read()["driftClock"], {"seconds": True, "format": "host", "display": "compact"})
        self.assertEqual([f.read_text() for f, _ in versions(self.versions)], [before])
        after = self.file.read_text()
        _, out = self.run_quiet(migrate.key_migrations, REG, self.file, self.versions)
        self.assertEqual(out, "", "a migration with nothing to do says nothing")
        self.assertEqual(self.file.read_text(), after)
        self.assertEqual(len(versions(self.versions)), 1)

    def test_doctor_names_pending_and_unread_keys(self):
        self.write(dict(OLD, driftGone={"x": 1}, driftNight={"nightTemp": 1, "tick": 2, "latitude": 1}))
        with mock.patch.object(doctor, "DRIFT_SETTINGS", self.file), mock.patch.object(doctor, "DRIFT_CONFIG", self.dir):
            _, out = self.run_quiet(doctor.check_settings, REG)
        pending = next(l for l in out.splitlines() if "old keys a part has" in l)
        self.assertIn("driftClock.showSeconds -> driftClock.seconds", pending)
        self.assertIn("driftNight.latitude -> driftRegion.latitude", pending)
        unread = next(l for l in out.splitlines() if "no part reads" in l)
        self.assertIn("driftNight.tick, driftGone", unread)
        self.assertNotIn("showSeconds", unread)
        self.assertIn("drift settings prune", unread)

    def test_doctor_quiet_on_a_clean_store(self):
        self.write({"$version": 1, "driftClock": {"seconds": True}})
        with mock.patch.object(doctor, "DRIFT_SETTINGS", self.file), mock.patch.object(doctor, "DRIFT_CONFIG", self.dir):
            _, out = self.run_quiet(doctor.check_settings, REG)
        self.assertNotIn("WARN", out)

    def test_prune_dry_run_writes_nothing(self):
        self.write(dict(OLD, driftGone={"x": 1}))
        before = self.file.read_text()
        code, out = self.run_quiet(prune, ["--dry-run"], REG, self.file, self.versions)
        self.assertEqual(code, 0)
        self.assertIn("remove   driftGone", out)
        self.assertEqual(self.file.read_text(), before)

    def test_prune_migrates_then_removes(self):
        self.write(dict(OLD, driftGone={"x": 1}, driftNight={"nightTemp": 1, "tick": 2}))
        before = self.file.read_text()
        code, out = self.run_quiet(prune, [], REG, self.file, self.versions)
        self.assertEqual(code, 0)
        s = self.read()
        self.assertNotIn("driftGone", s)
        self.assertEqual(s["driftNight"], {"nightTemp": 1})
        self.assertEqual(s["driftClock"]["seconds"], True)
        self.assertEqual([f.read_text() for f, _ in versions(self.versions)], [before])
        code, out = self.run_quiet(prune, [], REG, self.file, self.versions)
        self.assertIn("every key is read", out)

    def test_pending_lists_without_changing(self):
        s = copy.deepcopy(OLD)
        self.assertTrue(pending_migrations(s, declared_migrations(REG)))
        self.assertEqual(s, OLD)


# A numbered step, as every step written after it carries.
STEPPED = reg(("clock", "driftClock", CLOCK + [{"from": "tick", "to": "seconds", "step": 3}]),
              ("nightLight", "driftNight", NIGHT), ("region", "driftRegion", REGION, "page"))


class Steps(unittest.TestCase):
    """The stamp: "$version" is the highest step `drift migrate` ran; the steps' numbers."""

    def test_shape_of_a_step_number(self):
        p = {"store": "driftClock"}
        self.assertEqual(migration_shape({"from": "a", "to": "b", "step": 3}, p), "")
        self.assertEqual(migration_shape({"from": "a", "list": True, "step": 4}, p), "")
        self.assertEqual(migration_shape({"from": "a", "removed": True, "step": 5}, p), "")
        for bad in (2, 0, "3", True, 3.0):
            self.assertIn("whole number from 3", migration_shape({"from": "a", "to": "b", "step": bad}, p), bad)
        self.assertIn("no `step`", migration_shape({"from": "a", "pin": 1, "step": 3}, p))

    def test_numbers_unique_and_without_gaps_above_the_floor(self):
        def problems(*steps, floor=1):
            r = reg(("clock", "driftClock", [{"from": f"k{i}", "removed": True, "step": n} for i, n in enumerate(steps)]))
            return settings.step_problems(declared_migrations(r), floor)
        self.assertEqual(problems(3, 4, 5), [])
        self.assertEqual(problems(), [])
        self.assertIn("step 4 is taken", problems(3, 4, 4)[0])
        self.assertIn("the next free one is 5", problems(3, 4, 4)[0])
        self.assertEqual([p.split(":")[0] for p in problems(3, 6)], ["migration step 4 is missing", "migration step 5 is missing"])
        self.assertEqual(problems(5, 6, floor=4), [], "steps at or below the floor may go")
        self.assertIn("migration step 5 is missing", problems(6, floor=4)[0])

    def test_due_steps(self):
        steps = declared_migrations(STEPPED)
        self.assertEqual(len(settings.due_migrations(steps, 1)), len(steps), "an old file: every step")
        self.assertEqual([m["step"] for m in settings.due_migrations(steps, 2)], [3], "the unnumbered ones have run")
        self.assertEqual(settings.due_migrations(steps, 3), [])
        self.assertEqual(settings.checkout_level(steps), 3)
        self.assertEqual(settings.checkout_level(declared_migrations(REG)), settings.STEP_BASE)

    def test_a_bool_step(self):
        """A count that became a switch."""
        p = {"store": "driftClock"}
        self.assertEqual(migration_shape({"from": "n", "to": "on", "bool": True}, p), "")
        self.assertEqual(migration_shape({"from": "n", "bool": True}, p), "")
        for bad in ({"from": "n", "to": "on", "bool": False}, {"from": "n", "to": "on", "bool": True, "values": {}},
                    {"from": "n", "to": "on", "bool": True, "nearest": {"a": 1}}):
            self.assertIn("`bool: true`", migration_shape(bad, p), bad)
        r = reg(("clock", "driftClock", [{"from": "count", "to": "seconds", "bool": True}, {"from": "format", "bool": True}]))
        s = {"driftClock": {"count": 0, "format": "7"}}
        run_migrations(s, declared_migrations(r))
        self.assertEqual(s, {"driftClock": {"seconds": False, "format": True}})
        self.assertEqual(run_migrations(s, declared_migrations(r)), [], "a second run changes nothing")

    def test_stamp_of(self):
        for v, want in ((7, 7), (1, 1), (None, 1), ("5", 1), (True, 1), (0, 1), (2.5, 1)):
            self.assertEqual(settings.stamp_of({"$version": v} if v is not None else {}), want, v)


class StepFiles(FileCase):
    """`drift migrate`, prune, doctor and the writers with the stamp."""

    def migrate(self, r=STEPPED):
        return self.run_quiet(migrate.key_migrations, r, self.file, self.versions)[1]

    def test_an_old_file_runs_every_step_once_then_is_stamped(self):
        self.write(dict(OLD, driftClock=dict(OLD["driftClock"], tick=True)))
        out = self.migrate()
        self.assertIn("driftClock.showSeconds -> driftClock.seconds", out)
        self.assertEqual(self.read()["$version"], 3)
        # A second run reads the stamp and runs no step, even with an old key back in the file
        # (an older checkout's settings app wrote it).
        store = self.read()
        store["driftClock"]["showSeconds"] = False
        store["driftClock"]["tick"] = False
        self.write(store)
        before = self.file.read_text()
        self.assertEqual(self.migrate(), "")
        self.assertEqual(self.file.read_text(), before)

    def test_only_the_steps_above_the_stamp_run(self):
        self.write({"$version": 2, "driftClock": {"showSeconds": True, "tick": False}})
        out = self.migrate()
        self.assertIn("driftClock.tick -> driftClock.seconds", out)
        self.assertNotIn("showSeconds ->", out, "an unnumbered step: done at stamp 2")
        self.assertEqual(self.read(), {"$version": 3, "driftClock": {"showSeconds": True, "seconds": False}})

    def test_nothing_to_run_still_stamps_without_a_word(self):
        self.write({"$version": 1, "driftClock": {"seconds": True}})
        self.assertEqual(self.migrate(), "")
        self.assertEqual(self.read()["$version"], 3)

    def test_a_newer_stamp_is_never_lowered(self):
        self.write({"$version": 9, "driftClock": {"seconds": True, "brandNew": 1}})
        before = self.file.read_text()
        self.assertEqual(self.migrate(), "")
        self.assertEqual(self.file.read_text(), before)

    def test_a_file_from_a_newer_drift_survives_prune_untouched(self):
        self.write({"$version": 9, "driftClock": {"seconds": True, "brandNew": 1}, "driftNew": {"x": 1}})
        before = self.file.read_text()
        code, out = self.run_quiet(prune, [], STEPPED, self.file, self.versions)
        self.assertEqual(code, 1)
        self.assertIn("is from a newer Drift (step 9, this checkout knows 3): update this checkout first", out)
        self.assertEqual(self.file.read_text(), before)
        self.assertEqual(versions(self.versions), [])

    def test_doctor_warns_on_a_newer_file_and_lists_no_leftovers(self):
        self.write({"$version": 9, "driftClock": {"seconds": True, "brandNew": 1}})
        with mock.patch.object(doctor, "DRIFT_SETTINGS", self.file), mock.patch.object(doctor, "DRIFT_CONFIG", self.dir):
            _, out = self.run_quiet(doctor.check_settings, STEPPED)
        self.assertIn("is from a newer Drift (step 9, this checkout knows 3)", out)
        self.assertNotIn("no part reads", out)
        self.assertIn("migrated to step 9 of 3", out)

    def test_below_the_floor_nothing_is_migrated_or_pruned(self):
        self.write({"$version": 2, "driftClock": {"tick": True, "gone": 1}})
        before = self.file.read_text()
        with mock.patch.object(settings, "MIGRATION_FLOOR", 3):
            out = self.migrate()
            code, out2 = self.run_quiet(prune, [], STEPPED, self.file, self.versions)
            with mock.patch.object(doctor, "DRIFT_SETTINGS", self.file), mock.patch.object(doctor, "DRIFT_CONFIG", self.dir):
                _, out3 = self.run_quiet(doctor.check_settings, STEPPED)
        self.assertIn("was last migrated at step 2, and the steps up to 3 are gone", out)
        self.assertIn("nothing migrated", out)
        self.assertEqual(code, 1)
        self.assertIn("nothing pruned", out2)
        self.assertIn("FAIL", out3)
        self.assertEqual(self.file.read_text(), before)

    def test_writers_keep_the_stamp(self):
        settings.write_settings({"$version": 7, "driftClock": {"seconds": True}}, self.file, self.versions)
        self.assertEqual(self.read()["$version"], 7)
        settings.write_settings({"driftClock": {"seconds": False}}, self.file, self.versions)
        self.assertEqual(self.read()["$version"], 1, "a store without one: the old constant")
        self.write({"$version": 7, "driftClock": {"seconds": True}})
        # The settings app's copy has no "$version": `restore good <text>` keeps the file's.
        self.run_quiet(settings.restore_good, [json.dumps({"driftClock": {"seconds": False}})], self.file, self.versions)
        self.assertEqual(self.read(), {"$version": 7, "driftClock": {"seconds": False}})


if __name__ == "__main__":
    unittest.main()
