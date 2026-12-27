"""`drift doctor` checks the password dialog is the session's one polkit agent.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[2] / "bin"))
from drift_lib.doctor import check_polkit, other_agents  # noqa: E402

REG = {"polkit": {"id": "polkit", "kind": "surface", "qs": "polkit", "service": "drift-polkit"}}
QS = ["qs", "-c", "polkit"]
HYPR = ["/usr/libexec/hyprpolkitagent"]


def doctor(cmds, registered, reg=REG):
    import drift_lib.doctor as d
    active, d.active_parts = d.active_parts, lambda r: list(r.values())
    try:
        out = io.StringIO()
        with redirect_stdout(out):
            check_polkit(reg, cmds, registered)
        return out.getvalue()
    finally:
        d.active_parts = active


class Polkit(unittest.TestCase):
    def test_other_agents_by_program_name(self):
        self.assertEqual(other_agents([QS, HYPR, ["/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1"], [], ["bash"]]),
                         ["hyprpolkitagent", "polkit-gnome-authentication-agent-1"])
        self.assertEqual(other_agents([QS, ["polkitd"], ["/usr/lib/polkit-1/polkit-agent-helper-1"]]), [])

    def test_only_drift_is_ok(self):
        out = doctor([QS], True)
        self.assertIn("ok", out)
        self.assertNotIn("FAIL", out)

    def test_second_agent_fails_with_the_fix(self):
        out = doctor([QS, HYPR], True)
        self.assertIn("FAIL", out)
        self.assertIn("systemctl --user disable --now hyprpolkitagent", out)

    def test_not_registered_fails(self):
        self.assertIn("not the session's polkit agent", doctor([QS], False))

    def test_quiet_without_the_part(self):
        self.assertEqual(doctor([QS, HYPR], False, reg={}), "")


if __name__ == "__main__":
    unittest.main()
