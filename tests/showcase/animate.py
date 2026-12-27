#!/usr/bin/python3
"""animate.py <recording> <mask.png> <out.webp> <quality>: a recording as an animated WebP, 30 frames a
second, or a PNG as a still one; the mask's corners are see-through.

ffmpeg's and libwebp's own animation encoders keep blocks of the frame before that are only nearly the
same, which leaves patches behind after movement. Here a frame is the rectangle that changed in the
lossless recording, complete; everything outside it is exactly what was there."""
import os
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

from PIL import Image, ImageChops

FRAME = 1000 / 30


def frames(src, size):
    ff = subprocess.Popen(["ffmpeg", "-nostdin", "-loglevel", "error", "-i", src, "-vf",
                           f"fps=30,scale={size[0]}:{size[1]}:flags=lanczos", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                          stdout=subprocess.PIPE)
    n = size[0] * size[1] * 3
    while len(raw := ff.stdout.read(n)) == n:
        yield Image.frombytes("RGB", size, raw)
    if ff.wait():
        sys.exit(f"ffmpeg failed on {src}")


def main(src, mask, out, quality):
    mask = Image.open(mask).convert("L")
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(6) as pool:
        def save(path, img, box):
            img = img.crop(box)
            img.putalpha(mask.crop(box))
            img.save(path, "WEBP", quality=quality, method=6, use_sharp_yuv=True)

        if src.endswith(".png"):
            save(out, Image.open(src).convert("RGB").resize(mask.size, Image.LANCZOS), (0, 0, *mask.size))
            return
        parts, jobs, first, last, count = [], [], None, None, 0
        for i, img in enumerate(frames(src, mask.size)):
            count, first = i + 1, first or img
            box = ImageChops.difference(img, last).getbbox() if last else (0, 0, *img.size)
            if not box:
                continue
            last = img
            box = (box[0] & ~1, box[1] & ~1, box[2], box[3])  # WebP places frames on even pixels
            path = os.path.join(tmp, f"{i}.webp")
            jobs.append(pool.submit(save, path, img, box))
            parts.append((i, path, box))
        if ImageChops.difference(first, last).getbbox():
            print(f"showcase: WARN {os.path.basename(out)} does not end as it began: the loop jumps")
        for job in jobs:
            job.result()
        args = []
        for (i, path, box), end in zip(parts, [p[0] for p in parts[1:]] + [count]):
            args += ["-frame", path, f"+{round(end * FRAME) - round(i * FRAME)}+{box[0]}+{box[1]}+0-b"]
        subprocess.run(["webpmux", *args, "-loop", "0", "-o", out], check=True, stderr=subprocess.DEVNULL)


main(sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]))
