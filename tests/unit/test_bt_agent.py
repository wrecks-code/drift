"""drift-bt-agent's decisions without D-Bus (the headless suite `bluetooth` runs it against a fake
BlueZ), and `drift doctor`'s Bluetooth pairing check.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import importlib.machinery
import importlib.util
import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path

BIN = Path(__file__).parents[2] / "bin"
loader = importlib.machinery.SourceFileLoader("drift_bt_agent", str(BIN.parent / "parts/bluetooth/drift-bt-agent"))
spec = importlib.util.spec_from_loader("drift_bt_agent", loader)
A = importlib.util.module_from_spec(spec)
loader.exec_module(A)
sys.path.insert(0, str(BIN))
from drift_lib.doctor import check_bt_agent  # noqa: E402

BLUEMAN = ["/usr/bin/python3", "/usr/bin/blueman-applet"]
AGENT = ["/usr/bin/python3", "/home/u/.local/bin/drift-bt-agent"]
QS = ["qs", "-c", "bar"]


class Agents(unittest.TestCase):
    def test_other_agents_by_program_or_script_name(self):
        self.assertEqual(A.other_agents([QS, AGENT, BLUEMAN, ["/usr/bin/bt-agent", "-c", "NoInputNoOutput"], []]), ["blueman-applet", "bt-agent"])
        self.assertEqual(A.other_agents([QS, AGENT, ["blueman-manager"], ["bluetoothctl"]]), [])

    def test_own_commands_reads_proc(self):
        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "17").mkdir()
            (Path(d) / "17/cmdline").write_bytes(b"/usr/bin/python3\0/usr/bin/blueman-applet\0")
            (Path(d) / "self").mkdir()
            self.assertEqual(A.own_commands(Path(d)), [BLUEMAN])
        self.assertEqual(A.own_commands(Path("/nonexistent")), [])


class Asks(unittest.TestCase):
    PROPS = {"Alias": "Desk Keys", "Name": "Desk Keys S", "Address": "AA:BB", "Icon": "input-keyboard"}

    def test_codes_are_six_digits(self):
        self.assertEqual(A.code_text(42), "000042")
        a = A.ask_for("DisplayPasskey", (4821, 2), self.PROPS)
        self.assertEqual((a["kind"], a["code"], a["entered"], a["name"], a["icon"]), ("show-passkey", "004821", 2, "Desk Keys", "input-keyboard"))
        self.assertEqual(A.ask_for("RequestConfirmation", (7,), self.PROPS)["code"], "000007")
        self.assertEqual(A.ask_for("DisplayPinCode", ("093412",), self.PROPS)["code"], "093412")

    def test_every_method_has_a_kind(self):
        kinds = {m: A.ask_for(m, args, {})["kind"] for m, args in (
            ("RequestPinCode", ()), ("RequestPasskey", ()), ("RequestAuthorization", ()),
            ("AuthorizeService", ("0000110b-0000-1000-8000-00805f9b34fb",)))}
        self.assertEqual(kinds, {"RequestPinCode": "pin", "RequestPasskey": "passkey", "RequestAuthorization": "authorize", "AuthorizeService": "service"})

    def test_names_fall_back(self):
        self.assertEqual(A.ask_for("RequestPinCode", (), {"Address": "AA:BB"})["name"], "AA:BB")
        self.assertEqual(A.ask_for("RequestPinCode", (), {})["name"], "A device")

    def test_services_in_words(self):
        self.assertEqual(A.service_name("0000110B-0000-1000-8000-00805F9B34FB"), "audio")
        self.assertEqual(A.service_name("0000111f-0000-1000-8000-00805f9b34fb"), "calls")
        self.assertEqual(A.service_name("12345678-1234-1234-1234-123456789abc"), "a service")


class Replies(unittest.TestCase):
    def test_yes_no_cancel(self):
        self.assertEqual(A.reply_for("confirm", {"ok": True}), ("ok", None))
        self.assertEqual(A.reply_for("confirm", {"ok": False}), ("rejected",))
        self.assertEqual(A.reply_for("confirm", {"cancel": True}), ("canceled",))
        self.assertEqual(A.reply_for("service", {}), ("rejected",))

    def test_pin(self):
        self.assertEqual(A.reply_for("pin", {"ok": True, "pin": "0000"}), ("ok", "0000"))
        self.assertEqual(A.reply_for("pin", {"ok": True, "pin": "abcDEF123"}), ("ok", "abcDEF123"))
        for bad in ("", "00 00", "x" * 17, "ü", 1234, None):
            self.assertEqual(A.reply_for("pin", {"ok": True, "pin": bad}), ("rejected",), bad)

    def test_passkey(self):
        self.assertEqual(A.reply_for("passkey", {"ok": True, "passkey": "012345"}), ("ok", 12345))
        for bad in ("", "1234567", "12a", 123456, None):
            self.assertEqual(A.reply_for("passkey", {"ok": True, "passkey": bad}), ("rejected",), bad)


def doctor(cmds, bar_up=True, adapter=True, reg=None):
    import drift_lib.doctor as d
    reg = {"bluetooth": {"id": "bluetooth", "kind": "page"}} if reg is None else reg
    active, d.active_parts = d.active_parts, lambda r: list(r.values())
    try:
        out = io.StringIO()
        with redirect_stdout(out):
            check_bt_agent(reg, cmds, bar_up, adapter)
        return out.getvalue()
    finally:
        d.active_parts = active


class Doctor(unittest.TestCase):
    def test_agent_in_the_bar_is_ok(self):
        out = doctor([QS, AGENT])
        self.assertIn("ok", out)
        self.assertNotIn("FAIL", out)

    def test_missing_agent_fails(self):
        self.assertIn("FAIL", doctor([QS]))

    def test_another_agent_warns_and_names_it(self):
        out = doctor([QS, AGENT, BLUEMAN])
        self.assertIn("WARN", out)
        self.assertIn("blueman-applet", out)
        self.assertNotIn("FAIL", out)

    def test_quiet_without_part_adapter_or_bar(self):
        self.assertEqual(doctor([QS], reg={}), "")
        self.assertEqual(doctor([QS], adapter=False), "")
        self.assertEqual(doctor([QS], bar_up=False), "")


if __name__ == "__main__":
    unittest.main()
