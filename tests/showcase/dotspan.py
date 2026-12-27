# dotspan.py <width> <height> [rgb24 frames of the bar's left end on stdin]: per frame the width in
# px from the first to the last light column (the workspace dots), 0 for none (checks.sh:
# workspace_dots_slide).
import sys

w = int(sys.argv[1])
h = int(sys.argv[2])
data = sys.stdin.buffer.read()
size = w * h * 3
for f in range(len(data) // size):
    px = data[f * size:(f + 1) * size]
    cols = [x for x in range(w) if any(min(px[3 * (w * y + x)], px[3 * (w * y + x) + 1], px[3 * (w * y + x) + 2]) > 70 for y in range(h))]
    print(cols[-1] - cols[0] + 1 if cols else 0)
