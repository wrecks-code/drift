"""`drift theme`: write the fixed palette (theming/colors.json) to where Drift and the apps read colours.

Every app file is generated from the palette: each app has a map of its keys to palette roles
below, so a role changed in colors.json changes every file that uses it
(tests/unit/test_theme.py compares them role by role). `app_roles` in colors.json holds the roles
only apps use (GTK's success, the terminal's colours); the surfaces read `colors` alone.
What the apps need to pick them up (qt5ct/qt6ct's palette, Ghostty's theme, GTK's dark preference)
is set next to them, and so are the cursor, the fonts and the icons for GTK and Qt (`desktop`), from
the values the last `drift apply` used; `drift apply` hands them over itself when they change. A
file that differs is copied to the backups first, and what was there before Drift is kept for good
(originals.py): `drift uninstall` puts it back.
"""
import json
import shutil
import time

from . import originals
from .common import rel, report, run
from .helpers import write_atomic
from .paths import APPLY_STATE, BACKUPS, CONFIG_HOME, HOME, LIVE, PARTS, REPO, home_path
from .registry import read_defaults

THEMING = REPO / "theming"
QT_SCHEME = ".local/share/color-schemes/Drift.colors"
GSETTINGS = {"color-scheme": "prefer-dark", "gtk-theme": "adw-gtk3-dark"}
# The icons of Drift's own units (QS_ICON_THEME in systemd/), for the apps too.
ICON_THEME = "Papirus-Dark"
# Point sizes of the UI font and the mono font in GTK and Qt apps (GNOME's own).
FONT_SIZE, MONO_SIZE = 11, 10
# Appearance → Text size in apps: GTK's text-scaling-factor, and the Qt fonts' sizes times it.
TEXT_SCALE = {"small": 0.9, "normal": 1.0, "large": 1.25, "larger": 1.5}
HEAD = "Written by `drift theme` from Drift's palette (theming/colors.json), do not edit"

# GTK 3 (adw-gtk3) and GTK 4 (libadwaita) named colours.
GTK = {
    "accent_color": "primary",
    "accent_fg_color": "on_primary",
    "accent_bg_color": "primary",
    "destructive_bg_color": "error_container",
    "destructive_fg_color": "on_error_container",
    "destructive_color": "error",
    "success_bg_color": "success_container",
    "success_fg_color": "on_success_container",
    "success_color": "success",
    "window_bg_color": "surface",
    "window_fg_color": "on_surface",
    "headerbar_bg_color": "surface_container",
    "headerbar_backdrop_color": "surface_container",
    "headerbar_fg_color": "on_surface",
    "card_bg_color": "surface_container",
    "card_fg_color": "on_surface",
    "sidebar_bg_color": "surface_container",
    "sidebar_fg_color": "on_surface",
    "secondary_sidebar_bg_color": "surface_container_low",
    "secondary_sidebar_backdrop_color": "surface_container_low",
    "secondary_sidebar_fg_color": "on_surface",
    "view_bg_color": "surface_container_lowest",
    "view_fg_color": "on_surface",
    "overview_bg_color": "surface_container_lowest",
    "overview_fg_color": "on_surface",
    "popover_bg_color": "surface_container_highest",
    "popover_fg_color": "on_surface",
    "dialog_bg_color": "surface_container_high",
    "dialog_fg_color": "on_surface",
    "thumbnail_bg_color": "surface_container_high",
    "thumbnail_fg_color": "on_surface",
}
GTK_SAME = ("@define-color sidebar_border_color @sidebar_bg_color;",
            "@define-color sidebar_backdrop_color @sidebar_bg_color;")
THUNAR = """
/* Thunar transparency */
.thunar .view,
.thunar .sidebar,
.thunar .standard-view,
.thunar toolbar,
.thunar .path-bar,
window.thunar {
    background-color: alpha(@theme_bg_color, 0.5);
}
"""

