"""drift-sysupdates on a fake Arch and a fake Ubuntu: the package managers' output from fixtures
(tests/unit/fixtures/sysupdates/), the programs as stand-ins on PATH, the restart files under
DRIFT_SYSROOT. Also doctor's note on it.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import io
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from contextlib import redirect_stdout
from pathlib import Path

REPO = Path(__file__).parents[2]
TOOL = REPO / "parts/updates/drift-sysupdates"
FIX = Path(__file__).parent / "fixtures/sysupdates"
sys.path.insert(0, str(REPO / "bin"))
from drift_lib.doctor import check_sysupdates  # noqa: E402

OS = {"arch": 'NAME="Arch Linux"\nPRETTY_NAME="Arch Linux"\nID=arch\n',
      "ubuntu": 'NAME="Ubuntu"\nPRETTY_NAME="Ubuntu 26.04.1 LTS"\nID=ubuntu\nID_LIKE=debian\n'}


def load_tool():
    """The helper as a module, for its parsers."""
    from importlib.machinery import SourceFileLoader
    import importlib.util
    loader = SourceFileLoader("drift_sysupdates", str(TOOL))
    spec = importlib.util.spec_from_loader("drift_sysupdates", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class Sandbox:
    """A fake system: os-release, a PATH with only the stand-ins named, a state folder, a sysroot."""

    def __init__(self, dist):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.bin = self.dir / "bin"
        self.bin.mkdir()
        self.root = self.dir / "root"
        (self.root / f"usr/lib/modules/{os.uname().release}").mkdir(parents=True)
        (self.dir / "os-release").write_text(OS[dist])
        self.calls = self.dir / "calls.log"

    def program(self, name, out="", code=0, err=""):
        """A stand-in that logs its arguments, prints `out` (a fixture's text), `err` and exits `code`."""
        (self.dir / f"{name}.out").write_text(out)
        (self.dir / f"{name}.err").write_text(err)
        p = self.bin / name
        p.write_text(f'#!/bin/sh\necho "{name} $*" >>"{self.calls}"\n/bin/cat "{self.dir}/{name}.out"\n'
                     f'/bin/cat "{self.dir}/{name}.err" >&2\nexit {code}\n')
        p.chmod(0o755)

    def run(self, *args):
        env = {"PATH": str(self.bin), "HOME": str(self.dir), "XDG_STATE_HOME": str(self.dir / "state"),
               "DRIFT_OS_RELEASE": str(self.dir / "os-release"), "DRIFT_SYSROOT": str(self.root)}
        r = subprocess.run([sys.executable, str(TOOL), *args], capture_output=True, text=True, env=env, timeout=60)
        return r

    def check(self):
        r = self.run()
        assert r.returncode == 0, r.stderr
        return json.loads(r.stdout)

    def state(self):
        return json.loads((self.dir / "state/drift/updates/system.json").read_text())

    def close(self):
        self.tmp.cleanup()


class Parsers(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.t = load_tool()

    def test_checkupdates(self):
        self.assertEqual(self.t.parse_checkupdates((FIX / "checkupdates-arch.txt").read_text()),
                         ["linux", "linux-headers", "mesa", "python-requests"])

    def test_apt_leaves_out_listing_and_notes(self):
        names = self.t.parse_apt((FIX / "apt-upgradable-ubuntu.txt").read_text())
        self.assertEqual(names, ["ansible-core", "apt-transport-https", "apt", "linux-image-generic"])

    def test_flatpak_counts_refs(self):
        self.assertEqual(len(self.t.parse_flatpak((FIX / "flatpak-remote-ls.txt").read_text() + "\n\n")), 5)

    def test_flatpak_apps_by_name_runtimes_counted(self):
        # The apps as the user knows them, not their refs; runtimes and extensions as a count.
        self.assertEqual(self.t.flatpak_apps((FIX / "flatpak-remote-ls.txt").read_text()), (["MarkText", "Jellyfin Desktop"], 3))
        self.assertEqual(self.t.flatpak_apps("app/org.gnome.Maps/x86_64/stable\t\n"), (["Maps"], 0))

    def test_fwupd_only_devices_with_a_release(self):
        self.assertEqual(self.t.parse_fwupd((FIX / "fwupd-get-updates.json").read_text()), ["UEFI dbx"])
        self.assertIsNone(self.t.parse_fwupd("not json"))

    def test_merge_keeps_the_last_count_on_a_failure(self):
        old = {"tool": "pacman", "count": 4, "names": ["a"], "ok": 100, "error": ""}
        new = self.t.merge(old, {"tool": "pacman", "error": "no network"}, 200)
        self.assertEqual((new["count"], new["ok"], new["error"]), (4, 100, "no network"))
        self.assertEqual(self.t.merge(old, {"tool": "pacman", "count": 0, "names": []}, 300)["ok"], 300)
        self.assertIsNone(self.t.merge(old, None, 300))


class Arch(unittest.TestCase):
    def setUp(self):
        self.s = Sandbox("arch")

    def tearDown(self):
        self.s.close()

    def test_counts_every_source(self):
        self.s.program("checkupdates", (FIX / "checkupdates-arch.txt").read_text())
        self.s.program("flatpak", (FIX / "flatpak-remote-ls.txt").read_text())
        self.s.program("fwupdmgr", (FIX / "fwupd-get-updates.json").read_text())
        st = self.s.check()
        self.assertEqual(st["distro"], "arch")
        self.assertEqual((st["packages"]["tool"], st["packages"]["count"]), ("pacman", 4))
        self.assertEqual((st["flatpak"]["count"], st["firmware"]["count"], st["total"]), (5, 1, 10))
        self.assertFalse(st["restart"]["needed"])
        self.assertEqual(st["ok"], st["checked"])
        self.assertEqual(st["command"], "sudo pacman -Syu; flatpak update; fwupdmgr update")
        self.assertEqual(self.s.state(), st)
        calls = self.s.calls.read_text()
        # Only reads: no sync as root, no install.
        self.assertIn("flatpak remote-ls --updates --columns=ref,name", calls)
        self.assertEqual((st["flatpak"]["names"], st["flatpak"]["runtimes"]), (["MarkText", "Jellyfin Desktop"], 3))
        self.assertIn("fwupdmgr get-updates --json --no-metadata-check", calls)
        self.assertNotIn("pacman", calls)

    def test_nothing_waiting(self):
        self.s.program("checkupdates", "", code=2)
        self.s.program("fwupdmgr", '{"Devices": []}', code=2)
        st = self.s.check()
        self.assertEqual((st["packages"]["count"], st["firmware"]["count"], st["total"]), (0, 0, 0))
        # No Flatpak here: no row, no error, nothing in the update line.
        self.assertIsNone(st["flatpak"])
        self.assertEqual(st["command"], "sudo pacman -Syu")

    def test_no_network_keeps_the_last_count_and_says_since_when(self):
        self.s.program("checkupdates", (FIX / "checkupdates-arch.txt").read_text())
        first = self.s.check()
        time.sleep(1.1)
        self.s.program("checkupdates", "", code=1, err="==> ERROR: Cannot fetch updates\n")
        st = self.s.check()
        self.assertEqual(st["packages"]["count"], 4)
        self.assertEqual(st["packages"]["error"], "==> ERROR: Cannot fetch updates")
        self.assertEqual(st["packages"]["ok"], first["checked"])
        self.assertEqual(st["ok"], first["checked"])
        self.assertGreater(st["checked"], st["ok"])

    def test_restart_after_a_new_kernel(self):
        self.s.program("checkupdates", "", code=2)
        (self.s.root / f"usr/lib/modules/{os.uname().release}").rmdir()
        st = self.s.check()
        self.assertTrue(st["restart"]["needed"])
        self.assertIn(os.uname().release, st["restart"]["why"])


class Ubuntu(unittest.TestCase):
    def setUp(self):
        self.s = Sandbox("ubuntu")

    def tearDown(self):
        self.s.close()

    def test_counts_apt_and_says_how_old_the_lists_are(self):
        self.s.program("apt", (FIX / "apt-upgradable-ubuntu.txt").read_text())
        stamp = self.s.root / "var/lib/apt/periodic/update-success-stamp"
        stamp.parent.mkdir(parents=True)
        stamp.touch()
        os.utime(stamp, (1796904748, 1796904748))
        st = self.s.check()
        self.assertEqual((st["packages"]["tool"], st["packages"]["count"], st["packages"]["asOf"]), ("apt", 4, 1796904748))
        self.assertEqual(st["total"], 4)
        self.assertEqual(st["command"], "sudo apt update && sudo apt upgrade")
        self.assertIn("apt list --upgradable", self.s.calls.read_text())
        self.assertNotIn("apt update", self.s.calls.read_text())

    def test_restart_required_names_the_packages(self):
        self.s.program("apt", "Listing...\n")
        (self.s.root / "run").mkdir()
        (self.s.root / "run/reboot-required").touch()
        (self.s.root / "run/reboot-required.pkgs").write_text("linux-image-7.0.0-49-generic\nlinux-base\nlinux-base\n")
        st = self.s.check()
        self.assertEqual(st["restart"], {"needed": True, "why": "linux-image-7.0.0-49-generic, linux-base"})
        self.assertEqual(st["total"], 0)

    def test_firmware_failure_is_its_own(self):
        self.s.program("apt", "Listing...\n")
        self.s.program("fwupdmgr", "", code=1, err="Failed to connect to daemon\n")
        st = self.s.check()
        self.assertEqual(st["firmware"]["error"], "Failed to connect to daemon")
        self.assertEqual(st["firmware"]["ok"], 0)
        self.assertEqual(st["packages"]["error"], "")
        self.assertEqual(st["ok"], 0)

    def test_show_reads_without_checking(self):
        self.assertEqual(json.loads(self.s.run("--show").stdout), {})
        self.assertFalse(self.s.calls.exists())


def doctor(state, now):
    with tempfile.TemporaryDirectory() as d:
        p = Path(d) / "system.json"
        if state is not None:
            p.write_text(json.dumps(state))
        out = io.StringIO()
        with redirect_stdout(out):
            check_sysupdates(p, now)
        return out.getvalue()


class Doctor(unittest.TestCase):
    def test_not_counted_yet_is_fine(self):
        self.assertNotIn("WARN", doctor(None, 1000))

    def test_counts_and_restart(self):
        out = doctor({"checked": 1000, "packages": {"count": 3}, "flatpak": None, "firmware": {"count": 0},
                      "restart": {"needed": True}}, 1000)
        self.assertIn("3 packages, 0 firmware · restart needed", out)
        self.assertNotIn("WARN", out)

    def test_old_count_warns(self):
        self.assertIn("drift-sysupdates.timer", doctor({"checked": 1000}, 1000 + 3 * 86400))

    def test_a_source_silent_for_days_warns(self):
        st = {"checked": 900000, "packages": {"count": 3, "ok": 100, "error": "no network"}}
        self.assertIn("packages not counted since", doctor(st, 900000))
        st["packages"]["ok"] = 899000
        self.assertNotIn("WARN", doctor(st, 900000))


if __name__ == "__main__":
    unittest.main()
