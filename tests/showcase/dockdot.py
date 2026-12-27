# dockdot.py <width> <height> <dot_y> [rgb24 frames of the dock's strip on stdin]: per frame "icon/dot",
# the pixels of the leaving app's icon (the generic one, a blue gear since the icon theme changed)
# between the window above the dock and dot_y, and of its light dot from dot_y down
# (checks.sh: dock_item_leaves).
# dockdot.py find <width> <height> [one rgb24 frame of the row the dots are in]: the x of the dot's
# middle, nothing without one.
import sys


def light(r, g, b):
    return r > 70 and abs(r - g) < 25 and abs(g - b) < 25


if sys.argv[1] == "find":
    w, h = int(sys.argv[2]), int(sys.argv[3])
    px = sys.stdin.buffer.read()
    xs = sorted(x for y in range(h) for x in range(w) if light(*px[3 * (w * y + x):3 * (w * y + x) + 3]))
    if xs:
        print(xs[len(xs) // 2])
    sys.exit()

w = int(sys.argv[1])
h = int(sys.argv[2])
dot_y = int(sys.argv[3])
data = sys.stdin.buffer.read()
size = w * h * 3
for f in range(len(data) // size):
    px = data[f * size:(f + 1) * size]
    icon = dot = 0
    for y in range(h):
        row = 3 * w * y
        for x in range(w):
            r, g, b = px[row + 3 * x], px[row + 3 * x + 1], px[row + 3 * x + 2]
            if y < dot_y:
                # The gear's blue, below the window's lower edge (the strip starts above the dock); not
                # the grey and white of the icons that slide in when it is gone.
                if y >= 40 and b > 150 and b > r + 80:
                    icon += 1
            elif light(r, g, b):
                dot += 1
    print(f"{icon}/{dot}")
