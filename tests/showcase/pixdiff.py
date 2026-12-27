# pixdiff.py <a.png> <b.png>: how many pixels differ by more than 48 in a channel, and of how many
# (checks.sh: bar_size_crisp). Plain PNG through ffmpeg, no Pillow.
import subprocess
import sys


def rgb(path):
    probe = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "csv=p=0", path], capture_output=True, text=True, check=True).stdout.strip().split(",")
    raw = subprocess.run(["ffmpeg", "-loglevel", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], capture_output=True, check=True).stdout
    return int(probe[0]), int(probe[1]), raw


wa, ha, a = rgb(sys.argv[1])
wb, hb, b = rgb(sys.argv[2])
if (wa, ha) != (wb, hb):
    print(f"size {wa}x{ha} {wb}x{hb}")
    sys.exit(0)
diff = sum(1 for i in range(0, len(a), 3) if max(abs(a[i] - b[i]), abs(a[i + 1] - b[i + 1]), abs(a[i + 2] - b[i + 2])) > 48)
print(f"{diff} {wa * ha}")
