"""Draws the four small pictures that light up a spike strip on the road (policecommand/art/strip). White; the colour comes from gadgetView.lua.
Up in the picture = the way the suspect drives. Run from the main folder: python dev_tests/make_strip_light.py"""
import os
import numpy as np
from PIL import Image
OUT, N = "policecommand/art/strip", 128
os.makedirs(OUT, exist_ok=True)
u, v = np.meshgrid((np.arange(N) + 0.5) / N * 2 - 1, 1 - (np.arange(N) + 0.5) / N * 2)  # -1..1, right and up


def smooth(x): x = np.clip(x, 0, 1); return x * x * (3 - 2 * x)


def save(name, a):
    a = np.clip(a, 0, 1)
    a[0, :] = a[-1, :] = a[:, 0] = a[:, -1] = 0  # nothing on the border, or it would smear
    p = np.full((N, N, 4), 255, np.uint8); p[..., 3] = (a * 255 + 0.5).astype(np.uint8)
    Image.fromarray(p, "RGBA").save(f"{OUT}/{name}.png", optimize=True)


side = smooth((1 - abs(u)) / 0.07)                       # as wide as the strip, with a soft edge
rim = np.exp(-((1 - abs(u) - 0.07) / 0.05) ** 2)          # a little brighter along both edges
save("carpet", side * np.cos(v * np.pi / 2) ** 2 * (0.62 + 0.38 * rim))   # two of them half over each other = even
save("band", side * (0.55 * smooth((1 - abs(v)) / 0.9) + 0.75 * np.exp(-(v / 0.22) ** 2)))
save("glow", np.clip(1 - u * u - v * v, 0, 1) ** 2.2)
# a slim arrow head: the distance to its two arms
y = v - 0.55 + 1.05 * abs(u)
save("arrow", smooth((0.30 - abs(y)) / 0.10) * smooth((0.88 - abs(u)) / 0.06))
print(os.listdir(OUT))

# the oil of the suspect's own trick: a black puddle with a few splashes and a faint shimmer, 256 pixels
N = 256
rng = np.random.default_rng(11)
u, v = np.meshgrid((np.arange(N) + 0.5) / N * 2 - 1, 1 - (np.arange(N) + 0.5) / N * 2)
angle, r = np.arctan2(v, u), np.hypot(u, v)
edge = 0.62 + sum(rng.uniform(0.02, 0.07) * np.sin(k * angle + rng.uniform(0, 6.3)) for k in range(2, 9))
a = smooth((edge - r) / 0.045)
for _ in range(16):
    t, d, s = rng.uniform(0, 6.3), rng.uniform(0.62, 0.88), rng.uniform(0.015, 0.05)
    a = np.maximum(a, smooth((s - np.hypot((u - d * np.cos(t)), (v - d * np.sin(t)))) / 0.02))
a[0, :] = a[-1, :] = a[:, 0] = a[:, -1] = 0
wave = np.sin(9 * r + 2.2 * np.sin(3 * u + 1) + 2 * np.sin(4 * v)) * smooth((edge - r) / 0.3)
p = np.zeros((N, N, 4))
for c, ph in enumerate((0.0, 2.1, 4.2)): p[..., c] = 0.022 + 0.05 * np.clip(np.sin(3 * wave + ph), 0, 1) * smooth((0.55 - r) / 0.4)
p[..., :3] += (0.16 * np.exp(-(((u + 0.18) / 0.22) ** 2 + ((v - 0.22) / 0.07) ** 2)))[..., None]  # the sky in it
p[..., 3] = a * 0.96
Image.fromarray((np.clip(p, 0, 1) * 255 + 0.5).astype(np.uint8), "RGBA").save(f"{OUT}/oil.png", optimize=True)