# KDE's colour scheme, which qt5ct/qt6ct read: the foregrounds every set shares, then each set's own.
QT_FOREGROUND = {
    "DecorationFocus": "primary",
    "DecorationHover": "primary",
    "ForegroundActive": "primary",
    "ForegroundInactive": "on_surface_variant",
    "ForegroundLink": "on_surface",
    "ForegroundNegative": "error",
    "ForegroundNeutral": "on_surface_variant",
    "ForegroundNormal": "on_surface",
    "ForegroundPositive": "on_surface",
    "ForegroundVisited": "on_surface_variant",
}
QT_PLAIN = {"BackgroundAlternate": "surface", "BackgroundNormal": "surface"}
QT_SETS = {
    "Button": QT_PLAIN,
    "Complementary": {"BackgroundAlternate": "surface_container", "BackgroundNormal": "surface"},
    "Header": QT_PLAIN,
    "Header][Inactive": QT_PLAIN,
    "Selection": {"BackgroundAlternate": "primary_container", "BackgroundNormal": "primary",
                  "ForegroundActive": "on_primary", "ForegroundNormal": "on_primary"},
    "Tooltip": QT_PLAIN,
    "View": {"BackgroundAlternate": "surface_container_low", "BackgroundNormal": "surface"},
    "Window": QT_PLAIN,
}
# The effects' colour is a role, the rest fixed numbers.
QT_EFFECTS = {
    "Disabled": ("on_surface_variant", {"ColorAmount": "0", "ColorEffect": "0", "ContrastAmount": "0.65",
                                        "ContrastEffect": "1", "IntensityAmount": "0.1", "IntensityEffect": "2"}),
    "Inactive": ("outline", {"ChangeSelectionColor": "true", "ColorAmount": "0.025", "ColorEffect": "2",
                             "ContrastAmount": "0.1", "ContrastEffect": "2", "Enable": "false",
                             "IntensityAmount": "0", "IntensityEffect": "0"}),
}
QT_WM = {
    "activeBackground": "surface",
    "activeBlend": "on_surface",
    "activeForeground": "on_surface",
    "inactiveBackground": "surface",
    "inactiveBlend": "on_surface_variant",
    "inactiveForeground": "on_surface_variant",
}
# qt5ct/qt6ct's own palette: QPalette's 21 roles in their order (WindowText, Button, Light, Midlight,
# Dark, Mid, Text, BrightText, ButtonText, Base, Window, Shadow, Highlight, HighlightedText, Link,
# LinkVisited, AlternateBase, NoRole, ToolTipBase, ToolTipText, PlaceholderText).
QT_PALETTE = {
    "active_colors": ("on_surface", "surface", "surface_container", "outline", "outline_variant", "outline_variant",
                      "on_surface", "on_surface", "on_surface", "surface", "surface", "shadow", "primary", "on_primary",
                      "on_surface_variant", "on_surface_variant", "surface_container_low", "surface", "surface",
                      "on_surface_variant", "on_surface_variant"),
    "disabled_colors": ("on_surface_variant", "outline_variant", "surface_container", "outline", "outline_variant",
                        "outline_variant", "on_surface_variant", "on_surface_variant", "on_surface_variant",
                        "outline_variant", "outline_variant", "shadow", "outline_variant", "on_surface_variant",
                        "on_surface_variant", "on_surface_variant", "outline_variant", "outline_variant",
                        "outline_variant", "on_surface_variant", "on_surface_variant"),
    "inactive_colors": ("on_surface_variant", "surface", "surface_container", "outline", "outline_variant",
                        "outline_variant", "on_surface_variant", "on_surface_variant", "on_surface_variant", "surface",
                        "surface", "shadow", "on_surface_variant", "on_primary", "on_surface_variant",
                        "on_surface_variant", "surface_container_low", "surface", "surface", "on_surface_variant",
                        "on_surface_variant"),
}

GHOSTTY = {
    "background": "surface",
    "foreground": "on_surface",
    "cursor-color": "primary",
    "selection-background": "selection",
    "selection-foreground": "primary",
}
# The terminal's 16 colours: 0-7 normal, 8-15 bright.
GHOSTTY_PALETTE = ("surface_container", "red", "green", "yellow", "blue", "magenta", "cyan", "primary_container",
                   "bright_black", "bright_red", "bright_green", "bright_yellow", "bright_blue", "bright_magenta",
                   "bright_cyan", "primary")

# Hyprland's own dialogs (hyprland-guiutils, hyprtoolkit).
HYPRTOOLKIT = {
    "background": "surface",
    "base": "surface_container",
    "alternate_base": "surface_container_high",
    "text": "on_surface",
    "bright_text": "on_surface",
    "link_text": "primary",
    "accent": "primary",
    "accent_secondary": "secondary",
}
# Fonts and rounding: Appearance's variables (parts/style/apply.py).
HYPRTOOLKIT_STYLE = {
    "font_family": "drift_font",
    "font_family_monospace": "drift_mono_font",
    "rounding_large": "drift_rounding_large",
    "rounding_small": "drift_rounding_small",
}


