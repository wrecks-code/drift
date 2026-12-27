"""The file manager's thumbnails of the demo photos (tests/showcase/make.sh), made ahead: Nautilus's
own thumbnailer runs in a sandbox the nested session does not give it. Freedesktop thumbnail spec:
~/.cache/thumbnails/<size>/<md5 of the URI>.png, its URI and mtime in tEXt chunks."""

import hashlib
import os
import struct
import subprocess
import sys
import urllib.parse
import zlib


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)


def main(folder, cache):
    for name in sorted(os.listdir(folder)):
        path = os.path.join(folder, name)
        uri = "file://" + urllib.parse.quote(path)
        digest = hashlib.md5(uri.encode()).hexdigest()
        text = chunk(b"tEXt", b"Thumb::URI\0" + uri.encode()) + chunk(b"tEXt", b"Thumb::MTime\0" + str(int(os.stat(path).st_mtime)).encode())
        for size, px in (("large", 256), ("x-large", 512)):
            png = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-i", path, "-vf", f"scale='if(gt(iw,ih),{px},-2)':'if(gt(iw,ih),-2,{px})'",
                                  "-f", "image2pipe", "-c:v", "png", "-"], check=True, capture_output=True).stdout
            end = 8 + 25  # signature, IHDR
            os.makedirs(os.path.join(cache, size), exist_ok=True)
            with open(os.path.join(cache, size, digest + ".png"), "wb") as out:
                out.write(png[:end] + text + png[end:])


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
