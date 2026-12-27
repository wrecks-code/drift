"""Bring back open apps (parts/autostart/pickup.py): which app a window is, what goes into the snapshot
and what a login starts from it. The windows themselves: test_hypr.py, tests/showcase/pickup.sh.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).parents[2]
sys.path[:0] = [str(REPO / "bin"), str(REPO / "parts/autostart")]
import pickup  # noqa: E402


def app(i, argv, categories="", cls="", hidden=False, name=""):
    return {"id": i, "name": name or i.title(), "class": cls, "argv": argv, "program": pickup.os.path.basename(pickup.program(argv)),
            "options": [a for a in argv if pickup.OPTION.match(a)], "categories": set(categories.split(";")) - {""}, "hidden": hidden}


KNOWN = {a["id"]: a for a in (
    app("web", ["web-browser"], "Network;WebBrowser"),
    app("notes-work", ["env", "LANG=C", "/usr/bin/notes", "--user-data-dir=/x/work"], "Office", "notes"),
    app("notes", ["/usr/bin/notes"], "Office", "notes"),
    app("files", ["files"], "System"),
    app("term", ["term"], "System;TerminalEmulator"),
    app("chess", ["chess"], "Game"),
    app("photos", ["photos"], "Graphics;Viewer"),
    app("portal", ["portal"], "", hidden=True),
    app("drift-settings", ["drift"]),
)}
LINES = {1: "web-browser", 2: "/usr/bin/notes", 3: "/usr/bin/notes --user-data-dir=/x/work --token=secret", 4: "files", 5: "term"}


def window(cls, pid, ws, monitor="Panel A 1", name="DP-1", floating=0):
    return f"window\t{cls}\t{pid}\t{floating}\t{ws}\t{monitor}\t{name}"


def snap(*lines, table=()):
    return pickup.snapshot("\n".join(lines) + "\n", KNOWN, lambda pid: LINES.get(pid, ""), lambda: list(table))


class Snapshot(unittest.TestCase):
    def test_two_profiles_of_one_class_are_told_apart_and_no_command_line_is_kept(self):
        got = snap(window("notes", 2, 1), window("notes", 3, 2), "shown\t1\tPanel A 1\tDP-1")
        self.assertEqual([(w["app"], w["workspace"]) for w in got["windows"]], [("notes", 1), ("notes-work", 2)])
        self.assertEqual(got["shown"], [{"workspace": 1, "monitor": "Panel A 1", "name": "DP-1"}])
        self.assertNotIn("secret", json.dumps(got))
        self.assertNotIn("/x/work", json.dumps(got))

    def test_what_is_left_out(self):
        got = snap(window("chess", 9, 1), window("photos", 9, 1), window("portal", 9, 1), window("drift-settings", 9, 1),
                   window("unknown", 9, 1), window("files", 4, 1))
        self.assertEqual([w["app"] for w in got["windows"]], ["files"])

    def test_dialogs_come_with_their_app(self):
        got = snap(window("files", 4, 1, floating=1), window("files", 4, 1), window("web", 1, 2, floating=1), window("web", 1, 2, floating=1))
        self.assertEqual([(w["app"], w["floating"]) for w in got["windows"]], [("files", False), ("web", True)])

    def test_two_windows_of_one_program_stay_two(self):
        self.assertEqual(len(snap(window("web", 1, 1), window("web", 1, 2))["windows"]), 2)

    def test_terminals_running_something_are_left_out(self):
        shell, editor = (50, 5, 900, "fish"), (51, 50, 900, "vim")
        self.assertEqual(len(snap(window("term", 5, 1), table=[(5, 1, 0, "term"), shell])["windows"]), 1)
        self.assertEqual(len(snap(window("term", 5, 1), table=[(5, 1, 0, "term"), shell, editor])["windows"]), 0)
        # One process, two windows, one of them busy.
        self.assertEqual(len(snap(window("term", 5, 1), window("term", 5, 2), table=[(5, 1, 0, "term"), shell, editor, (60, 5, 901, "zsh")])["windows"]), 1)


class Save(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-pickup-")
        self.addCleanup(tmp.cleanup)
        self.file = Path(tmp.name) / "autostart/open-apps.json"
        patch = mock.patch.object(pickup, "SNAPSHOT", self.file)
        patch.start()
        self.addCleanup(patch.stop)

    def test_private_and_whole(self):
        full = snap(window("web", 1, 1), window("files", 4, 2))
        self.assertTrue(pickup.save(full, lambda: self.fail("nothing closed")))
        self.assertEqual(self.file.stat().st_mode & 0o777, 0o600)
        self.assertEqual(pickup.load(), full)
        self.assertFalse(pickup.save(full), "the same again is not written")
        self.assertEqual([f.name for f in self.file.parent.iterdir()], [self.file.name])

    def test_windows_closing_on_the_way_down_do_not_count(self):
        full, less = snap(window("web", 1, 1), window("files", 4, 2)), snap(window("web", 1, 1))
        pickup.save(full)
        self.assertFalse(pickup.save(less, lambda: True))
        self.assertEqual(pickup.load(), full)
        self.assertTrue(pickup.save(less, lambda: False), "closed by the user")

    def test_a_broken_file_brings_back_nothing(self):
        self.file.parent.mkdir()
        for text in ("", "{", "[]", '{"version": 2}', '{"version": 1, "windows": [{"app": 1}], "shown": []}'):
            self.file.write_text(text)
            self.assertEqual(pickup.load()["windows"], [], text)


class BringBack(unittest.TestCase):
    def test_what_the_login_starts_is_not_started_twice(self):
        entries = [{"on": True, "command": "gtk-launch web", "name": "Web", "place": None},
                   {"on": True, "command": "notes --user-data-dir=/x/work", "name": "Work", "place": {"class": "notes", "screen": "Panel"}},
                   {"on": False, "command": "gtk-launch files", "name": "Files", "place": None}]
        got = pickup.started_elsewhere(KNOWN, entries, [], {}, '-- hl.exec_cmd("files")\nhl.exec_cmd("term --quiet")\n')
        self.assertEqual(got, {"web": False, "notes-work": True, "term": True})
        saved = snap(window("web", 1, 1), window("notes", 3, 2), window("notes", 2, 3), window("files", 4, 4), "shown\t4\tPanel A 1\tDP-1")
        todo = pickup.groups(saved, KNOWN, got)
        self.assertEqual([(g["app"]["id"], g["start"]) for g in todo], [("files", True), ("web", False), ("notes", True)])

    def test_an_app_that_is_gone_is_skipped(self):
        saved = snap(window("web", 1, 1))
        self.assertEqual(pickup.groups(saved, {}, {}), [])

    def test_profiles_are_announced_by_their_options(self):
        saved = snap(window("notes", 2, 1), window("notes", 3, 2))
        plain, work = (pickup.expectations(g, KNOWN)[0] for g in pickup.groups(saved, KNOWN, {}))
        self.assertEqual((plain["with"], plain["without"]), ([], [["--user-data-dir=/x/work"]]))
        self.assertEqual((work["with"], work["without"]), (["--user-data-dir=/x/work"], []))

    def run_back(self, windows, opens, before=0, gone=99):
        """bring_back for `windows` of web, an app that opens `opens[i]` windows at its i-th start;
        Hyprland is gone after `gone` calls."""
        calls, state = [], {"open": before}

        def start(a):
            calls.append(a["id"])
            state["open"] += opens[min(len(calls), len(opens)) - 1]

        saved = snap(*[window("web", 1, i + 1) for i in range(windows)])
        with mock.patch.multiple(pickup, start=start, open_now=lambda a, k: state["open"], tell=lambda f, v: calls.append(f), WINDOW_WAIT=0.1,
                                 hyprctl=lambda *a: "[]" if len(calls) < gone else "Couldn't connect"), \
                mock.patch.object(pickup.time, "sleep"):
            pickup.bring_back(pickup.groups(saved, KNOWN, {}), saved["shown"], KNOWN)
        return calls

    def test_a_second_start_only_for_a_window_the_app_did_not_open_itself(self):
        self.assertEqual(self.run_back(2, [1]), ["pick_up_expect", "web", "web", "pick_up_done"])
        self.assertEqual(self.run_back(2, [2]), ["pick_up_expect", "web", "pick_up_done"])
        self.assertEqual(self.run_back(1, [1], before=1), ["pick_up_done"], "open already")
        self.assertEqual(self.run_back(2, [0]), ["pick_up_expect", "web", "pick_up_done"], "one that does not open is not tried again")

    def test_nothing_more_starts_once_its_hyprland_is_gone(self):
        self.assertEqual(self.run_back(3, [1], gone=2), ["pick_up_expect", "web"])
        self.assertEqual(self.run_back(1, [1], gone=1), ["pick_up_expect"])

    def test_the_notification_counts_apps(self):
        saved = snap(window("web", 1, 1), window("web", 1, 2), window("files", 4, 3))
        line = pickup.notification(pickup.groups(saved, KNOWN, {}))
        self.assertIn("back=Bring back 2 apps", line)
        self.assertEqual(line[-1], "Web and Files")
        self.assertEqual(pickup.names_line(["A", "B", "C", "D", "E"]), "A, B, C and 2 more")


if __name__ == "__main__":
    unittest.main()
