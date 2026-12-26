# Draws the ways that flow_sim.lua wrote (OUT=...), next to each other: python dev_tests/flow_picture.py x y half out.png a.txt [b.txt]
import sys
from PIL import Image, ImageDraw
x0, y0, h = map(float, sys.argv[1:4]); files = sys.argv[5:]; N = 900
im = Image.new('RGB', (N * len(files), N), (24, 26, 30)); dr = ImageDraw.Draw(im)
for i, f in enumerate(files):
    last = {}
    for l in open(f):
        n, x, y, hx, hy, v = l.split(); x, y = float(x), float(y)
        p = (i * N + (x - x0 + h) / (2 * h) * N, (y0 + h - y) / (2 * h) * N)
        q = last.get(n); last[n] = p
        if q and abs(q[0] - p[0]) + abs(q[1] - p[1]) < N * 6 / h and i * N < p[0] < (i + 1) * N and i * N < q[0] < (i + 1) * N:
            a = float(v) / 14; dr.line([q, p], fill=(int(255 * (1 - min(1, a))), int(120 + 120 * min(1, a)), 90), width=1)
im.save(sys.argv[4])
