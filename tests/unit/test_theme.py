"""`drift theme`: the fixed palette lands where the apps read it, every app file generated from the
palette's roles; the cursor, the fonts and the icons reach GTK and Qt apps.
Run: python3 -m unittest discover -s tests/unit -p 'test_*.py'"""
import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).parents[2]
sys.path.insert(0, str(REPO / "bin"))
from drift_lib import theme as T  # noqa: E402

COLORS = REPO / "theming/colors.json"
HEX = re.compile(r"#([0-9a-fA-F]{6})\b|rgba?\(([0-9a-fA-F]{6})|=(\d+),(\d+),(\d+)$", re.M)


def drift(home, *args, settings=None):
    if settings is not None:
        (home / ".config/drift").mkdir(parents=True, exist_ok=True)
        (home / ".config/drift/settings.json").write_text(json.dumps({"$version": 1, **settings}))
    env = dict(os.environ, DRIFT_HOME=str(home))
    r = subprocess.run([sys.executable, str(REPO / "bin/drift"), *args], env=env, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stdout + r.stderr
    return r.stdout


def load_module(path):
    spec = importlib.util.spec_from_file_location(f"drift_test_{path.parent.name}", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def unique_palette(folder):
    """colors.json with a colour of its own for every role in every mode: a colour in a generated
    file then names the one role it came from."""
    data = json.loads(COLORS.read_text())
    n = 0
    for section in ("colors", "app_roles"):
        for roles in data[section].values():
            for role in roles:
                n += 1
                roles[role] = "#%06x" % (0x100000 + n * 0x0101)
    path = folder / "colors.json"
    path.write_text(json.dumps(data))
    return path, T.palette(path)[0]


def hexes(text):
    """Every colour in a file as "rrggbb", in order."""
    return [(m[1] or m[2] or "%02x%02x%02x" % tuple(int(x) for x in m.group(3, 4, 5))).lower() for m in HEX.finditer(text)]


def pairs(text, pattern):
    """{key: "rrggbb"} for the lines `pattern` (groups: key, colour) matches."""
    return {m[1]: hexes(m[0])[0] for m in re.finditer(pattern, text, re.M)}


class Theme(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="drift-theme-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)

    def read(self, path):
        return (self.home / path).read_text()

    def test_empty_home(self):
        out = drift(self.home, "theme")
        self.assertEqual(json.loads(self.read(".config/drift/colors.json"))["colors"]["dark"]["surface"], "#131313")
        self.assertIn("background = rgb(131313)", self.read(".config/hypr/hyprtoolkit.conf"))
        self.assertIn("$drift_surface = rgb(131313)", self.read(".config/drift/colors.conf"))
        self.assertEqual(self.read(".config/ghostty/config"), "theme = drift\n")
        self.assertIn(f"color_scheme_path={self.home}/.local/share/color-schemes/Drift.colors", self.read(".config/qt6ct/qt6ct.conf"))
        self.assertIn('active_border = "rgb(919191)"', self.read(".config/drift/hypr-settings.lua"), "the border from the palette")
        self.assertEqual([f.name for f in (self.home / ".local/share/drift-backups").rglob("*")], ["before-drift", "index.json"], "nothing was there to keep")
        self.assertNotIn("FAIL", out)
        self.assertNotIn("wrote", drift(self.home, "theme"))
        for target, text in T.generate().items():
            self.assertEqual(self.read(target), text, target)

    def test_keeps_what_was_there(self):
        for path, text in ((".config/qt6ct/qt6ct.conf", "[Appearance]\ncolor_scheme_path=/old\nstyle=kvantum\n\n[Fonts]\nfixed=x\nother=y\n"),
                           (".config/ghostty/config", "font-size = 12\n"),
                           (".config/gtk-4.0/gtk.css", "mine\n")):
            (self.home / path).parent.mkdir(parents=True)
            (self.home / path).write_text(text)
        drift(self.home, "theme")
        qt = self.read(".config/qt6ct/qt6ct.conf")
        for line in ("custom_palette=true", "style=kvantum", "[Fonts]", "other=y", 'fixed="JetBrains Mono,10,'):
            self.assertIn(line, qt)
        self.assertNotIn("/old", qt)
        self.assertNotIn("fixed=x", qt)
        self.assertEqual(self.read(".config/ghostty/config"), "font-size = 12\ntheme = drift\n")
        [backup] = self.home.glob(".local/share/drift-backups/theme-*/.config/gtk-4.0/gtk.css")
        self.assertEqual(backup.read_text(), "mine\n")
        self.assertEqual(self.read(".local/share/drift-backups/before-drift/files/.config/gtk-4.0/gtk.css"), "mine\n")

    def test_every_colour_is_its_role(self):
        path, p = unique_palette(self.home)
        mode = json.loads(path.read_text())["mode"]
        files = T.generate(path)
        role = lambda m, r: T.rgb(p[m][r])
        # Not one colour in an app file that is not a role's.
        known = {T.rgb(v) for roles in p.values() for v in roles.values()}
        for target, text in files.items():
            self.assertEqual(set(hexes(text)) - known, set(), target)

        gtk3 = pairs(files[".config/gtk-3.0/gtk.css"], r"@define-color (\w+) (#\w+);")
        self.assertEqual(gtk3, {k: role(mode, r) for k, r in T.GTK.items()})
        gtk4 = files[".config/gtk-4.0/gtk.css"]
        for m in ("light", "dark"):
            block = re.search(r"prefers-color-scheme: %s\) \{(.*?)\n\}" % m, gtk4, re.S)[1]
            self.assertEqual(pairs(block, r"@define-color (\w+) (#\w+);"), {k: role(m, r) for k, r in T.GTK.items()}, m)

        qt = files[T.QT_SCHEME]
        section = lambda name: qt.split(f"[{name}]\n")[1].split("\n\n")[0]
        for name, own in T.QT_SETS.items():
            self.assertEqual(pairs(section(f"Colors:{name}"), r"^(\w+)=(\d+,\d+,\d+)$"),
                             {k: role(mode, r) for k, r in {**T.QT_FOREGROUND, **own}.items()}, name)
        for name, (r, _) in T.QT_EFFECTS.items():
            self.assertEqual(pairs(section(f"ColorEffects:{name}"), r"^(\w+)=(\d+,\d+,\d+)$"), {"Color": role(mode, r)}, name)
        self.assertEqual(pairs(section("WM"), r"^(\w+)=(\d+,\d+,\d+)$"), {k: role(mode, r) for k, r in T.QT_WM.items()})
        for key, roles in T.QT_PALETTE.items():
            self.assertEqual(hexes(re.search(rf"^{key}=(.*)$", qt, re.M)[1]), [role(mode, r) for r in roles], key)

        ghostty = files[".config/ghostty/themes/drift"]
        self.assertEqual(pairs(ghostty, r"^([\w-]+) = (#\w+)$"), {k: role(mode, r) for k, r in T.GHOSTTY.items()})
        self.assertEqual(pairs(ghostty, r"^palette = (\d+)=(#\w+)$"), {str(i): role(mode, r) for i, r in enumerate(T.GHOSTTY_PALETTE)})

        toolkit = files[".config/hypr/hyprtoolkit.conf"]
        self.assertEqual(pairs(toolkit, r"^(\w+) = (rgb\(\w+\))$"), {k: role(mode, r) for k, r in T.HYPRTOOLKIT.items()})
        self.assertEqual(pairs(files[".config/drift/colors.conf"], r"^\$drift_(\w+) = (rgb\(\w+\))$"),
                         {r: role(mode, r) for r in p[mode]})

        hypr = load_module(REPO / "parts/hypr/apply.py")
        self.assertEqual(hypr.colours(path), {k: role(mode, r) for k, r in hypr.ROLES.items()})

    def test_one_role_changes_every_app_file(self):
        before = T.generate()
        data = json.loads(COLORS.read_text())
        data["colors"]["dark"]["surface"] = "#123456"
        data["colors"]["light"]["surface"] = "#654321"
        path = self.home / "colors.json"
        path.write_text(json.dumps(data))
        after = T.generate(path)
        for target in before:
            self.assertNotEqual(before[target], after[target], target)

    def test_hyprlock_uses_roles(self):
        """config/hyprlock.conf is linked, not generated: its colours are `$drift_<role>` from
        colors.conf, and the lines that hold until it exists are the palette's and the style's defaults."""
        text = (REPO / "config/hyprlock.conf").read_text()
        p, mode = T.palette()
        fallback = dict(re.findall(r"^\$drift_(\w+) = rgb\((\w+)\)$", text, re.M))
        self.assertEqual(fallback, {r: T.rgb(p[mode][r]) for r in fallback})
        body = text[text.index("general {"):]
        self.assertEqual(hexes(body), [], "a colour in hyprlock.conf that is not a role")
        used = {m for m in re.findall(r"color = \$drift_(\w+)", body)}
        self.assertTrue(used)
        self.assertEqual(used - set(fallback), set(), "a role without a line that holds until colors.conf exists")
        style = load_module(REPO / "parts/style/apply.py")
        defaults = {"cornerRounding": 100, "font": "Manrope", "monoFont": "JetBrains Mono", "style": "pop", "speed": 100, "reduceMotion": False}
        lines = re.findall(r"^\$drift_(?:font|rounding|lock_motion|lock_in|lock_out|lock_micro)(?:_curve)? .*$", text, re.M)
        self.assertGreater(len(lines), 8)
        for line in lines:
            self.assertIn(line + "\n", style.generate(defaults, None))

    def test_cursor_fonts_and_icons_reach_gtk_and_qt(self):
        settings = {"driftStyle": {"font": "Inter", "monoFont": "Fira Code", "cornerRounding": 50},
                    "driftInput": {"cursorTheme": "Adwaita", "cursorSize": 32}}
        out = drift(self.home, "theme", settings=settings)
        for key, v in (("icon-theme", "Papirus-Dark"), ("font-name", "Inter 11"), ("monospace-font-name", "Fira Code 10"),
                       ("cursor-theme", "Adwaita"), ("cursor-size", "32")):
            self.assertIn(f"gsettings set org.gnome.desktop.interface {key} {v}\n", out)
        for tool, weight in (("qt5ct", "50"), ("qt6ct", "400")):
            qt = self.read(f".config/{tool}/{tool}.conf")
            self.assertIn("icon_theme=Papirus-Dark", qt)
            self.assertIn(f'general="Inter,11,-1,5,{weight},', qt)
            self.assertIn(f'fixed="Fira Code,10,-1,5,{weight},', qt)
        style = self.read(".config/drift/lock-style.conf")
        for line in ("$drift_font = Inter", "$drift_mono_font = Fira Code", "$drift_rounding_large = 7", "$drift_rounding_small = 4"):
            self.assertIn(line + "\n", style)
        self.assertIn("source = ~/.config/drift/lock-style.conf\nfont_family = $drift_font\n", self.read(".config/hypr/hyprtoolkit.conf"))

    def test_apply_hands_them_over_in_the_session(self):
        """`drift apply --reload` in the session: the style's and the input's `live` hand the fonts
        and the cursor to GTK and Qt (a sandbox here: qt5ct/qt6ct written, gsettings reported)."""
        code = f"""
import sys
sys.path.insert(0, {str(REPO / 'bin')!r})
from drift_lib.apply import load
style = load("s", {str(REPO / 'parts/style/apply.py')!r})
pointer = load("i", {str(REPO / 'parts/input/apply.py')!r})
calls = []
run = lambda cmd: calls.append(cmd) or (0, "")
print(style.live({{"font": "Inter", "monoFont": "Fira Code"}}, False, run))
print(pointer.live({{"cursorTheme": "Adwaita", "cursorSize": 40}}, False, run))
print(calls)
"""
        r = subprocess.run([sys.executable, "-c", code], env=dict(os.environ, DRIFT_HOME=str(self.home)),
                           capture_output=True, text=True, timeout=30)
        self.assertEqual(r.returncode, 0, r.stderr)
        for want in ("font-name Inter 11", "cursor-theme Adwaita", "cursor-size 40", "['hyprctl', 'setcursor', 'Adwaita', '40']"):
            self.assertIn(want, r.stdout)
        self.assertIn('general="Inter,11,', self.read(".config/qt6ct/qt6ct.conf"))



class TextSize(unittest.TestCase):
    """Appearance → Text size in apps: GTK's text-scaling-factor, Qt's font sizes times it."""
    def test_the_written_values(self):
        from drift_lib import theme as th
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(th, "CONFIG_HOME", Path(tmp)), \
                mock.patch.multiple(th.originals, FOLDER=Path(tmp) / "kept", INDEX=Path(tmp) / "kept/index.json"), \
                mock.patch.object(th, "gsettings", side_effect=lambda keys: [("keys", keys)]) as gs:
            out = th.desktop(font="Inter", mono="Fira Code", text="large")
            self.assertEqual(out[0][1]["text-scaling-factor"], 1.25)
            self.assertEqual(out[0][1]["font-name"], "Inter 11", "GTK scales the font itself")
            qt6 = (Path(tmp) / "qt6ct/qt6ct.conf").read_text()
            self.assertIn('general="Inter,13.8,', qt6)
            self.assertIn('fixed="Fira Code,12.5,', qt6)
            th.desktop(font="Inter", mono="Fira Code", text="normal")
            self.assertEqual(gs.call_args.args[0]["text-scaling-factor"], 1.0)
            self.assertIn('general="Inter,11,', (Path(tmp) / "qt6ct/qt6ct.conf").read_text())
            th.desktop(font="Inter")
            self.assertNotIn("text-scaling-factor", gs.call_args.args[0], "no size given: GTK's own factor stays")


if __name__ == "__main__":
    unittest.main()
