"""A surface without a service of its own: the login screen (parts/greeter, `qs` and no `service`)
runs under greetd's cage at login. `drift doctor`'s service check and `drift reload` pass
it by instead of failing on its missing unit (the live update's health check stopped on it).
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib import common, doctor, reload  # noqa: E402

GREETER = {"id": "greeter", "kind": "tool", "qs": "greeter"}
ON_DEMAND = {"id": "later", "qs": "later", "onDemand": True}


def run(cmd, timeout=30):
    return 0, "active\n"


class NoService(unittest.TestCase):
    def setUp(self):
        p = mock.patch.object(common, "quiet", False)
        p.start()
        self.addCleanup(p.stop)

    def test_doctor_passes_a_surface_without_a_service(self):
        out = io.StringIO()
        with mock.patch.object(doctor, "active_parts", return_value=[GREETER, ON_DEMAND]), \
                mock.patch.object(doctor, "run", side_effect=run), \
                mock.patch.object(doctor, "unit_text", side_effect=AssertionError("no unit to read")), \
                redirect_stdout(out):
            doctor.check_services({})
        self.assertNotIn("FAIL", out.getvalue())

    def test_reload_passes_a_surface_without_a_service(self):
        out = io.StringIO()
        with mock.patch.object(reload, "active_parts", return_value=[GREETER]), \
                mock.patch.object(reload, "run", side_effect=AssertionError("nothing to run")), \
                redirect_stdout(out):
            reload.reload_parts({}, [])
        self.assertIn("greeter: no service of its own here", out.getvalue())


if __name__ == "__main__":
    unittest.main()
