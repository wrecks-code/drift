"""drift-night-light: which outputs get tinted, when wlsunset starts, restarts and stops,
driven with fake events (no Hyprland, no DRM, no wlsunset); and the location lookup it shares with
the weather. Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import importlib.machinery
import importlib.util
import json
import os
import re
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import location  # noqa: E402

_loader = importlib.machinery.SourceFileLoader("drift_night_light", str(REPO / "parts/nightLight/drift-night-light"))
nl = importlib.util.module_from_spec(importlib.util.spec_from_loader("drift_night_light", _loader))
_loader.exec_module(nl)
DEFAULTS = nl.read_defaults()


class FakeChild:
    def __init__(self, argv, clock):
        self.argv, self.fd, self.started, self.running, self.stopped = argv, 99, clock.t, True, False

    def alive(self):
        return self.running

    def reap(self):
        return 0

    def stop(self):
        self.running, self.stopped = False, True


class Clock:
    t = 1000.0

    def __call__(self):
        return self.t


# A location set by hand: no lookup, no timer of its own.
HERE = {"driftRegion": {"latitude": "41.9", "longitude": "12.5"}}


class World:
    """What the daemon sees: monitors, HDR monitors, session, settings; every wlsunset it starts."""

    def __init__(self, monitors=("DP-1", "eDP-1"), hdr=(), store=None):
        self.mons, self.hdr_set, self.is_active, self.store_val = list(monitors), set(hdr), True, HERE if store is None else store
        self.on, self.cached, self.lookups, self.children, self.clock = False, None, 0, [], Clock()
        self.hdr_reads = 0
        self.light = nl.NightLight(
            monitors=lambda: None if self.mons is None else list(self.mons), hdr=self.read_hdr, active=lambda: self.is_active,
            spawn=self.spawn, store=lambda: self.store_val, forced=lambda: self.on, located=lambda: self.cached,
            lookup=self.lookup, defaults=DEFAULTS, now=self.clock)

    def read_hdr(self):
        self.hdr_reads += 1
        return set(self.hdr_set)

    def spawn(self, argv):
        c = FakeChild(argv, self.clock)
        self.children.append(c)
        return c

    def lookup(self):
        self.lookups += 1

    def outputs(self):
        """The -o list of the wlsunset that runs now, or None."""
        live = [c for c in self.children if c.running]
        assert len(live) <= 1, "two wlsunsets at once"
        if not live:
            return None
        a = live[0].argv
        return [a[i + 1] for i, x in enumerate(a) if x == "-o"]

    def run_due(self, seconds):
        """Lets `seconds` pass and runs every timer that falls due."""
        self.clock.t += seconds
        for _ in self.light.due():
            self.light.evaluate()


class Settings(unittest.TestCase):
    def test_broken_groups_fall_back_to_the_defaults(self):
        for store in ({"driftNightLight": "x", "driftRegion": [1]}, {"driftNightLight": {"nightTemp": "hot", "nightStart": "9pm"}}):
            self.assertEqual(nl.wanted(store, *DEFAULTS)[0], ["-t", "2700", "-T", "6500", "-s", "21:00", "-S", "07:00", "-d", "3600"])


class Outputs(unittest.TestCase):
    def test_every_monitor_without_hdr(self):
        self.assertEqual(nl.tinted(["eDP-1", "DP-1"], set(), True), ("DP-1", "eDP-1"))

    def test_hdr_monitor_skipped(self):
        self.assertEqual(nl.tinted(["eDP-1", "DP-1"], {"DP-1"}, True), ("eDP-1",))

    def test_hdr_monitor_kept_when_skipping_is_off(self):
        self.assertEqual(nl.tinted(["eDP-1", "DP-1"], {"DP-1"}, False), ("DP-1", "eDP-1"))


class Plan(unittest.TestCase):
    A = (["-t", "2700"], ("DP-1",))

    def test_cases(self):
        self.assertEqual(nl.plan(None, self.A, False), "start")
        self.assertEqual(nl.plan(self.A, self.A, True), "keep")
        self.assertEqual(nl.plan(self.A, self.A, False), "start")
        self.assertEqual(nl.plan(self.A, (["-t", "3000"], ("DP-1",)), True), "restart")
        self.assertEqual(nl.plan(self.A, (["-t", "2700"], ("DP-1", "DP-2")), True), "restart")
        self.assertEqual(nl.plan(self.A, (["-t", "2700"], ()), True), "stop")
        self.assertEqual(nl.plan(None, (["-t", "2700"], ()), False), "none")


class Daemon(unittest.TestCase):
    def test_starts_on_every_monitor(self):
        w = World()
        self.assertEqual(w.light.evaluate(), "start")
        self.assertEqual(w.outputs(), ["DP-1", "eDP-1"])
        self.assertEqual(w.children[0].argv[:5], ["wlsunset", "-t", "2700", "-T", "6500"])

    def test_nothing_changed_means_nothing_done(self):
        w = World()
        w.light.evaluate()
        self.assertEqual(w.light.evaluate(), "keep")
        self.assertEqual(len(w.children), 1)

    def test_all_outputs_skipped_nothing_is_tinted(self):
        # Every monitor in HDR: no wlsunset at all (one without -o would tint them all).
        w = World(monitors=["DP-1"], hdr=["DP-1"])
        self.assertEqual(w.light.evaluate(), "none")
        self.assertEqual(w.children, [])

    def test_the_last_monitor_going_hdr_stops_wlsunset(self):
        w = World(monitors=["DP-1"])
        w.light.evaluate()
        w.hdr_set = {"DP-1"}
        w.light.event("fullscreen>>1")
        w.run_due(0.5)
        self.assertTrue(w.children[0].stopped)
        self.assertIsNone(w.outputs())
        self.assertFalse(any("-o" not in c.argv for c in w.children), "a wlsunset without -o")

    def test_hdr_on_one_monitor_restarts_without_it(self):
        w = World()
        w.light.evaluate()
        w.hdr_set = {"DP-1"}
        w.light.event("fullscreen>>1")
        w.run_due(0.5)
        self.assertEqual(w.outputs(), ["eDP-1"])
        # HDR ends: back on both, the late second look changes nothing more.
        w.hdr_set = set()
        w.light.event("fullscreen>>0")
        w.run_due(0.5)
        self.assertEqual(w.outputs(), ["DP-1", "eDP-1"])
        w.run_due(2.5)
        self.assertEqual(len(w.children), 3)

    def test_added_monitor_gets_the_tint_soon(self):
        w = World(monitors=["eDP-1"])
        w.light.evaluate()
        w.mons = ["eDP-1", "DP-10"]
        w.light.event("monitoraddedv2>>3,DP-10,Larkin L27q-35")
        w.light.event("monitoradded>>DP-10")
        self.assertLessEqual(w.light.timeout(), 1.0)
        w.run_due(0.3)
        self.assertEqual(w.outputs(), ["DP-10", "eDP-1"])
        self.assertEqual(len(w.children), 2)  # one restart for the two events

    def test_removed_monitor_restarts_without_it(self):
        w = World()
        w.light.evaluate()
        w.mons = ["eDP-1"]
        w.light.event("monitorremoved>>DP-1")
        w.run_due(0.3)
        self.assertEqual(w.outputs(), ["eDP-1"])

    def test_hdr_events_ignored_when_skipping_is_off(self):
        w = World(store={**HERE, "driftNightLight": {"skipHdr": False}}, hdr=["DP-1"])
        w.light.evaluate()
        self.assertEqual(w.outputs(), ["DP-1", "eDP-1"])
        self.assertEqual(w.hdr_reads, 0)
        w.light.event("fullscreen>>1")
        self.assertIsNone(w.light.timeout())

    def test_other_events_do_nothing(self):
        w = World()
        w.light.evaluate()
        for e in ("activewindow>>kitty,~", "activewindowv2>>55", "openwindow>>55,1,kitty,~", "urgent>>55"):
            w.light.event(e)
        self.assertIsNone(w.light.timeout())

    def test_settings_change_restarts(self):
        w = World()
        w.light.evaluate()
        w.store_val = {"driftNightLight": {"nightTemp": 3400}}
        self.assertEqual(w.light.evaluate(), "restart")
        self.assertEqual(w.children[1].argv[1:3], ["-t", "3400"])

    def test_unreadable_settings_keep_the_last_values(self):
        w = World(store={"driftNightLight": {"nightTemp": 3400}})
        w.light.evaluate()
        w.store_val = None  # a write in progress
        self.assertEqual(w.light.evaluate(), "keep")

    def test_on_holds_the_night_colour(self):
        w = World()
        w.light.evaluate()
        w.on = True
        self.assertEqual(w.light.evaluate(), "restart")
        self.assertEqual(w.children[1].argv[1:5], ["-t", "2700", "-T", "2701"])

    def test_inactive_session_reads_nothing(self):
        w = World()
        w.is_active = False
        self.assertEqual(w.light.evaluate(), "inactive")
        self.assertEqual((w.children, w.hdr_reads), ([], 0))

    def test_unreadable_hdr_keeps_the_last_answer(self):
        w = World(hdr=["DP-1"])
        w.light.evaluate()
        w.light.hdr = lambda: None
        self.assertEqual(w.light.evaluate(), "keep")
        self.assertEqual(w.outputs(), ["eDP-1"])

    def test_without_hyprland_nothing_starts(self):
        w = World()
        w.mons = None
        self.assertEqual(w.light.evaluate(), "no hyprland")
        self.assertEqual(w.children, [])

    def test_ended_wlsunset_starts_again_with_a_growing_pause(self):
        w = World()
        w.light.evaluate()
        pauses = []
        for _ in range(4):
            w.light.child.running = False
            w.light.ended()
            pauses.append(round(w.light.timeout(), 2))
            w.run_due(w.light.timeout())
        self.assertEqual(pauses, [2, 4, 8, 16])
        self.assertEqual(len(w.children), 5)
        # One that ran a while starts again at once.
        w.clock.t += 120
        w.light.child.running = False
        w.light.ended()
        self.assertEqual(w.light.timeout(), 0.5)


class Location(unittest.TestCase):
    SUN = {"driftNightLight": {"schedule": "sun"}, "driftRegion": {"autoLocation": True}}

    def test_fresh_cache_no_lookup(self):
        w = World(store=self.SUN)
        w.cached = (52.52, 13.4, nl.time.time() - 60)
        w.light.evaluate()
        self.assertEqual(w.lookups, 0)
        a = w.children[0].argv
        self.assertEqual(a[a.index("-l") + 1:a.index("-l") + 4], ["52.52", "-L", "13.4"])

    def test_missing_cache_looks_up_once_then_waits(self):
        w = World(store=self.SUN)
        w.light.evaluate()
        w.light.evaluate()
        self.assertEqual(w.lookups, 1)
        self.assertIn("-s", w.children[0].argv)  # fixed times until the place is known
        w.run_due(location.RETRY)
        self.assertEqual(w.lookups, 2)
        # The answer lands in the cache (inotify wakes evaluate): the sun's times.
        w.cached = (52.52, 13.4, nl.time.time())
        self.assertEqual(w.light.evaluate(), "restart")
        self.assertIn("-l", w.children[-1].argv)

    def test_location_set_by_hand_needs_no_lookup(self):
        w = World(store={"driftRegion": {"latitude": "41.9", "longitude": "12.5"}})
        w.light.evaluate()
        self.assertEqual(w.lookups, 0)
        self.assertNotIn("location", w.light.timers)

    def test_switched_off_never_looks_up_nor_uses_an_old_answer(self):
        w = World(store={"driftNightLight": {"schedule": "sun"}})
        w.cached = (12.5, 34.25, nl.time.time() - 60)
        w.light.evaluate()
        w.run_due(location.MAX_AGE)
        self.assertEqual(w.lookups, 0)
        self.assertNotIn("location", w.light.timers)
        self.assertIn("-s", w.children[0].argv)  # the fixed times
        self.assertNotIn("-l", w.children[0].argv)

    def test_offline_never_looks_up(self):
        w = World(store=self.SUN)
        w.light.offline = True
        w.light.evaluate()
        self.assertEqual(w.lookups, 0)

    def test_answer_and_cache(self):
        self.assertEqual(location.parse_answer({"ip": "192.0.2.1", "loc": "52.5200,13.4050"}), (52.5200, 13.405))
        self.assertIsNone(location.parse_answer({"ip": "10.0.0.1", "bogon": True}))
        self.assertIsNone(location.parse_answer({"loc": "200,9"}))
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "drift/location.json"
            self.assertIsNone(location.read_cache(p))
            location.write_cache(41.5, 12.25, 1000, p)
            self.assertEqual(location.read_cache(p), (41.5, 12.25, 1000.0))
            self.assertEqual(os.listdir(p.parent), ["location.json"])

    def test_weather_uses_the_same_source_and_cache(self):
        qml = (REPO / "kit/services/Weather.qml").read_text()
        self.assertEqual(re.search(r'property string locateUrl: "([^"]+)"', qml).group(1), location.URL)
        self.assertTrue(location.URL.startswith("https://"))
        self.assertIn('locationPath: Paths.cache + "/location.json"', qml)  # Paths.cache: $XDG_CACHE_HOME/drift, as location.cache_path()
        self.assertEqual(location.cache_path().name, "location.json")
        self.assertIn(str(location.MAX_AGE * 1000), qml)


class Print(unittest.TestCase):
    def test_print_prints_the_arguments(self):
        import subprocess
        with tempfile.TemporaryDirectory() as home:
            (Path(home) / "drift").mkdir()
            (Path(home) / "drift/settings.json").write_text(json.dumps({"driftNightLight": {"schedule": "fixed", "fadeMinutes": "30"}}))
            env = dict(os.environ, XDG_CONFIG_HOME=home, XDG_STATE_HOME=home + "/state", XDG_CACHE_HOME=home + "/cache", DRIFT_OFFLINE="1")
            out = subprocess.run([str(REPO / "parts/nightLight/drift-night-light"), "--print"], env=env, capture_output=True, text=True, timeout=20)
        self.assertEqual(out.stdout.split(), ["-t", "2700", "-T", "6500", "-s", "21:00", "-S", "07:00", "-d", "1800"])


if __name__ == "__main__":
    unittest.main()
