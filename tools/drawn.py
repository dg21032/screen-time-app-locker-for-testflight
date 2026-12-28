"""Exit 0 if a screenshot (as BMP) shows a page, 1 if it's still the empty launch screen.
With "sharp" after the file, a page that is still fading in fails too."""
import struct, sys

data = open(sys.argv[1], "rb").read()
start, = struct.unpack_from("<I", data, 10)
width, height = struct.unpack_from("<ii", data, 18)
size = struct.unpack_from("<H", data, 28)[0] // 8
row, height = (width * size + 3) // 4 * 4, abs(height)
# Not the top or bottom eighth: the clock is there even on an empty page.
if sys.argv[2:] == ["sharp"]:
    # The right edge is left out as well, because an open iPhone Duo keeps its clock there.
    seen = sorted(data[start + y * row + x * size + 1] for y in range(height // 8, height * 7 // 8) for x in range(0, width * 7 // 8))
    page = seen[len(seen) // 2]
    sys.exit(0 if sum(abs(v - page) > 110 for v in seen) > len(seen) * 0.004 else 1)
seen = [data[start + y * row + x * size + 1] for y in range(height // 8, height * 7 // 8) for x in range(0, width)]
sys.exit(0 if max(seen) - min(seen) > 40 else 1)