def palette(path=None):
    """({mode: {role: "#rrggbb"}} with the app roles, the mode the apps use). The light roles are
    read only for GTK 4's prefers-color-scheme: light (gtk4 below); Drift itself is dark."""
    data = json.loads((path or THEMING / "colors.json").read_text())
    extra = data.get("app_roles", {})
    return {m: {**roles, **extra.get(m, {})} for m, roles in data["colors"].items()}, data["mode"]


def rgb(colour):
    return colour.lstrip("#").lower()


def gtk_block(roles, indent=""):
    lines = [f"@define-color {key} #{rgb(roles[role])};" for key, role in GTK.items()] + list(GTK_SAME)
    return "".join(f"{indent}{l}\n" for l in lines)


def gtk3(p, mode):
    return f"/* {HEAD}. */\n\n" + gtk_block(p[mode]) + THUNAR


def gtk4(p, mode):
    out = f"/* {HEAD}. */\n"
    for m in ("light", "dark"):
        out += f"\n@media (prefers-color-scheme: {m}) {{\n" + gtk_block(p[m], "    ") + "}\n"
    return out


def qt_colors(p, mode):
    roles = p[mode]

    def triple(role):
        h = rgb(roles[role])
        return ",".join(str(int(h[i:i + 2], 16)) for i in (0, 2, 4))

    def section(name, keys):
        return f"\n[{name}]\n" + "".join(f"{k}={keys[k]}\n" for k in sorted(keys))

    out = f"# {HEAD}.\n[KDE]\ncontrast=4\n\n[General]\nColorScheme=Drift\nName=Drift\n"
    for name, (role, fixed) in QT_EFFECTS.items():
        out += section(f"ColorEffects:{name}", {**fixed, "Color": triple(role)})
    for name, own in QT_SETS.items():
        out += section(f"Colors:{name}", {k: triple(r) for k, r in {**QT_FOREGROUND, **own}.items()})
    out += section("WM", {k: triple(r) for k, r in QT_WM.items()})
    out += "\n[ColorScheme]\n" + "".join(f"{k}={', '.join('#' + rgb(roles[r]) for r in v)}\n" for k, v in QT_PALETTE.items())
    return out


def ghostty(p, mode):
    roles = p[mode]
    out = f"# {HEAD}.\n" + "".join(f"{k} = #{rgb(roles[r])}\n" for k, r in GHOSTTY.items()) + "\n"
    return out + "".join(f"palette = {i}=#{rgb(roles[r])}\n" for i, r in enumerate(GHOSTTY_PALETTE))


def style_fallback():
    """Appearance's variables at their defaults (parts/style/apply.py), for a file that sources
    lock-style.conf: they hold until the first `drift apply` wrote it."""
    from .apply import load
    style = load("drift_theme_style", PARTS / "style/apply.py")
    defaults, _ = read_defaults(PARTS / "style/defaults.js")
    used = {f"${v} " for v in HYPRTOOLKIT_STYLE.values()}
    return [l for l in style.generate(defaults or {}, None).splitlines() if l[:l.find(" ") + 1] in used]


def hyprtoolkit(p, mode):
    roles = p[mode]
    out = f"# {HEAD}: Hyprland's own dialogs (hyprland-guiutils).\n"
    out += "".join(f"{k} = rgb({rgb(roles[r])})\n" for k, r in HYPRTOOLKIT.items())
    out += f"icon_theme = {ICON_THEME}\n"
    out += "\n# Fonts and rounding: drift · Appearance, which `drift apply` writes to lock-style.conf.\n"
    out += "".join(f"{l}\n" for l in style_fallback()) + "source = ~/.config/drift/lock-style.conf\n"
    return out + "".join(f"{k} = ${v}\n" for k, v in HYPRTOOLKIT_STYLE.items())


def hyprlang_roles(p, mode):
    """Every role as a hyprlang variable `$drift_<role>`, for config/hyprlock.conf."""
    return f"# {HEAD}.\n" + "".join(f"$drift_{r} = rgb({rgb(v)})\n" for r, v in p[mode].items())


