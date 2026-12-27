# contrast.py <width> <height> <x0> <y0> <x1> <y1> [one rgb24 frame on stdin]: the WCAG contrast of the
# text in that box against what is behind it (checks.sh: lock_contrast). The text is the box's
# brightest pixel, the background its median one (most of a line's box is background). Prints the
# ratio with one decimal, and the two grey values.
import sys

w, h, x0, y0, x1, y1 = (int(a) for a in sys.argv[1:7])
px = sys.stdin.buffer.read()


def lum(r, g, b):
    def c(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * c(r) + 0.7152 * c(g) + 0.0722 * c(b)


vals = []
for y in range(max(0, y0), min(h, y1)):
    for x in range(max(0, x0), min(w, x1)):
        i = 3 * (w * y + x)
        vals.append((lum(px[i], px[i + 1], px[i + 2]), px[i]))
if not vals:
    print("0 0 0")
    sys.exit(1)
vals.sort()
text, back = vals[-1], vals[len(vals) // 2]
print(f"{(text[0] + 0.05) / (back[0] + 0.05):.1f} {text[1]} {back[1]}")
