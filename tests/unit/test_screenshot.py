"""drift-screenshot: the file, the folder, the grimblast command line and the notification, against
stand-ins for grimblast, hyprpicker, satty, notify-send, xdg-user-dir and xdg-open. Nothing is captured.
The frozen screen's lifetime: it ends with the selection, on a second key press, on `stop` and
after the time limit; nothing is frozen over the password dialog. The colour picker and the
notification's "Edit"."""
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

TOOL = Path(__file__).parents[2] / "bin/drift-screenshot"

# Writes its arguments; the last one is the file, made unless the selection is cancelled.
GRIMBLAST = """#!/bin/bash
printf '%s\\n' "$*" >"$STUBS/grim.args"
printf '%s\\n' "$SLURP_ARGS" >"$STUBS/grim.slurp"
printf '%s' "${SLURP_RECTS-unset}" >"$STUBS/grim.rects"
[[ -n ${SHOT_CANCEL:-} ]] && exit 1
# A selection nobody finishes (slurp waiting): it ends when its child is killed, like Esc.
if [[ -n ${SHOT_WAIT:-} ]]; then sleep 60 & echo $! >"$STUBS/slurp.pid"; wait; exit 1; fi
# A PNG header of SHOT_SIZE (WxH, default 1920x1080): signature, IHDR length and type, width, height.
be32() { printf "$(printf '\\\\%03o\\\\%03o\\\\%03o\\\\%03o' $(($1>>24&255)) $(($1>>16&255)) $(($1>>8&255)) $(($1&255)))"; }
w=${SHOT_SIZE:-1920x1080}; h=${w#*x}; w=${w%x*}
{ printf '\\211PNG\\r\\n\\032\\n\\0\\0\\0\\rIHDR'; be32 "$w"; be32 "$h"; } >"${@: -1}"
"""
WLCOPY = """#!/bin/sh
cat >"$STUBS/clipboard"
"""
HYPRCTL = """#!/bin/sh
cat "$STUBS/hypr-$1.json"
"""
# The frozen screen: notes its pid and arguments, runs until it is ended. As the colour picker
# (-f hex) with PICK_COLOR set it prints that colour at once; PICK_COLOR empty is Esc.
HYPRPICKER = """#!/bin/sh
echo $$ >>"$STUBS/hyprpicker.pids"
printf '%s\\n' "$*" >"$STUBS/hyprpicker.args"
case "$* ${PICK_COLOR+set}" in "-f hex"*set) [ -n "$PICK_COLOR" ] && printf '%s\\n' "$PICK_COLOR"; exit 0 ;; esac
exec sleep 60
"""
# The editor: notes its arguments; with SATTY_SAVE it writes that text to the output file,
# SATTY_CLIP stands for something the user copied while it was open.
SATTY = """#!/bin/sh
printf '%s\\n' "$*" >"$STUBS/satty.args"
[ -n "${SATTY_CLIP:-}" ] && printf '%s' "$SATTY_CLIP" >"$STUBS/clipboard"
[ -n "${SATTY_SAVE:-}" ] && printf '%s' "$SATTY_SAVE" >"$4"
exit 0
"""
# pgrep -x answers from a file (no real process of the user is ever named), the rest is the real one.
PGREP = """#!/bin/sh
case " $* " in *" -x "*)
    for name; do :; done
    [ -s "$STUBS/pgrep-$name" ] && cat "$STUBS/pgrep-$name" && exit 0; exit 1 ;;
esac
exec /usr/bin/pgrep "$@"
"""
NOTIFY = """#!/bin/sh
printf '%s\\n' "$*" >>"$STUBS/notify.log"
# One answer, however many actions (-A): the first word of NOTIFY_PICK this notification offers.
for pick in ${NOTIFY_PICK:-}; do
    case " $* " in *" -A $pick="*) echo "$pick"; break ;; esac
done
"""
XDG_USER_DIR = """#!/bin/sh
echo "$HOME/Bilder"
"""
XDG_OPEN = """#!/bin/sh
printf '%s\\n' "$*" >"$STUBS/open.log"
"""


def monitor(name, x, workspace, special=0):
    return {"name": name, "x": x, "activeWorkspace": {"id": workspace}, "specialWorkspace": {"id": special, "name": "special:s" if special else ""}}


