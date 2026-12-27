# edges.py <width> <height> <y0> [rgb24 frames of a narrow strip on stdin, its first column read]: per frame, the first row from
# y0 down that shows the green window below the popout (checks.sh: notif_group_motion).
import sys

w = int(sys.argv[1])
h = int(sys.argv[2])
y0 = int(sys.argv[3])
data = sys.stdin.buffer.read()
size = w * h * 3
for f in range(len(data) // size):
    px = data[f * size:(f + 1) * size]
    edge = -1
    for y in range(y0, h):
        r, g, b = px[3 * w * y], px[3 * w * y + 1], px[3 * w * y + 2]
        if g > 200 and r < 80 and b < 80:
            edge = y
            break
    print(edge)
