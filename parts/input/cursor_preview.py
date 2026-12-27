"""Pictures of cursor themes for Keyboard & Mouse: the arrow and the pointer hand of each theme
as a small PNG, read from the theme's own xcursor files (no tool needed: the format is a plain
header and ARGB pixels). `cursor_preview.py <cache dir> <theme>...` writes <cache>/<theme>-arrow.png
and <theme>-hand.png (the cache is kept while the theme's folder is not newer) and prints one line
per theme: `theme<TAB>arrow<TAB>hand`, a picture's path or `-` where the theme has none."""
import os
import struct
import sys
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(os.path.realpath(__file__)).parents[2] / "bin"))
from drift_lib.paths import DATA_HOME  # noqa: E402

IMAGE = 0xFFFD0002
WANT = 32  # nominal size to pick, the nearest one
ARROWS = ("left_ptr", "default", "arrow", "top_left_arrow")
HANDS = ("hand2", "pointer", "hand1", "pointing_hand")


def theme_dirs():
    home = Path.home()
    return [home / ".icons", DATA_HOME / "icons", Path("/usr/local/share/icons"), Path("/usr/share/icons")]


def find_theme(name, dirs=None):
    for d in dirs or theme_dirs():
        if (d / name).is_dir():
            return d / name
    return None


def inherits(theme):
    """The themes a theme falls back to, from its index.theme."""
    try:
        for line in (theme / "index.theme").read_text(errors="replace").splitlines():
            if line.strip().startswith("Inherits"):
                return [s.strip() for s in line.split("=", 1)[1].split(",") if s.strip()]
    except OSError:
        pass
    return []


def find_cursor(name, names, dirs=None, seen=None):
    """The file of the first of `names` the theme has, or one of the themes it inherits."""
    seen = seen if seen is not None else set()
    if name in seen:
        return None
    seen.add(name)
    theme = find_theme(name, dirs)
    if theme is None:
        return None
    for n in names:
        f = theme / "cursors" / n
        if f.is_file():
            return f
    for parent in inherits(theme):
        f = find_cursor(parent, names, dirs, seen)
        if f:
            return f
    return None


def read_xcursor(data, want=WANT):
    """(width, height, RGBA bytes) of the image nearest `want` px, or None when `data` is no xcursor."""
    if data[:4] != b"Xcur" or len(data) < 16:
        return None
    _, _, ntoc = struct.unpack_from("<3I", data, 4)
    best = None
    for i in range(min(ntoc, 4096)):
        kind, size, pos = struct.unpack_from("<3I", data, 16 + 12 * i)
        if kind == IMAGE and (best is None or abs(size - want) < abs(best[0] - want)):
            best = (size, pos)
    if best is None:
        return None
    _, _, _, _, w, h = struct.unpack_from("<6I", data, best[1])
    if not 0 < w <= 512 or not 0 < h <= 512 or best[1] + 36 + w * h * 4 > len(data):
        return None
    px = struct.unpack_from(f"<{w * h}I", data, best[1] + 36)
    out = bytearray()
    for p in px:
        a, r, g, b = p >> 24, (p >> 16) & 255, (p >> 8) & 255, p & 255
        if 0 < a < 255:  # xcursor stores premultiplied alpha, PNG does not
            r, g, b = min(255, r * 255 // a), min(255, g * 255 // a), min(255, b * 255 // a)
        out += bytes((r, g, b, a))
    return w, h, bytes(out)


def png(w, h, rgba):
    def chunk(kind, body):
        c = kind + body
        return struct.pack(">I", len(body)) + c + struct.pack(">I", zlib.crc32(c))
    rows = b"".join(b"\x00" + rgba[y * w * 4:(y + 1) * w * 4] for y in range(h))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", w, h, 8, 6, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def render(theme, names, target, dirs=None):
    """Writes the picture of the first of `names` the theme has; True when there is one."""
    f = find_cursor(theme, names, dirs)
    if f is None:
        return False
    try:
        img = read_xcursor(f.read_bytes())
    except (OSError, struct.error):
        return False
    if img is None:
        return False
    target.write_bytes(png(*img))
    return True


def main(argv):
    cache = Path(argv[0])
    cache.mkdir(parents=True, exist_ok=True)
    for theme in argv[1:]:
        if "/" in theme or theme.startswith("."):
            continue
        folder = find_theme(theme)
        cols = []
        for kind, names in (("arrow", ARROWS), ("hand", HANDS)):
            target = cache / f"{theme}-{kind}.png"
            fresh = target.exists() and folder is not None and target.stat().st_mtime > folder.stat().st_mtime
            cols.append(str(target) if fresh or render(theme, names, target) else "-")
        print("\t".join([theme] + cols), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
