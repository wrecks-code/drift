"""A Drift unit that gives up is seen: every unit's restart limits and OnFailure=, the notice
drift-failed@ sends and what its actions do, doctor's line for a failed unit.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import subprocess
import sys
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).parents[2]
sys.path.insert(0, str(ROOT / "bin"))
from drift_lib import doctor, heal  # noqa: E402

# Started once and held (drift-lid never gives up: logind would suspend), or opened by the user, or
# a oneshot its timer starts again (the daily test, which notifies on a red run itself; the
# system update count, whose failures the Updates page and doctor show).
NO_RESTART_LIMIT = {"drift-lid.service", "drift-settings.service", "drift-failed@.service", "drift-daily-test.service", "drift-sysupdates.service"}


def lines(unit):
    return {l.strip() for l in unit.read_text().splitlines() if l.strip() and not l.lstrip().startswith("#")}


class Units(unittest.TestCase):
    def test_every_restarting_unit_gives_up_visibly(self):
        """Same RestartSec and start limit everywhere: 5 starts in 60 s with 2 s between them ends a
        crash loop in `failed` after about 15 s (with RestartSec=5 the limit of 5 in 10 s was never
        reached and a surface that exits on load restarted for ever), and failed starts drift-failed@."""
        units = [u for u in sorted((ROOT / "systemd").glob("*.service")) if u.name not in NO_RESTART_LIMIT]
        self.assertGreater(len(units), 10)
        for u in units:
            with self.subTest(unit=u.name):
                have = lines(u)
                self.assertTrue({"Restart=on-failure", "Restart=always"} & have)
                self.assertLessEqual({"RestartSec=2", "RestartMode=direct", "StartLimitIntervalSec=60", "StartLimitBurst=5",
                                      "OnFailure=drift-failed@%n.service"}, have)
                head = u.read_text().split("[Service]")[0]
                self.assertIn("StartLimitBurst=5", head, "start limits belong to [Unit]")

    def test_the_notice_unit(self):
        have = lines(ROOT / "systemd/drift-failed@.service")
        self.assertIn("ExecStart=%h/.local/bin/drift heal --failed %i", have)
        self.assertFalse([l for l in have if l.startswith("OnFailure=")], "a failed notice must not start another")
        self.assertIn("systemd/drift-failed@.service", (ROOT / "parts/style/part.json").read_text())

    def test_the_wallpapers_own_restart_is_no_failure(self):
        """drift-wallpaper ends with 75 when its file changed: a success that restarts."""
        self.assertLessEqual({"SuccessExitStatus=75", "RestartForceExitStatus=75"}, lines(ROOT / "systemd/drift-wallpaper.service"))

    def test_heal_runs_only_with_the_nvidia_driver(self):
        self.assertIn("ConditionPathExists=/proc/driver/nvidia/version", lines(ROOT / "systemd/drift-heal.service"))


def run_with(answer, code=0):
    """failed("drift-bar.service") with notify-send answering `answer`: (calls, printed)."""
    calls = []

    def run(argv, **kw):
        calls.append(argv)
        if argv[:3] == ["systemctl", "--user", "show"]:
            return subprocess.CompletedProcess(argv, 0, "Description=Drift · Bar (Quickshell: the top bar)\nResult=start-limit-hit\nNRestarts=4\nActiveState=failed\n", "")
        if argv[0] == "notify-send":
            return subprocess.CompletedProcess(argv, code, answer + "\n", "" if code == 0 else "no server")
        return subprocess.CompletedProcess(argv, 0, "", "")
    out = io.StringIO()
    with mock.patch("subprocess.run", side_effect=run), redirect_stdout(out):
        self_code = heal.failed("drift-bar.service")
    assert self_code == 0
    return calls, out.getvalue()


class Notice(unittest.TestCase):
    def test_text(self):
        summary, body = heal.notice("drift-bar.service", {"Description": "Drift · Bar (Quickshell: the top bar)", "Result": "start-limit-hit"})
        self.assertEqual(summary, "Bar stopped")
        self.assertIn("drift-bar.service has failed (it stopped again after each restart)", body)
        self.assertEqual(heal.title("cliphist.service", "Clipboard history (cliphist)"), "Clipboard history")
        self.assertEqual(heal.title("x.service", ""), "x")

    def test_notification_has_restart_and_journal(self):
        calls, _ = run_with("")
        send = next(c for c in calls if c[0] == "notify-send")
        self.assertIn("restart=Restart", send)
        self.assertIn("journal=Journal", send)
        self.assertEqual(send[1:3], ["-a", "Drift"])
        self.assertIn("--wait", send)
        self.assertEqual(send[-2], "Bar stopped")
        self.assertEqual([c for c in calls if c[0] in ("systemctl", "systemd-run") and c[2] != "show"], [], "dismissed: nothing else")

    def test_restart_clears_the_failed_state_first(self):
        calls, out = run_with("restart")
        self.assertEqual([c for c in calls if c[0] == "systemctl" and c[2] != "show"],
                         [["systemctl", "--user", "reset-failed", "drift-bar.service"], ["systemctl", "--user", "restart", "drift-bar.service"]])
        self.assertIn("restarted drift-bar.service", out)

    def test_journal_opens_in_its_own_unit(self):
        calls, _ = run_with("journal")
        self.assertEqual(calls[-1][:4], ["systemd-run", "--user", "--collect", "--quiet"])
        self.assertEqual(calls[-1][5:], ["xdg-terminal-exec", "journalctl", "--user", "-b", "-e", "-u", "drift-bar.service"])

    def test_a_unit_that_runs_again_gets_no_notice(self):
        def run(argv, **kw):
            return subprocess.CompletedProcess(argv, 0, "ActiveState=activating\n" if "show" in argv else "", "")
        with mock.patch("subprocess.run", side_effect=run) as r, redirect_stdout(io.StringIO()):
            heal.failed("drift-bar.service")
        self.assertFalse([c for c in r.call_args_list if c.args[0][0] == "notify-send"])

    def test_no_notification_service_is_no_failure(self):
        calls, out = run_with("", code=1)
        self.assertIn("no notification: no server", out)


class Doctor(unittest.TestCase):
    def report(self, listing):
        out = io.StringIO()
        with redirect_stdout(out):
            doctor.check_failed_units(listing)
        return out.getvalue()

    def test_a_failed_unit_fails_with_the_commands(self):
        out = self.report("drift-bar.service loaded failed failed Drift · Bar\ndrift-failed@drift-bar.service.service loaded failed failed x\n")
        self.assertIn("FAIL", out)
        self.assertIn("drift-bar.service has failed", out)
        self.assertIn("systemctl --user reset-failed drift-bar.service && systemctl --user restart drift-bar.service", out)
        self.assertNotIn("drift-failed@drift-bar", out)

    def test_none_failed(self):
        self.assertIn("no Drift unit has failed", self.report(""))


if __name__ == "__main__":
    unittest.main()


class NoServer(unittest.TestCase):
    """With no notification server on the bus (drift-notifications itself failed), the
    failure notice is Hyprland's own."""

    def run_failed(self, owner):
        calls = []

        def run(argv, **kw):
            calls.append(argv)
            if argv[0] == "busctl":
                return subprocess.CompletedProcess(argv, 0, f"b {owner}\n", "")
            if argv[0] == "systemctl":
                return subprocess.CompletedProcess(argv, 0, "ActiveState=failed\nDescription=Drift notifications\nResult=exit-code\n", "")
            return subprocess.CompletedProcess(argv, 0, "", "")
        with mock.patch.object(heal.subprocess, "run", run), redirect_stdout(io.StringIO()):
            self.assertEqual(heal.failed("drift-notifications.service"), 0)
        return calls

    def test_no_server_uses_hyprland(self):
        calls = self.run_failed("false")
        self.assertFalse(any(c[0] == "notify-send" for c in calls))
        notice = next(c for c in calls if c[:2] == ["hyprctl", "notify"])
        self.assertIn("drift logs drift-notifications.service", notice[-1])

    def test_a_server_gets_the_notification(self):
        calls = self.run_failed("true")
        self.assertTrue(any(c[0] == "notify-send" for c in calls))
        self.assertFalse(any(c[:2] == ["hyprctl", "notify"] for c in calls))
