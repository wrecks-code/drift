"""drift-default-apps in a sandbox home: a few fake apps, mimeapps.list and xdg-terminals.list.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).parents[2] / "parts/defaultApps/drift-default-apps"

APPS = {
    "web.desktop": "Name=Web\nIcon=web\nCategories=Network;WebBrowser;\nMimeType=text/html;x-scheme-handler/http;x-scheme-handler/https;image/png;\n",
    "other-web.desktop": "Name=Other Web\nCategories=WebBrowser;\nMimeType=x-scheme-handler/http;x-scheme-handler/https;\n",
    "edit.desktop": "Name=Edit\nMimeType=text/plain;text/html;\n",
    "mailer.desktop": "Name=Mailer\nCategories=Email;\nMimeType=x-scheme-handler/mailto;\n",
    "pics.desktop": "Name=Pics\nIcon=/opt/pics.svg\nMimeType=image/png;image/jpeg;\n",
    "hidden.desktop": "Name=Hidden\nNoDisplay=true\nMimeType=image/png;\n",
    "gone.desktop": "Name=Gone\nHidden=true\nMimeType=image/png;\n",
    "missing.desktop": "Name=Missing\nTryExec=no-such-program-here\nMimeType=image/png;\n",
    "term.desktop": "Name=Term\nCategories=System;TerminalEmulator;\n",
    "term2.desktop": "Name=Term\nCategories=TerminalEmulator;\n",
    "monitor-b.desktop": "Name=Monitor B\nCategories=System;Monitor;\n",
    "monitor-a.desktop": "Name=Monitor A\nCategories=Monitor;\n",
    "kde-files.desktop": "Name=Files\nCategories=FileManager;\nMimeType=inode/directory;\n",
    "cal.desktop": "Name=Cal\nCategories=Office;Calendar;\n",
    "planner.desktop": "Name=Planner\nCategories=Office;\nMimeType=text/calendar;x-scheme-handler/webcal;\n",
}

MIMEAPPS = """# mine, keep me
[Added Associations]
image/png=pics.desktop;

[Default Applications]
text/plain=edit.desktop;
x-scheme-handler/http=web.desktop;
image/png=nothere.desktop;hidden.desktop;
application/json=code.desktop;