def window(x, y, w, h, workspace, floating=False, focus=0, **extra):
    return {"at": [x, y], "size": [w, h], "workspace": {"id": workspace}, "floating": floating, "mapped": True, "hidden": False,
            "fullscreen": 0, "focusHistoryID": focus, **extra}


MONITORS = [monitor("DP-4", 0, 1), monitor("DP-9", 2560, 2), monitor("DP-6", 5120, 3)]


class Screenshot(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-shot-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.stubs = self.root / "stubs"
        self.stubs.mkdir()
        for name, body in (("grimblast", GRIMBLAST), ("notify-send", NOTIFY), ("xdg-user-dir", XDG_USER_DIR), ("xdg-open", XDG_OPEN), ("wl-copy", WLCOPY), ("hyprctl", HYPRCTL),
                           ("hyprpicker", HYPRPICKER), ("pgrep", PGREP)):
            (self.stubs / name).write_text(body)
            (self.stubs / name).chmod(0o755)
        self.env = {**os.environ, "PATH": f"{self.stubs}:{os.environ['PATH']}", "STUBS": str(self.stubs), "HOME": str(self.root),
                    "DRIFT_SCREENSHOT_SETTLE": "0", "DRIFT_SCREENSHOT_SETTINGS": str(self.root / "settings.json"),
                    # "Nothing was chosen within 30 s" must not depend on how fast this machine is: a full
                    # test run under load took 32 s for a cancelled selection and got the timeout's note.
                    # Only the tests of the limit set a short one (0.5 s).
                    "DRIFT_SCREENSHOT_LIMIT": "3600"}
        self.set_after("both")
        self.env.pop("XDG_SCREENSHOTS_DIR", None)
        self.set_hypr(MONITORS, [], [])
        (self.stubs / "hypr-workspaces.json").write_text("[]")
        self.set_layers([])
        self.run_dir = self.root / "run"
        self.run_dir.mkdir()
        self.env["XDG_RUNTIME_DIR"] = str(self.run_dir)
        self.pidfile = self.run_dir / "drift/screenshot/pid"

    def set_after(self, value):
        (self.root / "settings.json").write_text(json.dumps({"driftScreenshots": {"afterShot": value}}))

    def set_layers(self, namespaces):
        levels = {"3": [{"namespace": n, "pid": 1} for n in namespaces]}
        (self.stubs / "hypr-layers.json").write_text(json.dumps({"DP-4": {"levels": levels}}))

    def freezes(self):
        pids = self.stubs / "hyprpicker.pids"
        return [int(p) for p in pids.read_text().split()] if pids.exists() else []

    def alive(self, pid):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return False
        # A zombie of the test's own child counts as gone.
        try:
            return Path(f"/proc/{pid}/stat").read_text().split(") ")[1][0] != "Z"
        except (FileNotFoundError, IndexError):
            return False

    def start(self, mode, **env):
        p = subprocess.Popen([str(TOOL), mode], env={**self.env, **env}, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(lambda: p.poll() is None and p.kill())
        for _ in range(100):
            if (self.stubs / "slurp.pid").exists() and self.pidfile.exists():
                return p
            time.sleep(0.05)
        self.fail("the selection never started")

    def set_hypr(self, monitors, clients, workspaces):
        for name, data in (("monitors", monitors), ("clients", clients), ("workspaces", workspaces)):
            (self.stubs / f"hypr-{name}.json").write_text(json.dumps(data))

    def rects(self):
        return (self.stubs / "grim.rects").read_text().splitlines()

    def run_tool(self, mode, **env):
        return subprocess.run([str(TOOL), mode], env={**self.env, **env}, capture_output=True, timeout=10).returncode

    def files(self):
        return list((self.root / "Bilder/Screenshots").glob("Screenshot_*.png"))

    def test_saves_in_the_pictures_folder_and_copies(self):
        self.assertEqual(self.run_tool("output", NOTIFY_PICK="open"), 0)
        files = self.files()
        self.assertEqual(len(files), 1)
        args = (self.stubs / "grim.args").read_text()
        self.assertTrue(args.startswith("save output "))
        self.assertIn(str(files[0]), args)
        self.assertRegex(files[0].name, r"^Screenshot_\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}\.png$")
        note = (self.stubs / "notify.log").read_text()
        self.assertIn("Screenshot saved and copied", note)
        self.assertIn(files[0].name, note)
        self.assertIn("open=Open", note)
        self.assertEqual((self.stubs / "open.log").read_text().strip(), str(files[0]))

    def test_copy_only_keeps_no_file_and_offers_only_save(self):
        self.add_satty()
        self.set_after("copy")
        self.assertEqual(self.run_tool("output"), 0)
        self.assertEqual(self.files(), [])
        previews = list(self.run_dir.glob("drift/screenshot/shot.*.png"))
        self.assertEqual(len(previews), 1)
        self.assertIn("-i " + str(previews[0]), self.notes())
        self.assertFalse((self.root / "Bilder/Screenshots").exists())
        self.assertGreater(len((self.stubs / "clipboard").read_bytes()), 0)
        note = self.notes()
        self.assertIn("Screenshot copied", note)
        self.assertEqual(note.count("-A"), 1)
        self.assertIn("-A save=Save", note)
        self.assertFalse((self.stubs / "open.log").exists())

    def test_copy_only_save_moves_the_shot_to_the_folder_and_says_so(self):
        self.add_satty()
        self.set_after("copy")
        self.assertEqual(self.run_tool("output", NOTIFY_PICK="save open"), 0)
        files = self.files()
        self.assertEqual(len(files), 1)
        self.assertEqual(files[0].read_bytes(), (self.stubs / "clipboard").read_bytes())
        self.assertEqual(list(self.run_dir.glob("drift/screenshot/shot.*")), [])
        copied, saved = self.notes().splitlines()
        self.assertIn("Screenshot copied", copied)
        self.assertIn(f"-i {files[0]} -A open=Open -A edit=Edit Screenshot saved {files[0].name}", saved)
        self.assertEqual((self.stubs / "open.log").read_text().strip(), str(files[0]))

    def test_copy_only_save_says_when_the_folder_cannot_be_written(self):
        self.set_after("copy")
        (self.root / "Bilder").write_text("a file where the folder should be")
        self.assertEqual(self.run_tool("output", NOTIFY_PICK="save"), 1)
        self.assertIn("Screenshot not saved", self.notes())
        self.assertEqual(len(list(self.run_dir.glob("drift/screenshot/shot.*.png"))), 1)

    def test_copy_only_prunes_old_previews(self):
        old = self.run_dir / "drift/screenshot/shot.1.png"
        old.parent.mkdir(parents=True)
        old.write_bytes(b"x")
        os.utime(old, (time.time() - 7200,) * 2)
        self.set_after("copy")
        # One whose notification still offers "Save": its script waits.
        waiting = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(60)", "drift-screenshot"])
        self.addCleanup(lambda: (waiting.kill(), waiting.wait()))
        offered = old.with_name(f"shot.{waiting.pid}.png")
        offered.write_bytes(b"x")
        os.utime(offered, (time.time() - 7200,) * 2)
        self.run_tool("output")
        self.assertFalse(old.exists())
        self.assertTrue(offered.exists())

    def test_copy_only_is_the_default_without_a_setting(self):
        (self.root / "settings.json").unlink()
        self.run_tool("output")
        self.assertEqual(self.files(), [])
        self.assertIn("Screenshot copied", self.notes())
        self.assertTrue((self.stubs / "clipboard").exists())

    def test_copy_only_removes_its_file_when_the_selection_is_cancelled_or_a_dot(self):
        self.set_after("copy")
        self.run_tool("area", SHOT_CANCEL="1")
        (self.stubs / "clipboard").write_text("before")
        self.run_tool("area", SHOT_SIZE="1x2")
        self.assertEqual((self.stubs / "clipboard").read_text(), "before")
        self.assertEqual(list(self.run_dir.glob("drift/screenshot/shot.*")), [])

    def test_save_only_saves_and_leaves_the_clipboard(self):
        self.set_after("save")
        self.assertEqual(self.run_tool("output", NOTIFY_PICK="open"), 0)
        self.assertEqual(len(self.files()), 1)
        self.assertFalse((self.stubs / "clipboard").exists())
        self.assertIn("Screenshot saved", self.notes())
        self.assertNotIn("copied", self.notes())
        self.assertIn("open=Open", self.notes())
        self.assertEqual((self.stubs / "open.log").read_text().strip(), str(self.files()[0]))

    def test_save_only_edit_does_not_copy_the_edited_picture(self):
        self.add_satty()
        self.set_after("save")
        self.run_tool("output", NOTIFY_PICK="edit", SATTY_SAVE="edited")
        self.assertEqual(self.files()[0].read_text(), "edited")
        self.assertFalse((self.stubs / "clipboard").exists())

    def test_an_unknown_setting_falls_back_to_copy_only(self):
        self.set_after("bogus")
        self.run_tool("output")
        self.assertEqual(self.files(), [])
        self.assertIn("Screenshot copied", self.notes())

    def test_the_region_is_frozen_the_window_is_not(self):
        self.run_tool("area")
        self.assertTrue((self.stubs / "grim.args").read_text().startswith("save area "))
        self.assertIn("-B 00000066", (self.stubs / "grim.slurp").read_text())
        self.assertEqual((self.stubs / "hyprpicker.args").read_text().split(), ["-r", "-z"])
        self.assertEqual(len(self.freezes()), 1)
        self.run_tool("active")
        self.assertTrue((self.stubs / "grim.args").read_text().startswith("save active "))
        self.assertEqual(len(self.freezes()), 1)

    def test_the_freeze_ends_with_the_selection(self):
        self.run_tool("area")
        self.assertFalse(self.alive(self.freezes()[0]))
        self.assertFalse(self.pidfile.exists())
        self.run_tool("area", SHOT_CANCEL="1")
        self.assertEqual([p for p in self.freezes() if self.alive(p)], [])

    def test_nothing_is_frozen_over_the_password_dialog(self):
        self.set_layers(["drift-bar", "drift-polkit"])
        self.assertEqual(self.run_tool("area"), 0)
        self.assertEqual(self.freezes(), [])
        self.assertEqual(len(self.files()), 1)
        self.assertIn("The screen was not frozen: the password dialog had the keyboard.", (self.stubs / "notify.log").read_text())

    def test_a_second_press_ends_the_selection_and_the_freeze(self):
        p = self.start("area", SHOT_WAIT="1")
        freeze = self.freezes()[0]
        self.assertTrue(self.alive(freeze))
        t = time.monotonic()
        self.assertEqual(self.run_tool("area"), 0)
        self.assertLess(time.monotonic() - t, 3)
        p.wait(timeout=5)
        self.assertFalse(self.alive(freeze))
        self.assertFalse(self.alive(int((self.stubs / "slurp.pid").read_text())))
        self.assertEqual(self.files(), [])
        self.assertFalse(self.pidfile.exists())
        # The second press only stopped: no second freeze, no second selection.
        self.assertEqual(len(self.freezes()), 1)

    def test_any_screenshot_key_ends_a_running_selection(self):
        p = self.start("area", SHOT_WAIT="1")
        self.assertEqual(self.run_tool("output"), 0)
        p.wait(timeout=5)
        self.assertEqual(self.files(), [])
        self.assertFalse(self.alive(self.freezes()[0]))

    def test_a_selection_without_a_choice_ends_by_itself(self):
        p = self.start("area", SHOT_WAIT="1", DRIFT_SCREENSHOT_LIMIT="0.5")
        p.wait(timeout=6)
        self.assertFalse(self.alive(self.freezes()[0]))
        self.assertFalse(self.alive(int((self.stubs / "slurp.pid").read_text())))
        self.assertEqual(self.files(), [])
        self.assertIn("Screenshot cancelled", (self.stubs / "notify.log").read_text())

    def test_stop_ends_the_selection_and_any_other_freeze(self):
        p = self.start("area", SHOT_WAIT="1")
        # A selection or freeze this tool did not start (a recording's slurp, a stray hyprpicker).
        stray = subprocess.Popen(["sleep", "60"])
        self.addCleanup(lambda: stray.poll() is None and stray.kill())
        (self.stubs / "pgrep-hyprpicker").write_text(f"{stray.pid}\n")
        self.assertEqual(self.run_tool("stop"), 0)
        p.wait(timeout=5)
        self.assertFalse(self.alive(self.freezes()[0]))
        self.assertEqual(stray.wait(timeout=5), -signal.SIGTERM)
        self.assertFalse(self.pidfile.exists())

    def test_stop_with_nothing_running_does_nothing(self):
        self.assertEqual(self.run_tool("stop"), 0)
        self.assertFalse((self.stubs / "grim.args").exists())
        self.assertFalse((self.stubs / "notify.log").exists())

    def test_a_lock_left_by_a_killed_grimblast_is_removed(self):
        lock = self.run_dir / "grimblast.lock"
        lock.touch()
        self.run_tool("output")
        self.assertFalse(lock.exists())
        # While a grimblast runs, its lock is its own.
        lock.touch()
        (self.stubs / "pgrep-grimblast").write_text("1\n")
        self.run_tool("output")
        self.assertTrue(lock.exists())

    def test_no_click_on_the_notification_opens_nothing(self):
        self.run_tool("output")
        self.assertFalse((self.stubs / "open.log").exists())

    def test_without_xdg_user_dir_it_is_home_pictures(self):
        (self.stubs / "xdg-user-dir").write_text("#!/bin/sh\nexit 1\n")
        self.run_tool("output")
        self.assertEqual(len(list((self.root / "Pictures/Screenshots").glob("*.png"))), 1)

    def test_the_clipboard_gets_the_picture(self):
        self.run_tool("output")
        self.assertEqual((self.stubs / "clipboard").read_bytes(), self.files()[0].read_bytes())

    def test_a_click_boxes_every_visible_window_on_every_monitor(self):
        tiled = [window(0, 0, 1280, 1400, 1, focus=3), window(2560, 0, 2560, 1440, 2, focus=4), window(5120, 0, 2560, 1440, 3, focus=5)]
        floating = [window(500, 300, 900, 700, 1, True, 0), window(3000, 200, 1000, 800, 2, True, 1), window(5800, 100, 600, 500, 3, True, 2)]
        hidden = [window(0, 0, 10, 10, 9), window(0, 0, 20, 20, 1, hidden=True), window(0, 0, 30, 30, 1, mapped=False), window(0, 0, 0, 0, 1)]
        self.set_hypr(MONITORS, tiled + hidden + floating, [{"id": 1, "hasfullscreen": False}])
        self.run_tool("area")
        self.assertEqual(self.rects(), [
            "5120,0 2560x1440", "2560,0 2560x1440", "0,0 1280x1400",
            "5800,100 600x500", "3000,200 1000x800", "500,300 900x700",
        ])

    def test_a_fullscreen_workspace_offers_only_the_fullscreen_window(self):
        self.set_hypr(MONITORS, [window(0, 0, 2560, 1440, 1, fullscreen=2), window(100, 100, 400, 400, 1, True)], [{"id": 1, "hasfullscreen": True}])
        self.run_tool("area")
        self.assertEqual(self.rects(), ["0,0 2560x1440"])

    def test_a_special_workspace_window_is_offered(self):
        monitors = [monitor("DP-4", 0, 1, special=-98)]
        self.set_hypr(monitors, [window(0, 0, 800, 600, 1), window(100, 100, 600, 400, -98, True)], [])
        self.run_tool("area")
        self.assertEqual(self.rects(), ["0,0 800x600", "100,100 600x400"])

    def test_boxes_are_only_for_the_area(self):
        self.set_hypr(MONITORS, [window(0, 0, 800, 600, 1)], [])
        self.run_tool("output")
        self.assertEqual(self.rects(), ["unset"])

    def test_without_hyprctl_grimblast_builds_its_own_boxes(self):
        (self.stubs / "hyprctl").write_text("#!/bin/sh\nexit 1\n")
        self.run_tool("area")
        self.assertEqual(self.rects(), ["unset"])

    def test_a_dot_saves_nothing_keeps_the_clipboard_and_says_so(self):
        (self.stubs / "clipboard").write_text("before")
        self.assertEqual(self.run_tool("area", SHOT_SIZE="1x2"), 0)
        self.assertEqual(self.files(), [])
        self.assertEqual((self.stubs / "clipboard").read_text(), "before")
        self.assertIn("Nothing saved", (self.stubs / "notify.log").read_text())
        self.assertIn("1x2", (self.stubs / "notify.log").read_text())

    def test_a_thin_selection_is_too_small_too(self):
        self.run_tool("area", SHOT_SIZE="800x3")
        self.assertEqual(self.files(), [])

    def test_the_smallest_accepted_selection(self):
        self.run_tool("area", SHOT_SIZE="4x4")
        self.assertEqual(len(self.files()), 1)

    def test_escape_in_the_selection_saves_and_says_nothing(self):
        self.assertEqual(self.run_tool("area", SHOT_CANCEL="1"), 0)
        self.assertEqual(self.files(), [])
        self.assertEqual(self.notes(), "")

    def add_satty(self):
        (self.stubs / "satty").write_text(SATTY)
        (self.stubs / "satty").chmod(0o755)

    def notes(self):
        log = self.stubs / "notify.log"
        return log.read_text() if log.exists() else ""

    def test_edit_is_offered_only_with_satty(self):
        if any((Path(d) / "satty").exists() for d in os.environ["PATH"].split(":")):
            self.skipTest("satty is installed on this machine")
        self.run_tool("output")
        self.assertNotIn("edit=Edit", self.notes())
        self.add_satty()
        self.run_tool("output")
        self.assertIn("-A open=Open -A edit=Edit", self.notes())

    def test_edit_opens_the_shot_and_a_save_replaces_file_and_clipboard(self):
        self.add_satty()
        self.run_tool("output", NOTIFY_PICK="edit", SATTY_SAVE="edited")
        file = self.files()[0]
        self.assertEqual((self.stubs / "satty.args").read_text().split(), ["--filename", str(file), "--output-filename", str(file)])
        self.assertEqual(file.read_text(), "edited")
        self.assertEqual((self.stubs / "clipboard").read_text(), "edited")
        self.assertFalse((self.stubs / "open.log").exists())

    def test_edit_closed_without_saving_leaves_the_clipboard(self):
        self.add_satty()
        self.run_tool("output", NOTIFY_PICK="edit", SATTY_CLIP="something copied since")
        self.assertTrue((self.stubs / "satty.args").exists())
        self.assertEqual((self.stubs / "clipboard").read_text(), "something copied since")

    def test_the_colour_picker_copies_the_hex_value(self):
        self.assertEqual(self.run_tool("color", PICK_COLOR="#1A2b3C"), 0)
        self.assertEqual((self.stubs / "hyprpicker.args").read_text().split(), ["-f", "hex", "-b", "-q", "-r"])
        self.assertEqual((self.stubs / "clipboard").read_text(), "#1A2b3C")
        self.assertIn("Colour copied #1A2b3C", self.notes())
        self.assertFalse(self.pidfile.exists())
        self.assertFalse((self.stubs / "grim.args").exists())

    def test_escape_in_the_colour_picker_copies_and_says_nothing(self):
        self.assertEqual(self.run_tool("color", PICK_COLOR=""), 0)
        self.assertFalse((self.stubs / "clipboard").exists())
        self.assertEqual(self.notes(), "")

    def start_picker(self, **env):
        p = subprocess.Popen([str(TOOL), "color"], env={**self.env, **env}, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(lambda: p.poll() is None and p.kill())
        for _ in range(100):
            if self.freezes() and self.pidfile.exists():
                return p
            time.sleep(0.05)
        self.fail("the colour picker never started")

    def test_the_key_again_and_stop_end_the_colour_picker(self):
        for second in ("color", "stop"):
            p = self.start_picker()
            freeze = self.freezes()[-1]
            self.assertEqual(self.run_tool(second), 0)
            p.wait(timeout=5)
            self.assertFalse(self.alive(freeze), second)
            self.assertFalse(self.pidfile.exists(), second)
        self.assertFalse((self.stubs / "clipboard").exists())

    def test_the_colour_picker_ends_by_itself(self):
        p = self.start_picker(DRIFT_SCREENSHOT_LIMIT="0.5")
        p.wait(timeout=6)
        self.assertFalse(self.alive(self.freezes()[0]))
        self.assertIn("Colour picker cancelled", self.notes())

    def test_unknown_mode(self):
        self.assertEqual(self.run_tool("bogus"), 2)

    # ---- text: tesseract reads the region, the text goes to the clipboard ----

    def add_tesseract(self, langs=("eng",)):
        (self.stubs / "tesseract").write_text("""#!/bin/sh
if [ "$1" = --list-langs ]; then echo 'List of available languages in "/usr/share/tessdata/" (%d):'; printf '%%s\\n' %s; exit 0; fi
printf '%%s\\n' "$*" >"$STUBS/tess.args"
printf '%%b' "${TESS_TEXT:-}"
""" % (len(langs), " ".join(langs)))
        (self.stubs / "tesseract").chmod(0o755)

    def test_text_copies_the_region_text_and_keeps_no_picture(self):
        self.add_tesseract()
        self.assertEqual(self.run_tool("text", TESS_TEXT="\\n  \\nHello there  \\nsecond line\\n\\f\\n", LANG="C.UTF-8"), 0)
        self.assertTrue((self.stubs / "grim.args").read_text().startswith("save area "))
        self.assertEqual((self.stubs / "clipboard").read_text(), "Hello there\nsecond line")
        self.assertIn("Copied 2 lines", self.notes())
        self.assertIn("-l eng", (self.stubs / "tess.args").read_text())
        self.assertEqual(list(self.run_dir.glob("drift/screenshot/shot.*.png")), [])
        self.assertFalse((self.root / "Bilder/Screenshots").exists())

    def test_text_none_found_leaves_the_clipboard_alone(self):
        self.add_tesseract()
        self.assertEqual(self.run_tool("text", TESS_TEXT=" \\n\\f"), 0)
        self.assertFalse((self.stubs / "clipboard").exists())
        self.assertIn("No text found", self.notes())

    def test_text_languages_follow_the_dates_language_if_installed(self):
        self.add_tesseract(("eng", "deu", "osd"))
        self.run_tool("text", TESS_TEXT="Hallo", LANG="de_DE.UTF-8", LC_ALL="", LC_TIME="")
        self.assertIn("-l deu+eng", (self.stubs / "tess.args").read_text())
        (self.root / "settings.json").write_text(json.dumps({"driftRegion": {"dateLanguage": "english"}}))
        self.run_tool("text", TESS_TEXT="Hello", LANG="de_DE.UTF-8", LC_ALL="", LC_TIME="")
        self.assertIn("-l eng", (self.stubs / "tess.args").read_text())
        self.add_tesseract(("eng",))
        (self.root / "settings.json").write_text("{}")
        self.run_tool("text", TESS_TEXT="Bonjour", LANG="fr_FR.UTF-8", LC_ALL="", LC_TIME="")
        self.assertIn("-l eng", (self.stubs / "tess.args").read_text())

    def test_text_without_tesseract_says_what_to_install(self):
        env = {**self.env, "PATH": f"{self.stubs}:/usr/bin:/bin"}
        if shutil.which("tesseract", path=env["PATH"]):
            self.skipTest("tesseract is installed in /usr/bin: no way to hide it")
        r = subprocess.run([str(TOOL), "text"], env=env, capture_output=True, timeout=10)
        self.assertEqual(r.returncode, 1)
        self.assertIn("tesseract is not installed", self.notes())
        self.assertFalse((self.stubs / "grim.args").exists())

    @unittest.skipUnless(shutil.which("tesseract"), "tesseract is not installed (optional, drift deps): the real text recognition is not tested")
    def test_text_real_tesseract_reads_a_known_picture(self):
        magick = shutil.which("magick") or shutil.which("convert")
        if not magick:
            self.skipTest("ImageMagick is not installed: no picture with known text to read")
        picture = self.root / "known.png"
        subprocess.run([magick, "-size", "900x160", "xc:white", "-fill", "black", "-pointsize", "64", "-draw", "text 30,110 'Drift copies text'", str(picture)], check=True)
        (self.stubs / "grimblast").write_text(f'#!/bin/sh\ncp "{picture}" "${{@: -1}}"\n'.replace("${@: -1}", "$(eval echo \\${$#})"))
        (self.stubs / "grimblast").chmod(0o755)
        self.assertEqual(self.run_tool("text"), 0)
        self.assertIn("Drift copies text", (self.stubs / "clipboard").read_text())


if __name__ == "__main__":
    unittest.main()
