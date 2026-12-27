"""`drift migrate`: the bar widgets' old tuning options (removed, merged, new values), as the
real parts declare them in their part.json.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import copy
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib.registry import registry  # noqa: E402
from drift_lib.settings import declared_migrations, run_migrations  # noqa: E402

# A stale Quick Settings order (screenSharing is gone since Drift took over the bar).
STALE_ORDER = "screenSharing,network,vpn,bluetooth,audio,microphone,brightness,battery,printer,idleInhibitor,doNotDisturb"


class BarWidgetMigrations(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.steps = declared_migrations(registry())

    def run_on(self, store):
        store = copy.deepcopy(store)
        run_migrations(store, self.steps)
        return store

    def test_removed_keys_go_and_the_rest_stays(self):
        have = {
            "driftTime": {"bold": False, "showDots": True, "showSeconds": True},
            "driftNetworkTraffic": {"appearSeconds": 3, "holdSeconds": 10, "unit": "Mbit"},
            "driftNotificationBell": {"middleClickDnd": False, "hideWhenEmpty": True},
            "driftPrivacyIndicator": {"screen": True, "camera": False, "mic": True, "style": "word"},
            "driftUpdateNews": {"popoutEntries": 12},
        }
        self.assertEqual(self.run_on(have), {
            "driftTime": {"showSeconds": True},
            "driftNetworkTraffic": {"unit": "Mbit"},
            "driftNotificationBell": {"hideWhenEmpty": True},
            "driftPrivacyIndicator": {"style": "word"},
        })

    def test_window_title_dimming_is_one_switch(self):
        self.assertEqual(self.run_on({"driftWindowTitle": {"dimPercent": 60, "greyInactive": False, "maxWidth": 500}}),
                         {"driftWindowTitle": {"dimInactive": False, "titleWidth": 500}})
        self.assertEqual(self.run_on({"driftWindowTitle": {"dimPercent": 45}}), {})

    def test_one_unit_and_title_width_keys(self):
        """Performance Monitor's RAM and VRAM unit are one key `unit` (RAM's wins when both
        are stored); Window Title's maxWidth is titleWidth like the agenda widgets'."""
        self.assertEqual(self.run_on({"driftPerformanceMonitor": {"ramMode": "gb", "vramUnit": "percent", "cpuShow": "busy"}, "driftWindowTitle": {"maxWidth": 800}}),
                         {"driftPerformanceMonitor": {"unit": "gb", "cpuShow": "busy"}, "driftWindowTitle": {"titleWidth": 800}})
        self.assertEqual(self.run_on({"driftPerformanceMonitor": {"vramUnit": "gb"}}), {"driftPerformanceMonitor": {"unit": "gb"}})
        # A second run changes nothing.
        once = self.run_on({"driftPerformanceMonitor": {"ramMode": "gb"}})
        self.assertEqual(self.run_on(once), once)

    def test_values(self):
        have = {
            "driftNetworkTraffic": {"arrowStyle": "circle"},
            "driftPerformanceMonitor": {"vramShow": "high", "ramShow": "busy"},
            "driftQuickSettings": {"order": STALE_ORDER, "showBatteryIcon": True},
        }
        self.assertEqual(self.run_on(have), {
            "driftNetworkTraffic": {"arrowStyle": "tray"},
            "driftPerformanceMonitor": {"vramShow": "busy", "ramShow": "busy"},
            "driftQuickSettings": {"order": "", "showBatteryIcon": True},
        })
        self.assertEqual(self.run_on({"driftNetworkTraffic": {"arrowStyle": "triangle"}}), {"driftNetworkTraffic": {"arrowStyle": "tray"}})

    def test_current_values_stay(self):
        have = {
            "driftNetworkTraffic": {"arrowStyle": "chevron"},
            "driftPerformanceMonitor": {"vramShow": "off"},
            "driftQuickSettings": {"order": ["vpn", "network"]},
            "driftWindowTitle": {"dimInactive": True},
        }
        self.assertEqual(self.run_on(have), have)


if __name__ == "__main__":
    unittest.main()