[Removed Associations]
image/gif=web.desktop;
"""


class Sandbox(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-default-apps-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.config = self.home / "config"
        self.config.mkdir()
        system = self.home / "share"
        (system / "applications/kde").mkdir(parents=True)
        for name, body in APPS.items():
            path = system / "applications" / ("kde/files.desktop" if name == "kde-files.desktop" else name)
            path.write_text(f"[Desktop Entry]\nType=Application\nExec=true\n{body}[Desktop Action new]\nName=Not me\nMimeType=video/mp4;\n")
        (system / "applications/mimeinfo.cache").write_text("[MIME Cache]\ninode/directory=nothere.desktop;kde-files.desktop;\n")
        self.env = {**os.environ, "HOME": str(self.home), "XDG_CONFIG_HOME": str(self.config), "XDG_CONFIG_DIRS": str(self.home / "etc"),
                    "XDG_DATA_HOME": str(self.home / "local"), "XDG_DATA_DIRS": str(system), "XDG_CURRENT_DESKTOP": "Hyprland"}

    def tool(self, *args, code=0):
        r = subprocess.run([str(TOOL), *args], env=self.env, capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, code, r.stdout + r.stderr)
        return r

    def kinds(self):
        return {k["id"]: k for k in json.loads(self.tool("list").stdout)["kinds"]}

    def ids(self, kind):
        return [o["id"] for o in kind["options"]]


class Reading(Sandbox):
    def test_every_kind_in_order(self):
        self.assertEqual(list(self.kinds()), ["browser", "mail", "calendar", "files", "terminal", "sysmon", "image", "pdf", "video", "music", "text"])

    def test_nothing_chosen_yet(self):
        k = self.kinds()
        self.assertIsNone(k["browser"]["current"])
        self.assertEqual(self.ids(k["browser"]), ["other-web.desktop", "web.desktop"], "an editor that opens text/html is no browser")
        self.assertEqual(self.ids(k["mail"]), ["mailer.desktop"])
        self.assertEqual(self.ids(k["image"]), ["pics.desktop", "web.desktop"], "hidden, removed and not runnable apps are left out")
        self.assertEqual(self.ids(k["terminal"]), ["term.desktop", "term2.desktop"])
        self.assertEqual(self.ids(k["files"]), ["kde-files.desktop"], "a subfolder joins the id with -")
        self.assertEqual(k["files"]["fallback"]["id"], "kde-files.desktop", "what opens it now comes from mimeinfo.cache")
        self.assertEqual(k["video"]["options"], [], "an action's keys are not the app's")
        self.assertEqual(k["image"]["options"][0]["icon"], "/opt/pics.svg")

    def test_current_choices(self):
        (self.config / "mimeapps.list").write_text(MIMEAPPS)
        k = self.kinds()
        self.assertEqual(k["browser"]["current"]["id"], "web.desktop")
        self.assertEqual(k["text"]["current"]["id"], "edit.desktop")
        self.assertEqual(k["image"]["current"]["id"], "hidden.desktop", "the first installed app of the list, hidden or not")
        self.assertIn("hidden.desktop", self.ids(k["image"]), "the one in use is offered even when hidden")
        self.assertEqual(k["browser"]["others"], [], "nothing else is set for the browser's types")

    def test_the_desktops_own_file_comes_first(self):
        (self.config / "mimeapps.list").write_text(MIMEAPPS)
        (self.config / "hyprland-mimeapps.list").write_text("[Default Applications]\nx-scheme-handler/http=other-web.desktop\n")
        k = self.kinds()
        self.assertEqual(k["browser"]["current"]["id"], "other-web.desktop")

    def test_a_system_wide_default(self):
        (self.home / "etc").mkdir()
        (self.home / "etc/mimeapps.list").write_text("[Default Applications]\nx-scheme-handler/mailto=mailer.desktop\n")
        self.assertEqual(self.kinds()["mail"]["current"]["id"], "mailer.desktop")

    def test_terminal_from_xdg_terminals_list(self):
        (self.config / "xdg-terminals.list").write_text("# mine\nedit.desktop\nterm2.desktop:new-window\nterm.desktop\n")
        self.assertEqual(self.kinds()["terminal"]["current"]["id"], "term2.desktop", "a non-terminal entry is skipped, an action is cut off")

    def test_terminal_command_is_the_programs_name(self):
        self.assertEqual(self.tool("terminal-command").stdout, "", "no terminal chosen: nothing")
        for name, exec_line in (("term.desktop", 'Exec=ghostty --gtk-single-instance=true %U'), ("term2.desktop", 'Exec="/opt/my term/foot" -e %u')):
            f = self.home / "share/applications" / name
            f.write_text(f.read_text().replace("Exec=true", exec_line))
        (self.config / "xdg-terminals.list").write_text("term.desktop\n")
        self.assertEqual(self.tool("terminal-command").stdout, "ghostty\n", "arguments and field codes are cut off")
        (self.config / "xdg-terminals.list").write_text("term2.desktop\n")
        self.assertEqual(self.tool("terminal-command").stdout, "/opt/my term/foot\n", "a quoted path stays whole")

    def test_system_monitor_is_offered_by_category_and_falls_back(self):
        k = self.kinds()["sysmon"]
        self.assertEqual(self.ids(k), ["monitor-a.desktop", "monitor-b.desktop"])
        self.assertIsNone(k["current"])
        self.assertEqual(k["fallback"]["id"], "monitor-a.desktop", "none chosen, no Mission Center: the first")
        self.assertEqual(self.tool("system-monitor").stdout, "monitor-a.desktop\n")
        mc = self.home / "share/applications/io.missioncenter.MissionCenter.desktop"
        mc.write_text("[Desktop Entry]\nType=Application\nExec=true\nName=Mission Center\nCategories=System;Monitor;\n")
        self.assertEqual(self.tool("system-monitor").stdout, "io.missioncenter.MissionCenter.desktop\n", "Mission Center until one is chosen")
        self.tool("set", "sysmon", "monitor-b.desktop")
        self.assertEqual(self.tool("system-monitor").stdout, "monitor-b.desktop\n")
        self.assertEqual(self.kinds()["sysmon"]["current"]["id"], "monitor-b.desktop")
        self.assertEqual((self.config / "drift/system-monitor").read_text(), "monitor-b.desktop\n")
        self.assertFalse((self.config / "mimeapps.list").exists(), "no MIME type, so no mimeapps.list")
        (self.home / "share/applications/monitor-b.desktop").unlink()
        self.assertEqual(self.tool("system-monitor").stdout, "io.missioncenter.MissionCenter.desktop\n", "a chosen app that is gone: back to the fallback")

    def test_calendar_for_the_calendar_button(self):
        # Offered by the type or the category; none chosen: what opens .ics, else the first calendar app.
        k = self.kinds()["calendar"]
        self.assertEqual(self.ids(k), ["cal.desktop", "planner.desktop"])
        self.assertEqual(self.tool("calendar").stdout, "cal.desktop\n", "nothing opens .ics: the first calendar app")
        (self.home / "share/applications/mimeinfo.cache").write_text("[MIME Cache]\ntext/calendar=planner.desktop;\n")
        self.assertEqual(self.tool("calendar").stdout, "planner.desktop\n", "what xdg-open would take")
        self.tool("set", "calendar", "cal.desktop")
        self.assertEqual(self.tool("calendar").stdout, "cal.desktop\n")
        self.assertIn("text/calendar=cal.desktop;", (self.config / "mimeapps.list").read_text())
        self.tool("set", "calendar", "planner.desktop")
        text = (self.config / "mimeapps.list").read_text()
        self.assertIn("text/calendar=planner.desktop;", text)
        self.assertIn("x-scheme-handler/webcal=planner.desktop;", text, "the webcal links too, as the app claims them")
        for name in ("cal.desktop", "planner.desktop"):
            (self.home / "share/applications" / name).unlink()
        self.assertEqual(self.tool("calendar").stdout, "", "none installed: nothing, so no button")

    def test_file_manager_for_super_e(self):
        # Nothing chosen: what xdg-open would take (mimeinfo.cache, the missing app skipped); chosen: that one.
        self.assertEqual(self.tool("file-manager").stdout, "kde-files.desktop\n")
        (self.config / "mimeapps.list").write_text("[Default Applications]\ninode/directory=pics.desktop\n")
        self.assertEqual(self.tool("file-manager").stdout, "pics.desktop\n")
        (self.home / "share/applications/mimeinfo.cache").unlink()
        (self.config / "mimeapps.list").unlink()
        self.assertEqual(self.tool("file-manager").stdout, "", "none at all: nothing")


class Writing(Sandbox):
    def test_choice_keeps_every_other_line(self):
        f = self.config / "mimeapps.list"
        f.write_text(MIMEAPPS)
        self.tool("set", "browser", "other-web.desktop")
        self.assertEqual(f.read_text(), MIMEAPPS.replace(
            "x-scheme-handler/http=web.desktop;",
            "x-scheme-handler/http=other-web.desktop;").replace(
            "application/json=code.desktop;\n",
            "application/json=code.desktop;\nx-scheme-handler/https=other-web.desktop;\ntext/html=other-web.desktop;\n"))
        k = self.kinds()
        self.assertEqual(k["browser"]["current"]["id"], "other-web.desktop")
        self.assertEqual(k["text"]["current"]["id"], "edit.desktop")

    def test_only_the_types_the_app_claims(self):
        self.tool("set", "image", "pics.desktop")
        self.assertEqual((self.config / "mimeapps.list").read_text(),
                         "[Default Applications]\nimage/jpeg=pics.desktop;\nimage/png=pics.desktop;\n")
        self.tool("set", "image", "web.desktop")
        k = self.kinds()
        self.assertEqual(k["image"]["current"]["id"], "pics.desktop", "jpeg, the first type, stays with Pics")
        self.tool("set", "image", "pics.desktop")
        self.assertEqual(self.kinds()["image"]["others"], [])

    def test_browser_and_mail_links(self):
        self.tool("set", "browser", "web.desktop")
        self.tool("set", "mail", "mailer.desktop")
        text = (self.config / "mimeapps.list").read_text()
        for line in ("x-scheme-handler/http=web.desktop;", "x-scheme-handler/https=web.desktop;", "text/html=web.desktop;",
                     "x-scheme-handler/mailto=mailer.desktop;"):
            self.assertIn(line, text)
        self.assertNotIn("image/png", text, "the browser's own image types are not the browser's job")

    def test_a_file_without_the_group_and_a_linked_file(self):
        real = self.home / "dotfiles-mimeapps.list"
        real.write_text("[Added Associations]\ntext/plain=edit.desktop;")
        (self.config / "mimeapps.list").symlink_to(real)
        self.tool("set", "text", "edit.desktop")
        self.assertTrue((self.config / "mimeapps.list").is_symlink(), "a link from the user's dotfiles stays a link")
        self.assertEqual(real.read_text(), "[Added Associations]\ntext/plain=edit.desktop;\n\n[Default Applications]\ntext/plain=edit.desktop;\n")

    def test_the_desktops_own_file_is_changed_where_it_names_the_type(self):
        own = self.config / "hyprland-mimeapps.list"
        own.write_text("[Default Applications]\nx-scheme-handler/http=other-web.desktop\nimage/png=pics.desktop;\n")
        self.tool("set", "browser", "web.desktop")
        self.assertEqual(own.read_text(), "[Default Applications]\nx-scheme-handler/http=web.desktop;\nimage/png=pics.desktop;\n")
        self.assertEqual(self.kinds()["browser"]["current"]["id"], "web.desktop")

    def test_terminal_goes_first_the_rest_stays(self):
        f = self.config / "xdg-terminals.list"
        f.write_text("# mine\nterm.desktop\nterm2.desktop:new-window\n")
        self.tool("set", "terminal", "term2.desktop")
        self.assertEqual(f.read_text(), "# mine\nterm2.desktop\nterm.desktop\n")
        self.assertEqual(self.kinds()["terminal"]["current"]["id"], "term2.desktop")
        self.assertFalse((self.config / "mimeapps.list").exists(), "the terminal has no MIME type")

    def test_refusals(self):
        self.assertIn("unknown kind", self.tool("set", "printer", "web.desktop", code=1).stderr)
        self.assertIn("not an installed app", self.tool("set", "browser", "gone.desktop", code=1).stderr)
        self.assertIn("not a terminal", self.tool("set", "terminal", "edit.desktop", code=1).stderr)
        self.assertIn("not a system monitor", self.tool("set", "sysmon", "edit.desktop", code=1).stderr)
        self.assertFalse((self.config / "mimeapps.list").exists())
        self.assertFalse((self.config / "xdg-terminals.list").exists())
        self.assertFalse((self.config / "drift/system-monitor").exists())


if __name__ == "__main__":
    unittest.main()
