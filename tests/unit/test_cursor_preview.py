"""parts/input/cursor_preview.py: a cursor theme's arrow as a PNG, read from its xcursor file."""
import struct
import subprocess
import sys
import tempfile
import unittest
import zlib
from pathlib import Path

REPO = Path(__file__).parents[2]
SCRIPT = REPO / "parts/input/cursor_preview.py"
sys.path.insert(0, str(REPO / "parts/input"))
import cursor_preview as C  # noqa: E402


def xcursor(sizes):
    """An xcursor file with one image per nominal size: size x size, every pixel premultiplied half red."""
    imgs, toc, pos = [], [], 16 + 12 * len(sizes)
    for s in sizes:
        body = struct.pack("<9I", 36, C.IMAGE, s, 1, s, s, 0, 0, 0) + struct.pack("<I", 0x80800000) * (s * s)
        toc.append(struct.pack("<3I", C.IMAGE, s, pos))
        imgs.append(body)
        pos += len(body)
    return b"Xcur" + struct.pack("<3I", 16, 0x10000, len(sizes)) + b"".join(toc) + b"".join(imgs)


def decode(data):
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    w, h = struct.unpack(">2I", data[16:24])
    i, idat = 8, b""
    while i < len(data):
        n, kind = struct.unpack(">I4s", data[i:i + 8])
        if kind == b"IDAT":
            idat += data[i + 8:i + 8 + n]
        i += 12 + n
    return w, h, zlib.decompress(idat)


class CursorPreview(unittest.TestCase):
    def test_nearest_size_and_straight_alpha(self):
        w, h, rgba = C.read_xcursor(xcursor([24, 48, 64]))
        self.assertEqual((w, h), (24, 24) if abs(24 - 32) < abs(48 - 32) else (48, 48))
        self.assertEqual(tuple(rgba[:4]), (255, 0, 0, 128))  # 0x80 premultiplied by alpha 0x80 is full red

    def test_not_a_cursor_file(self):
        self.assertIsNone(C.read_xcursor(b"nope"))
        self.assertIsNone(C.read_xcursor(b"Xcur" + b"\0" * 40))

    def test_png_roundtrip(self):
        w, h, raw = decode(C.png(2, 1, bytes(range(8))))
        self.assertEqual((w, h, raw), (2, 1, b"\x00" + bytes(range(8))))

    def test_theme_inherits_and_command_line(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp) / "home"
            icons = home / ".icons"
            for name, files in (("Base", {"left_ptr": xcursor([32]), "hand2": xcursor([32])}), ("Child", {}), ("Broken", {"left_ptr": b"junk"})):
                (icons / name / "cursors").mkdir(parents=True)
                for f, data in files.items():
                    (icons / name / "cursors" / f).write_bytes(data)
            (icons / "Child" / "index.theme").write_text("[Icon Theme]\nInherits=Base\n")
            cache = Path(tmp) / "cache"
            out = subprocess.run([sys.executable, str(SCRIPT), str(cache), "Child", "Broken", "Missing", "../x"], capture_output=True, text=True,
                                 env={"HOME": str(home), "XDG_DATA_HOME": str(home / "share"), "PATH": "/usr/bin"}, check=True).stdout.splitlines()
            rows = [l.split("\t") for l in out]
            self.assertEqual([r[0] for r in rows], ["Child", "Broken", "Missing"])
            self.assertTrue(rows[0][1].endswith("Child-arrow.png") and Path(rows[0][1]).is_file() and Path(rows[0][2]).is_file())
            self.assertEqual(rows[1][1:], ["-", "-"])
            self.assertEqual(rows[2][1:], ["-", "-"])


if __name__ == "__main__":
    unittest.main()
