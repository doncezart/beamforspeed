"""Draws dev_tests/picture.txt (one frame of the thinking windows, written by mock_game.lua) to a PNG."""
import sys
from PIL import Image, ImageDraw, ImageFont
F = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 13)
wins = {}
for l in open("dev_tests/picture.txt", encoding="utf-8").read().split("\n"):
    p = l.split("\t"); wins.setdefault(p[0], []).append(p[1:])
S = 2; F = ImageFont.truetype("C:/Windows/Fonts/segoeui.ttf", 13 * S)
ims = []
for name, ops in wins.items():
    w = 430 if "police" in name else 400
    im = Image.new("RGB", (w * S, 960 * S), (24, 27, 31)); d = ImageDraw.Draw(im, "RGBA")
    d.rectangle([0, 0, w * S, 22 * S], fill=(45, 60, 85)); d.text((8 * S, 2 * S), name, font=F, fill="white")
    col = lambda c: tuple(int(float(v) * 255) for v in c.split(","))
    keep = None
    for o in ops:
        k = o[0]
        n = lambda a, b: [float(v) * S for v in o[a:b]]
        if k == "clip": keep = (im, d, [int(v) for v in n(1, 5)]); im2 = im.copy(); im = im2; d = ImageDraw.Draw(im, "RGBA")
        elif k == "unclip": part = im.crop(keep[2]); im, d = keep[0], keep[1]; im.paste(part, keep[2][:2])
        elif k == "rect":
            x1, y1, x2, y2 = n(1, 5); d.rectangle([min(x1, x2), min(y1, y2), max(x1, x2), max(y1, y2)], fill=col(o[5]))
        elif k == "box": d.rectangle(n(1, 5), outline=col(o[5]), width=S)
        elif k == "line": d.line(n(1, 5), fill=col(o[5]), width=max(1, int(float(o[6]) * S)))
        elif k == "text": d.text(n(1, 3), o[4], font=F, fill=col(o[3]))
        elif k == "dot": x, y, r = n(1, 4); d.ellipse([x - r, y - r, x + r, y + r], fill=col(o[4]))
        elif k == "quad": d.polygon(n(1, 9), fill=col(o[9]))
    ims.append(im)
out = Image.new("RGB", (sum(i.width for i in ims) + 20 * S, 960 * S), (90, 100, 110)); x = 0
for i in ims: out.paste(i, (x, 0)); x += i.width + 20 * S
out.save(sys.argv[1])