# What `drift theme` generates: where it goes and how.
FILES = {
    ".config/gtk-3.0/gtk.css": gtk3,
    ".config/gtk-4.0/gtk.css": gtk4,
    QT_SCHEME: qt_colors,
    ".config/ghostty/themes/drift": ghostty,
    ".config/hypr/hyprtoolkit.conf": hyprtoolkit,
    ".config/drift/colors.conf": hyprlang_roles,
}


def generate(path=None):
    """{path under HOME: text} of every file `drift theme` writes from the palette."""
    source = path or THEMING / "colors.json"
    p, mode = palette(source)
    return {".config/drift/colors.json": source.read_text(), **{t: make(p, mode) for t, make in FILES.items()}}


def placed(target):
    """Where a path `generate` names (under HOME) is read: one under .config/ in the config home
    ($XDG_CONFIG_HOME when set, as every app it is for reads it)."""
    return home_path(target)


# `drift theme --dry-run`: write and gsettings say what they would do and change nothing.
DRY = False


def write(target, text, stamp=None):
    """Writes `text` if it differs; with a `stamp`, the old file goes to the backups first."""
    if target.is_file() and target.read_text() == text:
        return
    if DRY:
        report("ok", f"would write {rel(target)}" + (" (the old one kept in the backups)" if target.exists() else ""))
        return
    if stamp and (target.exists() or target.is_symlink()):
        backup = BACKUPS / stamp / (target.relative_to(HOME) if target.is_relative_to(HOME) else target.relative_to(target.anchor))
        backup.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(target, backup, follow_symlinks=False)
        report("ok", f"kept the old {rel(target)} in {rel(backup.parent)}")
    originals.remember(target, text)
    write_atomic(target, text)
    report("ok", f"wrote {rel(target)}")


def set_keys(text, section, values):
    """`text` of an ini file with `values` set in [section]; every other line stays as it is."""
    lines = text.splitlines()
    head = f"[{section}]"
    if head not in lines:
        lines += ([""] if lines else []) + [head]
    start = lines.index(head) + 1
    end = next((i for i in range(start, len(lines)) if lines[i].startswith("[")), len(lines))
    left = dict(values)
    for i in range(start, end):
        key = lines[i].split("=", 1)[0].strip()
        if key in left:
            lines[i] = f"{key}={left.pop(key)}"
    lines[start:start] = [f"{k}={v}" for k, v in left.items()]
    return "\n".join(lines) + "\n"


def ghostty_theme(stamp):
    folder = CONFIG_HOME / "ghostty"
    config = folder / "config"
    text = config.read_text() if config.is_file() else ""
    other = folder / "config.ghostty"
    lines = text.splitlines() + (other.read_text().splitlines() if other.is_file() else [])
    themes = [l.split("=", 1)[1].strip() for l in lines if l.split("=", 1)[0].strip() == "theme" and "=" in l]
    if "drift" in themes:
        return
    if not themes:
        write(config, text + ("\n" if text and not text.endswith("\n") else "") + "theme = drift\n", stamp)
    else:
        report("WARN", f"Ghostty uses its own theme ({', '.join(themes)}); `theme = drift` gives Drift's colours")


def qt_font(tool, family, size):
    """A font as qt5ct/qt6ct store it (QFont::toString), quoted: QSettings reads bare commas as a list."""
    rest = "-1,5,50,0,0,0,0,0" if tool == "qt5ct" else "-1,5,400,0,0,0,0,0,0,0,0,0,0,1"
    return f'"{family},{size},{rest}"'


def gsettings(values):
    """Sets the org.gnome.desktop.interface keys that differ, on the real system only (a sandbox,
    the tests, reports what it skipped). [(code, output)] of the ones that failed."""
    failed = []
    for key, v in values.items():
        if not LIVE or DRY:
            report("ok", f"{'would run' if DRY else 'not live, skipped:'} gsettings set org.gnome.desktop.interface {key} {v}")
            continue
        if not shutil.which("gsettings"):
            break
        code, out = run(["gsettings", "get", "org.gnome.desktop.interface", key])
        if code == 0 and out.strip().strip("'") == str(v):
            continue
        if code == 0:
            originals.remember_key(key, out.strip(), v)
        code, out = run(["gsettings", "set", "org.gnome.desktop.interface", key, str(v)])
        if code:
            failed.append((code, f"gsettings {key}: {out.strip()}"))
    return failed


