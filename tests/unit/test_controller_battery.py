"""drift-controller-battery (parts/deviceBatteries) against a stand-in dongle on a socket pair: what it
asks and how often, answers that are not its own, no level yet, off and on. No device is opened."""
import importlib.machinery
import importlib.util
import socket
import subprocess
import sys
import tempfile
import threading
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
TOOL = Path(__file__).parents[2] / "parts/deviceBatteries/drift-controller-battery"
loader = importlib.machinery.SourceFileLoader("drift_controller_battery", str(TOOL))
tool = importlib.util.module_from_spec(importlib.util.spec_from_loader("drift_controller_battery", loader))
loader.exec_module(tool)


class Dongle(threading.Thread):
    """Answers as the real one did: byte 4 the answer, `ff aa` to the battery question while off."""

    def __init__(self):
        super().__init__(daemon=True)
        self.here, self.there = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        self.on, self.level, self.charging, self.noise = True, 80, False, False
        self.asked = []

    def run(self):
        while data := self.there.recv(64):
            assert len(data) == 64 and data[0] == 0xB0, data
            q = bytes(data[1:5])
            self.asked.append(q)
            if self.noise:  # another program's answer first
                self.there.send(bytes([0xB0, 0x51, 0x28]).ljust(64, b"\0"))
            if q == tool.CONNECTED:
                a = [0x12, 0, 2, 0, int(self.on)]
            elif q == tool.BATTERY and self.on:
                a = [0x12, 4, 0, 0, self.level, 3, 15, 0, 0, int(self.charging)]
            else:
                a = [0xFF, 0xAA]
            self.there.send(bytes([0xB0, *a]).ljust(64, b"\0"))


class Reader(unittest.TestCase):
    def setUp(self):
        self.d = Dongle()
        self.d.start()
        self.r = tool.Reader(self.d.here.fileno())
        self.addCleanup(self.d.there.close)
        self.addCleanup(self.d.here.close)

    def test_level_and_charging(self):
        self.assertEqual(self.r.look(0), {"connected": True, "level": 80, "charging": False})
        self.d.level, self.d.charging = 81, True
        self.assertEqual(self.r.look(10)["level"], 80, "not asked again yet")
        self.assertEqual(self.r.look(tool.BATTERY_S), {"connected": True, "level": 81, "charging": True})
        self.assertEqual(set(self.d.asked), {tool.CONNECTED, tool.BATTERY})

    def test_the_battery_question_leaves_the_controller_time_to_sleep(self):
        self.assertGreater(tool.BATTERY_S, 180)
        for t in range(0, 600, tool.CONNECTED_S):
            self.r.look(t)
        self.assertEqual(self.d.asked.count(tool.BATTERY), 3)

    def test_off_asks_no_battery_and_on_again_asks_at_once(self):
        self.d.on = False
        self.assertEqual(self.r.look(0), {"connected": False})
        self.assertNotIn(tool.BATTERY, self.d.asked)
        self.d.on = True
        self.assertEqual(self.r.look(10)["level"], 80)
        self.d.on = False
        self.assertEqual(self.r.look(20), {"connected": False})
        self.d.on, self.d.level = True, 40
        self.assertEqual(self.r.look(30)["level"], 40)

    def test_another_programs_answers_are_skipped(self):
        self.d.noise = True
        self.assertEqual(self.r.look(0)["level"], 80)

    def test_no_level_yet(self):
        self.d.level = 0
        self.assertEqual(self.r.look(0), {"connected": True, "level": None, "charging": False})
        for t in range(10, 100, 10):
            self.r.look(t)
        self.assertEqual(self.d.asked.count(tool.BATTERY), tool.TRIES)


class Finding(unittest.TestCase):
    def test_the_dongles_second_interface_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for node, usb, hid in (("hidraw0", "3-2:1.0", "0003:00000B05:00001C92"), ("hidraw1", "3-2:1.1", "0003:00000B05:00001C92"), ("hidraw2", "3-3:1.1", "0003:0000046D:0000C52B")):
                dev = root / "devices" / usb / node
                dev.mkdir(parents=True)
                (dev / "uevent").write_text(f"HID_ID={hid}\n")
                (root / "class" / node).mkdir(parents=True)
                (root / "class" / node / "device").symlink_to(dev)
            self.assertEqual(tool.find(root / "class"), "/dev/hidraw1")
            self.assertIsNone(tool.find(root / "none"))

    def test_help(self):
        r = subprocess.run([sys.executable, str(TOOL), "--help"], capture_output=True, text=True, timeout=20)
        self.assertEqual(r.returncode, 0)
        self.assertIn("Raikiri", r.stdout)


if __name__ == "__main__":
    unittest.main()
