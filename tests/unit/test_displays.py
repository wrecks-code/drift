"""drift-displays: change, countdown, keep and monitors.lua, against a stand-in hyprctl in a temp
folder. The real Hyprland is never asked."""
import json
import re
import os
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

TOOL = Path(__file__).parents[2] / "bin/drift-displays"

HYPRCTL = """#!/bin/sh
case "$*" in
*monitors*) cat "$XDG_CONFIG_HOME/monitors.json" ;;
*clients*) cat "$XDG_CONFIG_HOME/clients.json" ;;
*getoption*) echo '{"int": 0}' ;;
eval*) printf '%s\\n' "$2" >>"$XDG_CONFIG_HOME/eval.log"; echo ok ;;
esac
"""


def monitor(name, desc, x, **extra):
    return {"name": name, "description": desc, "width": 2560, "height": 1440, "refreshRate": 143.998, "x": x, "y": 0,
            "scale": 1, "transform": 0, "vrr": False, "disabled": False, "mirrorOf": "none", "currentFormat": "XRGB8888",
            "colorManagementPreset": "srgb", "sdrBrightness": 1, "sdrSaturation": 1,
            "availableModes": ["2560x1440@144.00Hz", "2560x1440@120.00Hz", "1920x1080@60.00Hz"],
            "activeWorkspace": {"id": x // 2560 + 1}, "specialWorkspace": {"id": 0}, "hardwareDetails": {"hdr": False}, **extra}


MONITORS = [
    monitor("DP-4", "Maker Left 1", 0),
    monitor("DP-6", "Maker Middle 2", 2560, currentFormat="XBGR2101010", colorManagementPreset="edid", hardwareDetails={"hdr": True}),
    monitor("DP-5", "Maker Right 3", 5120),
]

SAVED = """-- mine
hl.monitor({
    output = "desc:Maker Middle",   -- the OLED
    mode = "2560x1440@144.00",
    position = "2560x0",
    scale = 1,
    bitdepth = 10,
    cm = "edid",
    sdr_max_luminance = 250,
})
-- hl.monitor({ output = "desc:Maker Left 1", scale = 2 })
hl.monitor({ output = "desc:Elsewhere", mode = "preferred" })
"""


class Displays(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-displays-")
        self.addCleanup(tmp.cleanup)
        self.config = Path(tmp.name)
        (self.config / "stubs").mkdir()
        (self.config / "hypr").mkdir()
        hyprctl = self.config / "stubs/hyprctl"
        hyprctl.write_text(HYPRCTL)
        hyprctl.chmod(0o755)
        self.lua = self.config / "hypr/monitors.lua"
        self.lua.write_text(SAVED)
        self.world(MONITORS, [])
        (self.config / "xdg").mkdir()
        self.env = {**os.environ, "XDG_CONFIG_HOME": str(self.config), "DRIFT_DISPLAYS_STATE": str(self.config / "run"),
                    "XDG_RUNTIME_DIR": str(self.config / "xdg"), "XDG_STATE_HOME": str(self.config / "state"),
                    # The countdown of a change nobody answers: long enough that no machine under load
                    # reaches it while a test answers; the tests of the countdown set a short one.
                    "DRIFT_DISPLAYS_TIMEOUT": "3600", "PATH": f"{self.config / 'stubs'}:{os.environ['PATH']}"}

    def world(self, monitors, clients):
        (self.config / "monitors.json").write_text(json.dumps(monitors))
        (self.config / "clients.json").write_text(json.dumps(clients))

    def tool(self, *args):
        return subprocess.run([str(TOOL), *args], env=self.env, capture_output=True, text=True, timeout=30)

    def start(self, *args):
        p = subprocess.Popen([str(TOOL), "try", *args], env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.addCleanup(p.communicate)
        self.addCleanup(p.kill)
        end = time.time() + 15
        while not (self.config / "eval.log").exists():
            self.assertIsNone(p.poll(), "try ended early")
            self.assertLess(time.time(), end, "nothing was applied")
            time.sleep(0.02)
        return p

    def evals(self):
        return (self.config / "eval.log").read_text().splitlines()

    def test_no_answer_goes_back(self):
        self.env["DRIFT_DISPLAYS_TIMEOUT"] = "0.3"
        r = self.tool("try", "Maker Left 1", "mode", "2560x1440@120.00")
        self.assertEqual(r.returncode, 0, r.stderr)
        new, old = self.evals()
        self.assertIn('mode = "2560x1440@120.00"', new)
        self.assertIn('mode = "2560x1440@143.998"', old)
        self.assertEqual(new.count("hl.monitor"), 1, "only the changed monitor is touched")
        self.assertIn('output = "desc:Maker Left 1"', new)
        self.assertEqual(self.lua.read_text(), SAVED)
        self.assertEqual(json.loads(self.tool("state").stdout)["pending"], None)

    def test_keep_saves_only_the_change(self):
        p = self.start("Maker Middle 2", "mode", "2560x1440@120.00")
        self.assertGreater(json.loads(self.tool("state").stdout)["pending"]["left"], 20)
        self.tool("keep")
        self.assertEqual(p.wait(15), 0)
        self.assertEqual(len(self.evals()), 1, "kept: nothing goes back")
        text = self.lua.read_text()
        self.assertTrue(text.startswith("-- mine\nhl.monitor({ output = \"desc:Maker Middle 2\""), text)
        for part in ('mode = "2560x1440@120.00"', "bitdepth = 10", 'cm = "edid"', "sdr_max_luminance = 250"):
            self.assertIn(part, text)
        self.assertIn('-- hl.monitor({ output = "desc:Maker Left 1", scale = 2 })\nhl.monitor({ output = "desc:Elsewhere", mode = "preferred" })\n', text)

    def test_a_new_rule_keeps_ten_bit_and_colour(self):
        self.lua.write_text("-- empty\n")
        p = self.start("Maker Middle 2", "vrr", "2")
        self.tool("keep")
        p.wait(15)
        text = self.lua.read_text()
        for part in ('output = "desc:Maker Middle 2"', "bitdepth = 10", 'cm = "edid"', "vrr = 2"):
            self.assertIn(part, text)

    def test_a_temporary_hdr_is_not_saved(self):
        monitors = json.loads(json.dumps(MONITORS))
        monitors[1]["colorManagementPreset"] = "hdr"
        self.world(monitors, [])
        p = self.start("Maker Middle 2", "mode", "2560x1440@120.00")
        self.tool("keep")
        p.wait(15)
        self.assertIn('cm = "edid"', self.lua.read_text())
        self.assertNotIn('cm = "hdr"', self.lua.read_text())

    def test_revert_and_a_killed_countdown_go_back(self):
        p = self.start("Maker Left 1", "scale", "2")
        self.tool("revert")
        self.assertEqual(p.wait(15), 0)
        self.assertEqual(len(self.evals()), 2)
        (self.config / "eval.log").unlink()
        p = self.start("Maker Left 1", "scale", "2")
        p.send_signal(signal.SIGTERM)
        p.wait(15)
        self.assertIn("scale = 1,", self.evals()[-1])
        (self.config / "eval.log").unlink()
        p = self.start("Maker Left 1", "scale", "2")
        p.kill()
        p.wait(15)
        self.tool("state")
        self.assertIn("scale = 1,", self.evals()[-1])
        self.assertEqual(self.lua.read_text(), SAVED)

    def test_order_and_size_keep_the_row_closed(self):
        self.env["DRIFT_DISPLAYS_TIMEOUT"] = "0.1"
        self.tool("try", "Maker Right 3", "place", "left-of:Maker Middle 2")
        new = self.evals()[0]
        self.assertRegex(new, r'Maker Middle 2", mode = "[^"]+", position = "5120x0"')
        self.assertRegex(new, r'Maker Right 3", mode = "[^"]+", position = "2560x0"')
        self.assertNotIn("Maker Left", new)
        (self.config / "eval.log").unlink()
        self.tool("try", "Maker Left 1", "scale", "2")
        new = self.evals()[0]
        self.assertRegex(new, r'Maker Middle 2", mode = "[^"]+", position = "1280x0"')
        self.assertRegex(new, r'Maker Right 3", mode = "[^"]+", position = "3840x0"')

    def test_refused_without_touching_anything(self):
        for change in (("mode", "800x600@60.00"), ("scale", "1.5"), ("cm", "hdr"), ("place", "above:Maker Left 1"), ("place", "over:Maker Middle 2"),
                       ("place", "above:Nobody"), ("transform", "5"), ("mirror", "Maker Left 1"), ("power", "dim"), ("vrr", "7")):
            self.assertEqual(self.tool("try", "Maker Left 1", *change).returncode, 1, change)
        for client, why in (({"class": "steam_app_570", "fullscreen": 0}, "game"), ({"class": "mpv", "fullscreen": 2}, "fullscreen")):
            self.world(MONITORS, [{**client, "workspace": {"id": 2}}])
            r = self.tool("try", "Maker Left 1", "scale", "2")
            self.assertEqual(r.returncode, 1)
            self.assertIn(why, json.loads(self.tool("state").stdout)["message"])
        self.assertFalse((self.config / "eval.log").exists())
        self.world(MONITORS, [{"class": "mpv", "fullscreen": 2, "workspace": {"id": 9}}])
        self.assertEqual(json.loads(self.tool("state").stdout)["blocked"], "", "a hidden workspace does not block")


    # Arrangement, rotation, off and on, mirroring

    def positions(self, line):
        return dict(re.findall(r'output = "desc:([^"]+)"[^)]*?position = "([^"]+)"', line))

    def rule(self, text, desc):
        return next(r for r in re.findall(r"hl\.monitor\(\{[^)]*\}\)", text) if f'"desc:{desc}"' in r)

    def kept(self, *args):
        p = self.start(*args)
        self.tool("keep")
        self.assertEqual(p.wait(15), 0)
        return self.evals()[0], self.lua.read_text()

    def test_above_and_below(self):
        new, text = self.kept("Maker Right 3", "place", "above:Maker Middle 2")
        self.assertEqual(self.positions(new), {"Maker Left 1": "0x1440", "Maker Middle 2": "2560x1440", "Maker Right 3": "2560x0"})
        self.assertEqual(self.positions(text), self.positions(new), "kept as applied")
        (self.config / "eval.log").unlink()
        self.env["DRIFT_DISPLAYS_TIMEOUT"] = "0.1"
        self.tool("try", "Maker Left 1", "place", "below:Maker Right 3")
        self.assertEqual(self.positions(self.evals()[0]), {"Maker Left 1": "2560x1440", "Maker Middle 2": "0x0", "Maker Right 3": "2560x0"},
                         "the row closes the gap, the monitor goes under the other one")

    def test_layout_swaps_two_and_refuses_a_gap_or_a_cover(self):
        # The page's dragged arrangement, every monitor that is on at its place.
        swap = {"Maker Left 1": [2560, 0], "Maker Middle 2": [0, 0], "Maker Right 3": [5120, 0]}
        new, text = self.kept("Maker Middle 2", "layout", json.dumps(swap))
        self.assertEqual(self.positions(new), {"Maker Left 1": "2560x0", "Maker Middle 2": "0x0"}, "only what moved is applied")
        self.assertEqual({k: v for k, v in self.positions(text).items() if k in self.positions(new)}, self.positions(new), "kept as applied")
        (self.config / "eval.log").unlink()
        for bad in ({**swap, "Maker Right 3": [6000, 0]}, {**swap, "Maker Right 3": [3000, 0]}, {"Maker Left 1": [0, 0]}, "not json"):
            r = self.tool("try", "Maker Left 1", "layout", bad if isinstance(bad, str) else json.dumps(bad))
            self.assertEqual(r.returncode, 1, bad)
        self.assertFalse((self.config / "eval.log").exists(), "nothing applied")
        self.env["DRIFT_DISPLAYS_TIMEOUT"] = "0.1"
        self.tool("try", "Maker Left 1", "layout", json.dumps({"Maker Left 1": [-1280, 1440], "Maker Middle 2": [0, 0], "Maker Right 3": [2560, 0]}))
        self.assertEqual(self.positions(self.evals()[0]), {"Maker Left 1": "0x1440", "Maker Middle 2": "1280x0", "Maker Right 3": "3840x0"},
                         "half under the middle one, moved so the arrangement starts where it did")
        (self.config / "eval.log").unlink()
        corner = {"Maker Left 1": [-2560, 1440], "Maker Middle 2": [0, 0], "Maker Right 3": [2560, 0]}
        self.assertEqual(self.tool("try", "Maker Left 1", "layout", json.dumps(corner)).returncode, 1, "a corner is no edge: apart")

    def test_rotate(self):
        self.env["DRIFT_DISPLAYS_TIMEOUT"] = "0.1"
        self.tool("try", "Maker Left 1", "transform", "1")
        new, old = self.evals()
        self.assertIn("transform = 1", new)
        self.assertIn("transform = 0", old)
        self.assertEqual(self.positions(new), {"Maker Left 1": "0x0", "Maker Middle 2": "1440x0", "Maker Right 3": "4000x0"}, "upright: 1440 wide")

    def test_off_goes_back_on_without_an_answer(self):
        # The monitor this window is on: switching it off asks through the same countdown.
        monitors = json.loads(json.dumps(MONITORS))
        monitors[1]["focused"] = True
        self.world(monitors, [])
        self.env["DRIFT_DISPLAYS_TIMEOUT"] = "0.3"
        self.assertEqual(self.tool("try", "Maker Middle 2", "power", "off").returncode, 0)
        new, old = self.evals()
        self.assertIn("disabled = true", self.rule(new, "Maker Middle 2"))
        self.assertIn("disabled = false", self.rule(new, "Maker Right 3"))
        self.assertEqual(self.positions(new)["Maker Right 3"], "2560x0", "the row closes")
        self.assertIn("disabled = false", old)
        self.assertIn('mirror = ""', old)
        self.assertEqual(self.lua.read_text(), SAVED)

    def test_off_kept_and_on_again(self):
        new, text = self.kept("Maker Middle 2", "power", "off")
        rule = self.rule(text, "Maker Middle 2")
        self.assertIn("disabled = true", rule)
        self.assertNotIn('mirror = ""', text, "the file keeps only what differs from Hyprland's default")
        monitors = json.loads(json.dumps(MONITORS))
        monitors[1]["disabled"] = True
        monitors[2]["x"] = 2560
        self.world(monitors, [])
        (self.config / "eval.log").unlink()
        new, text = self.kept("Maker Middle 2", "power", "on")
        self.assertIn("disabled = false", new)
        self.assertEqual(self.positions(new), {"Maker Middle 2": "5120x0"}, "it comes back right of the others")
        rule = self.rule(text, "Maker Middle 2")
        self.assertNotIn("disabled", rule)
        self.assertIn('mode = "2560x1440@143.998"', rule)

    def test_never_the_last_monitor(self):
        alone = [MONITORS[0], {**MONITORS[1], "disabled": True}]
        self.world(alone, [])
        r = self.tool("try", "Maker Left 1", "power", "off")
        self.assertEqual(r.returncode, 1)
        self.assertIn("only monitor", json.loads(self.tool("state").stdout)["message"])
        mirrored = [{**MONITORS[0], "id": 1}, {**MONITORS[1], "id": 2, "mirrorOf": "1"}]
        self.world(mirrored, [])
        r = self.tool("try", "Maker Left 1", "power", "off")
        self.assertEqual(r.returncode, 1, "a monitor that another one mirrors stays on")
        self.assertIn("mirrors this one", json.loads(self.tool("state").stdout)["message"])
        self.assertFalse((self.config / "eval.log").exists())

    def test_mirror_by_description(self):
        monitors = [{**m, "id": i} for i, m in enumerate(MONITORS)]
        self.world(monitors, [])
        new, text = self.kept("Maker Right 3", "mirror", "Maker Left 1")
        self.assertIn('output = "desc:Maker Right 3"', new)
        self.assertIn('mirror = "desc:Maker Left 1"', new)
        rule = self.rule(text, "Maker Right 3")
        self.assertIn('mirror = "desc:Maker Left 1"', rule)
        monitors[2]["mirrorOf"] = "0"
        self.world(monitors, [])
        state = json.loads(self.tool("state").stdout)
        self.assertEqual(state["monitors"][2]["mirror_description"], "Maker Left 1")
        for change in (("power", "off"), ("mirror", "Maker Right 3")):
            self.assertEqual(self.tool("try", "Maker Left 1", *change).returncode, 1, change)
        (self.config / "eval.log").unlink()
        new, text = self.kept("Maker Right 3", "mirror", "none")
        self.assertIn('mirror = ""', new)
        self.assertEqual(self.positions(new), {"Maker Right 3": "5120x0"})
        self.assertNotIn("mirror", self.rule(text, "Maker Right 3"))


# A Hyprland config: hyprland.lua requires Drift's module, which loads monitors.lua,
# then the user's own file. Only a rule in a file that runs after monitors.lua can win.
ENTRY = """hl.config({ autogenerated = false })
require("conf.outputs")
require("drift")
-- require("old")
require("custom")
"""
EARLY = 'hl.monitor({ output = "desc:Maker Left 1", mode = "preferred" })\n'
LOOK = """if drift.exists(drift.config .. "/hypr/monitors.lua") then
    require("monitors")
end
hl.monitor({ output = "eDP-1", disabled = true })
"""


class LaterRules(unittest.TestCase):
    """`state` names a later file whose rule for a monitor wins over monitors.lua; doctor warns once."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-displays-later-")
        self.addCleanup(tmp.cleanup)
        self.config = Path(tmp.name)
        hypr = self.config / "hypr"
        (hypr / "conf").mkdir(parents=True)
        (hypr / "drift").mkdir()
        (self.config / "stubs").mkdir()
        hyprctl = self.config / "stubs/hyprctl"
        hyprctl.write_text(HYPRCTL)
        hyprctl.chmod(0o755)
        (self.config / "monitors.json").write_text(json.dumps(MONITORS))
        (self.config / "clients.json").write_text("[]")
        (hypr / "hyprland.lua").write_text(ENTRY)
        (hypr / "conf/outputs.lua").write_text(EARLY)
        (hypr / "drift.lua").write_text('require("drift.look")\n')
        (hypr / "drift/look.lua").write_text(LOOK)
        (hypr / "monitors.lua").write_text(SAVED)
        (hypr / "old.lua").write_text('hl.monitor({ output = "DP-5", scale = 2 })\n')
        self.custom = hypr / "custom.lua"
        # Its own runtime and state folders: the machine's drift-lid.lua (a closed lid) and chosen
        # profile, or another suite's, must not change what `state` reports.
        self.env = {**os.environ, "XDG_CONFIG_HOME": str(self.config), "DRIFT_DISPLAYS_STATE": str(self.config / "run"),
                    "XDG_RUNTIME_DIR": str(self.config / "xdg"), "XDG_STATE_HOME": str(self.config / "state"), "HOME": str(self.config),
                    "PATH": f"{self.config / 'stubs'}:{os.environ['PATH']}"}

    def later(self, custom):
        self.custom.write_text(custom)
        r = subprocess.run([str(TOOL), "state"], env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr)
        return {m["id_description"]: m["overridden_by"] for m in json.loads(r.stdout)["monitors"]}

    def test_by_description(self):
        found = self.later('-- the dock\nhl.monitor({ output = "desc:Maker Middle", mode = "2560x1440@60" })\n')
        self.assertEqual(found["Maker Middle 2"]["name"], "custom.lua")
        self.assertEqual(found["Maker Middle 2"]["line"], 2)
        self.assertTrue(found["Maker Middle 2"]["path"].endswith("/hypr/custom.lua"))
        self.assertIsNone(found["Maker Left 1"], "a rule before monitors.lua does not win")
        self.assertIsNone(found["Maker Right 3"], "a file required only in a comment does not run")

    def test_by_connector_name(self):
        found = self.later("hl.monitor({ output = 'DP-5', scale = 2 })\n")
        self.assertEqual(found["Maker Right 3"]["name"], "custom.lua")
        self.assertEqual([d for d, o in found.items() if o], ["Maker Right 3"])

    def test_a_catch_all_never_wins(self):
        # Hyprland uses `output = ""` only for a monitor no rule names (MonitorRuleManager::get).
        self.assertEqual(set(self.later('hl.monitor({ output = "", mode = "preferred", position = "auto" })\n').values()), {None})

    def test_none(self):
        found = self.later('-- hl.monitor({ output = "desc:Maker Left 1", scale = 2 })\nhl.monitor({ output = "desc:Someone Else", scale = 2 })\n'
                           '--[[ hl.monitor({ output = "DP-4" }) ]]\n')
        self.assertEqual(set(found.values()), {None})

    def test_rules_built_in_a_loop(self):
        found = self.later("""for _, m in ipairs({
    { desc = "Maker Left 1", position = "0x0" },
    { desc = "Maker Right 3", position = "5120x0" },
}) do
    hl.monitor({ output = "desc:" .. m.desc, position = m.position })
end
""")
        self.assertEqual({d for d, o in found.items() if o}, {"Maker Left 1", "Maker Right 3"})
        self.assertEqual(found["Maker Left 1"]["line"], 5)

    def test_a_later_required_file_and_a_path(self):
        (self.config / "hypr/conf/late.lua").write_text('hl.monitor({ output = "desc:Maker Left 1", scale = 2 })\n')
        found = self.later('require("./conf/late.lua")\n')
        self.assertEqual(found["Maker Left 1"]["name"], "conf/late.lua")

    def test_without_monitors_lua_nothing_is_named(self):
        (self.config / "hypr/drift/look.lua").write_text("")
        self.assertEqual(set(self.later('hl.monitor({ output = "DP-5", scale = 2 })\n').values()), {None})

    KVM = """do
    local state = io.open(os.getenv("HOME") .. "/.local/state/kvm/state.json", "r")
    if state then
        state:close()
        for _, desc in ipairs({ "Maker Left 1", "Maker Middle 2", "Maker Right 3" }) do
            hl.monitor({ output = "desc:" .. desc, disabled = true })
        end
    end
end
"""

    def doctor(self):
        import io
        import sys
        from contextlib import redirect_stdout
        from unittest import mock
        sys.path.insert(0, str(TOOL.parents[0]))
        from drift_lib import doctor
        monitors = json.loads((self.config / "monitors.json").read_text())
        monitors = [{**m, "model": m["description"].split()[1]} for m in monitors]
        out = io.StringIO()
        with mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": str(self.config)}), redirect_stdout(out):
            doctor.check_display_rules(monitors)
        return out.getvalue()

    def test_a_rule_under_a_condition_that_does_not_hold(self):
        # The laptop's KVM block: the state file is absent, every monitor is on.
        self.assertEqual(set(self.later(self.KVM).values()), {None})
        self.assertNotIn("WARN", self.doctor())

    def test_a_rule_under_a_condition_in_effect(self):
        # The state file is there: Hyprland turned the monitors off. The page says so, doctor not.
        (self.config / "monitors.json").write_text(json.dumps([{**m, "disabled": m["name"] != "DP-4"} for m in MONITORS]))
        found = self.later(self.KVM)
        self.assertIsNone(found["Maker Left 1"], "on now, so the rule does not hold")
        self.assertEqual(found["Maker Middle 2"]["line"], 6)
        self.assertTrue(found["Maker Middle 2"]["maybe"])
        self.assertNotIn("rule", found["Maker Middle 2"])
        self.assertNotIn("WARN", self.doctor())

    def test_callbacks_and_functions(self):
        found = self.later('hl.on("monitor.added", function(m) hl.monitor({ output = "DP-4", scale = 2 }) end)\n'
                           'local function later() hl.monitor({ output = "DP-5", scale = 2 }) end\n'
                           'local function now() hl.monitor({ output = "desc:Maker Middle", scale = 2 }) end\nnow()\n')
        self.assertEqual([d for d, o in found.items() if o], ["Maker Middle 2"], "only the function the file calls")
        self.assertFalse(found["Maker Middle 2"]["maybe"])

    def test_a_plain_rule_after_a_conditional_one_still_warns(self):
        found = self.later(self.KVM + 'hl.monitor({ output = "DP-5", scale = 2 })\n')
        self.assertEqual([d for d, o in found.items() if o], ["Maker Right 3"])
        self.assertIn("custom.lua sets Right after", self.doctor())

    def test_doctor_warns_once_with_the_file_and_the_monitors(self):
        import io
        import sys
        from contextlib import redirect_stdout
        from unittest import mock
        sys.path.insert(0, str(TOOL.parents[0]))
        from drift_lib import doctor
        self.custom.write_text('hl.monitor({ output = "desc:Maker Middle 2" })\nhl.monitor({ output = "DP-5" })\n')
        monitors = [{**m, "model": m["description"].split()[1]} for m in MONITORS]
        with mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": str(self.config)}):
            out = io.StringIO()
            with redirect_stdout(out):
                doctor.check_display_rules(monitors)
            self.assertEqual(out.getvalue().count("WARN"), 1, out.getvalue())
            self.assertRegex(out.getvalue(), r"custom\.lua sets Middle, Right after")
            self.custom.write_text("")
            out = io.StringIO()
            with redirect_stdout(out):
                doctor.check_display_rules(monitors)
            self.assertNotIn("WARN", out.getvalue())



LAPTOP = monitor("eDP-1", "SMP PANEL14 0x0001", 0, width=2880, height=1800, refreshRate=120.0, scale=2,
                 availableModes=["2880x1800@120.00Hz"])
LEFT, MIDDLE, RIGHT = (monitor("DP-4", "Maker Left 1", 1440), monitor("DP-6", "Maker Middle 2", 4000), monitor("DP-5", "Maker Right 3", 6560))


def moved(m, **values):
    return dict(json.loads(json.dumps(m)), **values)


class Profiles(unittest.TestCase):
    """A profile per set of monitors (matched by description), saved when a change is kept,
    applied when that set appears; named ones switched by hand with the same way back."""
    setUp, world, tool, start, evals = Displays.setUp, Displays.world, Displays.tool, Displays.start, Displays.evals

    def profiles(self):
        return json.loads((self.config / "drift/display-profiles.json").read_text())["profiles"]

    def write_profiles(self, *profiles):
        (self.config / "drift").mkdir(exist_ok=True)
        (self.config / "drift/display-profiles.json").write_text(json.dumps({"profiles": list(profiles)}))

    def current(self):
        return (self.config / "run/current.lua").read_text()

    def kept(self, *args):
        p = self.start(*args)
        self.tool("keep")
        self.assertEqual(p.wait(15), 0)
        (self.config / "eval.log").unlink()

    def applied(self):
        """The rules the last `apply` sent, one per line (none: nothing was sent)."""
        self.assertEqual(self.tool("apply").returncode, 0)
        log = self.config / "eval.log"
        lines = log.read_text().splitlines() if log.exists() else []
        log.unlink(missing_ok=True)
        return re.findall(r"hl\.monitor\(\{[^}]*\}\)", "\n".join(lines))

    def test_keep_saves_the_profile_of_these_monitors(self):
        p = self.start("Maker Left 1", "mode", "2560x1440@120.00")
        self.tool("keep")
        self.assertEqual(p.wait(15), 0)
        [saved] = self.profiles()
        self.assertEqual(saved["monitors"], ["Maker Left 1", "Maker Middle 2", "Maker Right 3"])
        self.assertEqual(saved["name"], "")
        self.assertEqual(saved["rules"]["Maker Left 1"]["mode"], "2560x1440@120.00")
        self.assertEqual(saved["rules"]["Maker Middle 2"], {"mode": "2560x1440@143.998", "position": "2560x0", "scale": 1, "transform": 0,
                                                          "bitdepth": 10, "cm": "edid", "vrr": 0, "sdr_max_luminance": 250})
        self.assertEqual(self.current().count("hl.monitor") + self.current().count("{ output"), 3)
        self.assertIn('{ output = "desc:Maker Left 1", mode = "2560x1440@120.00"', self.current())
        # Reverted: nothing saved.
        (self.config / "drift/display-profiles.json").unlink()
        self.env["DRIFT_DISPLAYS_TIMEOUT"] = "0.2"
        self.tool("try", "Maker Left 1", "scale", "2")
        self.assertFalse((self.config / "drift/display-profiles.json").exists())

    def test_each_set_gets_its_own_profile(self):
        alone = {"monitors": ["SMP PANEL14 0x0001"], "name": "", "rules": {"SMP PANEL14 0x0001": {"mode": "2880x1800@120.000", "position": "0x0", "scale": 1.6}}}
        two = {"monitors": ["SMP PANEL14 0x0001", "Maker Left 1"], "name": "",
               "rules": {"SMP PANEL14 0x0001": {"mode": "2880x1800@120.000", "position": "0x0", "scale": 2},
                         "Maker Left 1": {"mode": "2560x1440@143.998", "position": "1440x0", "scale": 1}}}
        three = {"monitors": ["SMP PANEL14 0x0001", "Maker Left 1", "Maker Middle 2"], "name": "",
                 "rules": {"SMP PANEL14 0x0001": {"mode": "2880x1800@120.000", "position": "5120x400", "scale": 2},
                           "Maker Left 1": {"mode": "2560x1440@143.998", "position": "0x0", "scale": 1},
                           "Maker Middle 2": {"mode": "2560x1440@143.998", "position": "2560x0", "scale": 1}}}
        self.write_profiles(alone, two, three)
        # One monitor: the laptop's own scale.
        self.world([LAPTOP], [])
        self.assertEqual(self.applied(), ['hl.monitor({ output = "desc:SMP PANEL14 0x0001", mode = "2880x1800@120.000", position = "0x0", scale = 1.6, disabled = false, mirror = "" })'])
        # Two: already as saved, so nothing is sent.
        self.world([LAPTOP, LEFT], [])
        self.assertEqual(self.applied(), [])
        # Three: both monitors that differ, in one go.
        self.world([LAPTOP, moved(LEFT, x=1440), moved(MIDDLE, x=4000)], [])
        sent = self.applied()
        self.assertEqual(len(sent), 3)
        self.assertIn('position = "5120x400"', sent[0])
        self.assertIn('output = "desc:Maker Left 1", mode = "2560x1440@143.998", position = "0x0"', sent[1])
        self.assertIn('output = "desc:Maker Middle 2"', sent[2])
        self.assertEqual(self.current().count("{ output"), 3)

    def test_a_new_connector_name_is_the_same_monitor(self):
        # The dock's MST: DP-6 one day, DP-10 the next. The profile still matches; rules name the
        # monitor by description.
        self.kept("Maker Middle 2", "scale", "2")
        renamed = [moved(LEFT, x=0), moved(MIDDLE, name="DP-10", x=2560, scale=1), moved(RIGHT, name="DP-11", x=3840)]
        self.world(renamed, [])
        sent = self.applied()
        self.assertEqual(len(sent), 1)
        self.assertIn('output = "desc:Maker Middle 2"', sent[0])
        self.assertIn("scale = 2", sent[0])
        self.assertNotIn("DP-10", sent[0])

    def test_a_changed_description_is_another_set(self):
        self.kept("Maker Middle 2", "scale", "2")
        # Another monitor of the same model (another serial): no profile for that set, and
        # monitors.lua has no rule for it either. Nothing is touched.
        self.world([moved(LEFT, x=0), moved(MIDDLE, description="Maker Middle 9", x=2560), moved(RIGHT, x=5120)], [])
        sent = self.applied()
        self.assertTrue(all("Maker Middle" not in s for s in sent), sent)
        self.assertEqual(len(self.profiles()), 1)

    def test_laptop_only_switches_with_the_way_back(self):
        self.write_profiles({"monitors": ["SMP PANEL14 0x0001"], "name": "",
                             "rules": {"SMP PANEL14 0x0001": {"mode": "2880x1800@120.000", "position": "0x0", "scale": 1.6}}})
        self.world([moved(LAPTOP, x=5120), LEFT, MIDDLE], [])
        state = json.loads(self.tool("state").stdout)["profiles"]
        self.assertEqual(state, {"in_use": "", "choices": [{"name": "", "stored": False}, {"name": "Laptop only", "stored": False}]})
        self.env["DRIFT_DISPLAYS_TIMEOUT"] = "0.3"
        r = self.tool("profile", "Laptop only")
        self.assertEqual(r.returncode, 0, r.stderr)
        new, old = self.evals()
        self.assertIn('output = "desc:SMP PANEL14 0x0001", mode = "2880x1800@120.000", position = "0x0", scale = 1.6', new)
        self.assertIn('output = "desc:Maker Left 1"', new)
        self.assertEqual(new.count("disabled = true"), 2)
        self.assertNotIn("disabled = true", old)
        self.assertEqual(json.loads(self.tool("state").stdout)["profiles"]["in_use"], "", "not kept: still their own profile")
        # Kept: chosen for these monitors, a reload keeps it, and it ends when they change.
        (self.config / "eval.log").unlink()
        self.env["DRIFT_DISPLAYS_TIMEOUT"] = "30"
        p = subprocess.Popen([str(TOOL), "profile", "Laptop only"], env=self.env)
        self.addCleanup(p.kill)
        end = time.time() + 15
        while not (self.config / "run/pending.json").exists() and time.time() < end:
            time.sleep(0.02)
        self.tool("keep")
        self.assertEqual(p.wait(15), 0)
        (self.config / "eval.log").unlink()
        self.assertEqual(json.loads(self.tool("state").stdout)["profiles"]["in_use"], "Laptop only")
        self.assertEqual(self.current().count("disabled = true"), 2)
        self.assertEqual(self.profiles(), [self.profiles()[0]], "switching saves nothing")
        # Undocked: the laptop's own profile. Docked again (or a KVM switch made them go and come):
        # still Laptop only, until another is chosen.
        self.world([moved(LAPTOP, x=0, scale=1.6)], [])
        self.assertEqual(self.applied(), [])
        self.world([moved(LAPTOP, x=5120), LEFT, MIDDLE], [])
        self.assertEqual(json.loads(self.tool("state").stdout)["profiles"]["in_use"], "Laptop only")
        self.assertEqual(sum(s.count("disabled = true") for s in self.applied()), 2)

    def test_use_shows_a_profile_without_choosing_it(self):
        """drift-streaming shows a profile while a client is connected: no countdown, nothing
        chosen or saved, and `apply` puts the chosen one back."""
        self.write_profiles({"monitors": ["SMP PANEL14 0x0001", "Maker Left 1", "Maker Middle 2"], "name": "Stream",
                             "rules": {"SMP PANEL14 0x0001": {"mode": "2880x1800@120.000", "position": "0x0", "scale": 1},
                                       "Maker Left 1": {"disabled": True}, "Maker Middle 2": {"disabled": True}}})
        self.world([moved(LAPTOP, x=5120), LEFT, MIDDLE], [])
        r = self.tool("use", "Stream")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertFalse((self.config / "run/pending.json").exists(), "no way back to answer")
        sent = (self.config / "eval.log").read_text()
        (self.config / "eval.log").unlink()
        self.assertIn('output = "desc:SMP PANEL14 0x0001", mode = "2880x1800@120.000", position = "0x0", scale = 1', sent)
        self.assertEqual(sent.count("disabled = true"), 2)
        self.assertEqual(self.current().count("disabled = true"), 2, "a reload keeps it while it is used")
        self.assertEqual(json.loads(self.tool("state").stdout)["profiles"]["in_use"], "", "not chosen")
        self.assertFalse((self.config / "state/drift/displays/chosen.json").exists())
        self.assertEqual(len(self.profiles()), 1, "nothing saved")
        # The way back: the monitors as they were, though none of them has a saved rule.
        self.world([moved(LAPTOP, x=0, scale=1), moved(LEFT, disabled=True), moved(MIDDLE, disabled=True)], [])
        r = self.tool("unuse")
        self.assertEqual(r.returncode, 0, r.stderr)
        back = re.findall(r"hl\.monitor\(\{[^}]*\}\)", (self.config / "eval.log").read_text())
        (self.config / "eval.log").unlink()
        self.assertEqual(len(back), 3)
        self.assertNotIn("disabled = true", "".join(back))
        self.assertIn('output = "desc:SMP PANEL14 0x0001", mode = "2880x1800@120.000", position = "5120x0", scale = 2', "".join(back))
        self.assertNotIn("disabled = true", self.current())
        self.assertFalse((self.config / "run/used.json").exists())
        # Docked meanwhile (other monitors): their chosen profile, as `apply` would.
        self.tool("use", "Stream")
        self.world([moved(LAPTOP, x=0, scale=1)], [])
        self.assertEqual(self.tool("unuse").returncode, 0)
        self.assertFalse((self.config / "run/used.json").exists())
        self.assertNotEqual(self.tool("use", "Nothing").returncode, 0)

    def test_apply_keeps_a_profile_shown_for_now(self):
        """The monitors `use` switches off are ones that go for Hyprland, which runs `apply`: a saved
        Standard must not switch them on again under a connected client."""
        names = ["SMP PANEL14 0x0001", "Maker Left 1", "Maker Middle 2"]
        laptop = {"mode": "2880x1800@120.000", "position": "0x0", "scale": 1}
        self.write_profiles({"monitors": names, "name": "", "rules": {names[0]: laptop, names[1]: {"disabled": False}, names[2]: {"disabled": False}}},
                            {"monitors": names, "name": "Stream", "rules": {names[0]: laptop, names[1]: {"disabled": True}, names[2]: {"disabled": True}}})
        log = self.config / "eval.log"
        streaming = [moved(LAPTOP, x=0, scale=1), moved(LEFT, disabled=True), moved(MIDDLE, disabled=True)]
        self.world([moved(LAPTOP, x=0, scale=1), LEFT, MIDDLE], [])
        self.assertEqual(self.tool("use", "Stream").returncode, 0)
        log.unlink()
        self.world(streaming, [])
        self.assertEqual(self.tool("apply").returncode, 0)
        self.assertFalse(log.exists(), "they stay off")
        self.assertEqual(self.current().count("disabled = true"), 2, "over a reload too")
        # Picked by hand meanwhile: that one counts from then on.
        p = subprocess.Popen([str(TOOL), "profile", ""], env=self.env)
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        end = time.time() + 15
        while not (self.config / "run/pending.json").exists() or not log.exists():
            self.assertLess(time.time(), end, "nothing was applied")
            time.sleep(0.02)
        self.tool("keep")
        self.assertEqual(p.wait(15), 0)
        log.unlink()
        self.assertEqual(self.tool("apply").returncode, 0)
        self.assertEqual(log.read_text().count("disabled = false"), 2)

    def test_named_profiles_are_saved_and_forgotten(self):
        r = self.tool("save", "Gaming")
        self.assertEqual(r.returncode, 0, r.stderr)
        [gaming] = self.profiles()
        self.assertEqual((gaming["name"], len(gaming["rules"])), ("Gaming", 3))
        state = json.loads(self.tool("state").stdout)["profiles"]
        self.assertEqual(state["in_use"], "Gaming")
        self.assertEqual([c["name"] for c in state["choices"]], ["", "Gaming"], "no Laptop only without a laptop screen")
        # A change kept now goes into Gaming, not into monitors.lua.
        p = self.start("Maker Left 1", "scale", "2")
        self.tool("keep")
        p.wait(15)
        self.assertEqual(self.lua.read_text(), SAVED)
        self.assertEqual(self.profiles()[0]["rules"]["Maker Left 1"]["scale"], 2)
        self.assertNotEqual(self.tool("forget", "").returncode, 0)
        self.tool("forget", "Gaming")
        self.assertEqual(self.profiles(), [])
        self.assertEqual(json.loads(self.tool("state").stdout)["profiles"]["in_use"], "")
        self.assertNotEqual(self.tool("profile", "Gaming").returncode, 0)

    def test_apply_waits_for_an_answer_and_leaves_the_lid_alone(self):
        self.write_profiles({"monitors": ["SMP PANEL14 0x0001", "Maker Left 1"], "name": "",
                             "rules": {"SMP PANEL14 0x0001": {"mode": "2880x1800@120.000", "position": "0x0", "scale": 2},
                                       "Maker Left 1": {"mode": "2560x1440@143.998", "position": "1440x0", "scale": 1}}})
        self.world([moved(LAPTOP, disabled=True), moved(LEFT, x=0)], [])
        # The lid closed (hypr/drift/lid.lua's saved state): eDP-1 is the lid's.
        (self.config / "xdg/drift-lid.lua").write_text('return {\n\t{ output = "eDP-1", mode = "2880x1800@120.000", position = "0x0", scale = 2 },\n}\n')
        sent = self.applied()
        self.assertEqual(len(sent), 1)
        self.assertIn("Maker Left 1", sent[0])
        (self.config / "xdg/drift-lid.lua").write_text('return {\n\t{ output = "eDP-1", dpms = true },\n}\n')
        self.assertEqual(len(self.applied()), 2, "only dark, not held: on again")
        p = self.start("Maker Left 1", "scale", "2")
        (self.config / "eval.log").unlink()
        waiting = subprocess.Popen([str(TOOL), "apply"], env=self.env)
        self.addCleanup(waiting.kill)
        time.sleep(0.5)
        self.assertIsNone(waiting.poll(), "a change waits for its answer, and apply for it")
        self.assertFalse((self.config / "eval.log").exists())
        self.tool("revert")
        p.wait(15)
        self.assertEqual(waiting.wait(15), 0)

    def test_the_internal_screen_the_lid_let_go_of_comes_back(self):
        # No profile and no rule in monitors.lua for it: the laptop screen comes on as it last ran.
        self.world([moved(LAPTOP, disabled=True), moved(LEFT, x=2880)], [])
        [sent] = self.applied()
        self.assertIn('output = "desc:SMP PANEL14 0x0001", mode = "2880x1800@120.000", position = "0x0", scale = 2', sent)
        self.assertIn("disabled = false", sent)
        # Still held by the closed lid: left off.
        (self.config / "xdg/drift-lid.lua").write_text('return {\n\t{ output = "eDP-1", mode = "2880x1800@120.000", position = "0x0", scale = 2 },\n}\n')
        self.assertEqual(self.applied(), [])

    def test_never_every_monitor_off(self):
        self.write_profiles({"monitors": ["SMP PANEL14 0x0001", "Maker Left 1"], "name": "",
                             "rules": {"SMP PANEL14 0x0001": {"disabled": True}, "Maker Left 1": {"disabled": True}}})
        self.world([LAPTOP, LEFT], [])
        sent = self.applied()
        self.assertEqual(len(sent), 1)
        self.assertIn("Maker Left 1", sent[0])

    def test_a_monitor_without_description_goes_by_its_connector(self):
        self.world([monitor("HEADLESS-1", "", 0), monitor("HEADLESS-2", "", 2560)], [])
        p = self.start("HEADLESS-2", "scale", "2")
        self.tool("keep")
        p.wait(15)
        self.assertIn('hl.monitor({ output = "HEADLESS-2", ', self.lua.read_text())
        self.assertEqual(self.profiles()[0]["monitors"], ["HEADLESS-1", "HEADLESS-2"])
        self.assertEqual(self.profiles()[0]["rules"]["HEADLESS-2"]["scale"], 2)


class Switch(unittest.TestCase):
    """The key and the Quick Settings tile switch to the next profile; a notification asks
    whether to keep it."""
    setUp, world, tool, evals = Displays.setUp, Displays.world, Displays.tool, Displays.evals
    write_profiles = Profiles.write_profiles

    NOTIFY = """#!/bin/sh
printf '%s\\n' "$*" >>"$XDG_CONFIG_HOME/notify.log"
case "$*" in *--wait*) sleep 0.3; cat "$XDG_CONFIG_HOME/answer" 2>/dev/null ;; esac
"""

    def setUp(self):
        Displays.setUp(self)
        notify = self.config / "stubs/notify-send"
        notify.write_text(self.NOTIFY)
        notify.chmod(0o755)
        self.write_profiles({"monitors": ["SMP PANEL14 0x0001"], "name": "",
                             "rules": {"SMP PANEL14 0x0001": {"mode": "2880x1800@120.000", "position": "0x0", "scale": 1.6}}})
        self.world([moved(LAPTOP, x=5120), LEFT, MIDDLE], [])

    def notified(self):
        # A notification without --wait is started and left (drift-displays does not wait for it):
        # under load the stand-in writes its line after the tool has exited.
        log = self.config / "notify.log"
        end = time.time() + 15
        while not log.exists() and time.time() < end:
            time.sleep(0.02)
        return log.read_text()

    def in_use(self):
        return json.loads(self.tool("profiles").stdout)["in_use"]

    def test_profiles_for_quick_settings(self):
        self.assertEqual(json.loads(self.tool("profiles").stdout),
                         {"in_use": "", "label": "Standard", "choices": [{"name": "", "stored": False}, {"name": "Laptop only", "stored": False}]})

    def test_next_kept_in_the_notification(self):
        (self.config / "answer").write_text("keep\n")
        r = self.tool("next")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len(self.evals()), 1, "applied once, never reverted")
        self.assertIn("Laptop only", self.notified())
        self.assertIn("-A keep=Keep -A revert=Revert --wait", self.notified())
        self.assertEqual(self.in_use(), "Laptop only")
        # Next again: back to the monitors' own (Standard), from where it is now.
        self.world([moved(LAPTOP, x=0, scale=1.6), moved(LEFT, disabled=True), moved(MIDDLE, disabled=True)], [])
        self.tool("next")
        self.assertEqual(self.in_use(), "")

    def test_next_reverted_or_unanswered_goes_back(self):
        (self.config / "answer").write_text("revert\n")
        self.tool("next")
        self.assertEqual(len(self.evals()), 2)
        self.assertEqual(self.in_use(), "")
        (self.config / "eval.log").unlink()
        # Dismissed (no answer): the countdown decides.
        (self.config / "answer").unlink()
        self.env["DRIFT_DISPLAYS_TIMEOUT"] = "1"
        start = time.time()
        self.tool("next")
        self.assertGreater(time.time() - start, 0.9)
        self.assertEqual(len(self.evals()), 2)
        self.assertEqual(self.in_use(), "")

    def test_next_with_one_profile_only_says_so(self):
        self.world([LEFT], [])
        r = self.tool("next")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("No other display profile", self.notified())
        self.assertFalse((self.config / "eval.log").exists())


class Arrange(unittest.TestCase):
    """An nwg-displays before 0.4.3 saves no monitors.lua, so Drift does not open it."""
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-arrange-")
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        (self.dir / "bin").mkdir()
        self.nwg = self.dir / "bin/nwg-displays"
        (self.dir / "bin/hyprctl").write_text(HYPRCTL)
        (self.dir / "bin/hyprctl").chmod(0o755)
        (self.dir / "monitors.json").write_text(json.dumps(MONITORS))
        (self.dir / "clients.json").write_text("[]")
        self.env = {**os.environ, "XDG_CONFIG_HOME": str(self.dir), "DRIFT_DISPLAYS_STATE": str(self.dir / "run"), "NWG_DISPLAYS": str(self.nwg),
                    "XDG_RUNTIME_DIR": str(self.dir), "XDG_STATE_HOME": str(self.dir / "state"), "PATH": f"{self.dir / 'bin'}:{os.environ['PATH']}"}

    def stand_in(self, version):
        self.nwg.write_text(f'#!/bin/sh\n[ "$1" = --version ] && echo "nwg-displays version {version}" && exit 0\necho "$@" >"{self.dir}/ran"\n')
        self.nwg.chmod(0o755)

    def tool(self, *args):
        return subprocess.run([str(TOOL), *args], env=self.env, capture_output=True, text=True, timeout=30)

    def test_too_old_is_refused_and_says_why(self):
        self.stand_in("0.3.26")
        answer = json.loads(self.tool("can-arrange").stdout)
        self.assertFalse(answer["ok"])
        self.assertIn("0.4.3", answer["why"])
        self.assertIn("0.3.26", answer["why"])
        r = self.tool()
        self.assertNotEqual(r.returncode, 0)
        self.assertFalse((self.dir / "ran").exists())
        self.assertFalse((self.dir / "hypr/monitors.lua").exists())

    def test_new_enough_opens_with_monitors_conf(self):
        self.stand_in("0.5.0")
        self.assertEqual(json.loads(self.tool("can-arrange").stdout), {"ok": True, "why": ""})
        r = self.tool()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual((self.dir / "ran").read_text().split(), ["-m", str(self.dir / "hypr/monitors.conf")])
        # What it left on screen is these monitors' profile now; nothing says it is open any more.
        [saved] = json.loads((self.dir / "drift/display-profiles.json").read_text())["profiles"]
        self.assertEqual(saved["monitors"], ["Maker Left 1", "Maker Middle 2", "Maker Right 3"])
        self.assertFalse((self.dir / "run/arranging").exists())

if __name__ == "__main__":
    unittest.main()