def desktop(font=None, mono=None, cursor=None, size=None, appearance=None, stamp=None, text=None):
    """The icons, and the fonts and cursor given, for GTK apps (gsettings, which the GTK file picker
    and the Flatpaks' settings portal read too) and Qt apps (qt5ct/qt6ct; Qt takes the cursor from
    the environment Keyboard & Mouse sets, XCURSOR_*). `appearance`: more [Appearance] keys for
    qt5ct/qt6ct. `text`: the text size (TEXT_SCALE's names; None leaves GTK's factor and keeps the
    Qt sizes at 100 %). [(code, output)] of what failed, as `live` in a part's apply.py returns it."""
    scale = TEXT_SCALE.get(text, 1.0)
    sized = lambda pt: round(pt * scale, 1) if scale != 1.0 else pt
    for tool in ("qt5ct", "qt6ct"):
        conf = CONFIG_HOME / tool / f"{tool}.conf"
        now = conf.read_text() if conf.is_file() else ""
        new = set_keys(now, "Appearance", {**(appearance or {}), "icon_theme": ICON_THEME})
        fonts = {k: qt_font(tool, f, sized(s)) for k, f, s in (("general", font, FONT_SIZE), ("fixed", mono, MONO_SIZE)) if f}
        if fonts:
            new = set_keys(new, "Fonts", fonts)
        write(conf, new, stamp)
    keys = {"icon-theme": ICON_THEME}
    if font:
        keys["font-name"] = f"{font} {FONT_SIZE}"
    if mono:
        keys["monospace-font-name"] = f"{mono} {MONO_SIZE}"
    if cursor:
        keys["cursor-theme"] = cursor
    if size:
        keys["cursor-size"] = int(size)
    if text in TEXT_SCALE:
        keys["text-scaling-factor"] = scale
    return gsettings(keys)


def applied(part, sid):
    """A part's values as the last `drift apply` used them (state/apply/<id>.json), its defaults before."""
    defaults, _ = read_defaults(PARTS / part / "defaults.js")
    try:
        last = json.loads((APPLY_STATE / f"{sid}.json").read_text())
    except (OSError, ValueError):
        last = {}
    return {**(defaults or {}), **(last if isinstance(last, dict) else {})}


def theme(dry_run=False):
    # The files it replaces go to ~/.local/share/drift-backups/theme-<stamp>/; the last few are kept.
    global DRY
    if dry_run:
        DRY = True
        try:
            return theme_dry_run()
        finally:
            DRY = False
    stamp = "theme-" + time.strftime("%Y%m%d-%H%M%S")
    for target, text in generate().items():
        write(placed(target), text, stamp)
    ghostty_theme(stamp)
    # Hyprland's border and shadow colours come from the palette through drift · Windows'
    # hypr-settings.lua (parts/hypr/apply.py); Hyprland reloads when it changes. It also leaves the
    # values the cursor and the fonts below are read from.
    from .apply import apply
    apply()
    style, pointer = applied("style", "driftStyle"), applied("input", "driftInput")
    failed = desktop(font=style.get("font"), mono=style.get("monoFont"), text=style.get("textSize"),
                     cursor=pointer.get("cursorTheme"), size=pointer.get("cursorSize"),
                     appearance={"color_scheme_path": str(HOME / QT_SCHEME), "custom_palette": "true"}, stamp=stamp)
    for _, out in failed + gsettings(GSETTINGS):
        report("WARN", out)
    from .migrate import prune_backups
    prune_backups()
    report("ok", "colours, cursor, fonts and icons written; apps that are open show them after a restart")


def theme_dry_run():
    """The theme's files and keys as `theme` would write them, then what its apply would change.
    gsettings keys are named whether or not they differ (asking is a live read)."""
    stamp = "theme-dry-run"
    for target, text in generate().items():
        write(placed(target), text, stamp)
    ghostty_theme(stamp)
    from .apply import apply_dry_run
    apply_dry_run()
    style, pointer = applied("style", "driftStyle"), applied("input", "driftInput")
    desktop(font=style.get("font"), mono=style.get("monoFont"), cursor=pointer.get("cursorTheme"), size=pointer.get("cursorSize"),
            appearance={"color_scheme_path": str(HOME / QT_SCHEME), "custom_palette": "true"}, stamp=stamp)
    gsettings(GSETTINGS)
    report("ok", "dry run: nothing written")
