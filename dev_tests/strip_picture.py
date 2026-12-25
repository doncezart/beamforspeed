"""A mock-up of the light on a spike strip: what gadgetView.lua really hands to the game, laid on a made-up road the way the game's shader does it.
The colours of the real game depend on its light and exposure. Run from the main folder: python dev_tests/strip_picture.py <folder> [length of the strip]"""
import os, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw
out, length = sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "3.9"
os.makedirs(out, exist_ok=True)
W, H, AWAY = 960, 540, [110, 60, 28]
TEX = {}


def tex(name):
    if name not in TEX: TEX[name] = np.asarray(Image.open("policecommand/" + name).convert("RGBA"), float) / 255
    return TEX[name]


def lay(rgb, X, Y, ok, d):  # rgb, linear
    name, x, y, z, fx, fy, w, l, r, g, b, a = d[0], *map(float, d[1:])
    rx, ry = X - x, Y - y
    u, v = (rx * fy - ry * fx) / w + 0.5, 0.5 - (rx * fx + ry * fy) / l
    hit = ok & (u > 0) & (u < 1) & (v > 0) & (v < 1)
    t = tex(name); n = t.shape[0]
    A = np.zeros(X.shape); A[hit] = t[(v[hit] * n).astype(int), (u[hit] * n).astype(int), 3] * a
    return rgb * (1 - A[..., None]) + np.array([r, g, b]) * A[..., None]


def road(X, Y, night):
    rng = np.random.default_rng(1).random((512, 512))
    grain = rng[(Y * 9).astype(int) % 512, (X * 9).astype(int) % 512] * 0.5 + 0.5 * rng[(Y * 2).astype(int) % 512, (X * 2).astype(int) % 512]
    c = np.where((abs(X) < 5.7)[..., None], np.array([.17, .17, .175]), np.array([.13, .16, .07])) * (0.85 + 0.3 * grain[..., None])
    line = (abs(abs(X) - 5.35) < 0.08) | ((abs(X) < 0.07) & (Y % 9 < 4)); c[line] = .62
    return c


def show(rgb, X, Y, away, night):
    if night: # the headlights and a little sky
        f = Y + away
        beam = np.exp(-(X - 1.6) ** 2 / (2 * (1.5 + np.clip(f, 0, 200) * .11) ** 2)) * np.clip(1.5 - f / 70, 0.02, 1.3) * (f > 0)
        return rgb * (0.035 + 0.75 * beam[..., None])
    return rgb * 1.05


def tone(c): return (np.clip(c, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)


def draw(X, Y, ok, items, away, night, sky):
    c = show(road(X, Y, night), X, Y, away, night)
    strip = ok & (abs(Y) < 0.13) & (X > 5.8 - float(length)) & (X < 5.8); c[strip] = [.02, .02, .02] if not night else [.012, .012, .012]
    for d in items: c = lay(c, X, Y, ok, d)
    c[~ok] = sky[~ok]
    return Image.fromarray(tone(c))


def camera(away): # behind and above a car that is that far from the strip
    sx, sy = np.meshgrid((np.arange(W) + .5 - W / 2) / (H / 2), (H / 2 - np.arange(H) - .5) / (H / 2))
    t = np.tan(np.radians(60 / 2)); pitch = np.radians(-7)
    dx, dy, dz = sx * t, np.cos(pitch) - sy * t * np.sin(pitch), np.sin(pitch) + sy * t * np.cos(pitch)
    k = 2.7 / np.maximum(-dz, 1e-4)
    ok = (dz < -0.004)
    return 1.6 + dx * k, -away - 5.5 + dy * k, ok, dz


sheet = Image.new("RGB", (W * 2 + 30, (H + 10) * len(AWAY) + 10 + 420), (14, 16, 20))
for col, mode in enumerate(["day", "night"]):
    lines = subprocess.run([sys.executable, "dev_tests/run_lua.py", "dev_tests/strip_picture.lua", mode, length, *map(str, AWAY), "20"], capture_output=True, text=True)
    if "LOG" in lines.stdout or lines.returncode: sys.exit(lines.stdout + lines.stderr)
    items = {}
    for l in lines.stdout.splitlines():
        if l.startswith("D "): p = l.split(); items.setdefault(float(p[1]), []).append(p[2:])
    night = mode == "night"
    for row, away in enumerate(AWAY):
        X, Y, ok, dz = camera(away)
        s = np.clip(dz * 2.2, 0, 1)[..., None]
        sky = (np.array([.55, .66, .74]) * (1 - s) + np.array([.16, .33, .62]) * s) if not night else np.array([.012, .017, .028]) * (1.4 - s)
        im = draw(np.where(ok, X, 0), np.where(ok, Y, 0), ok, items[away], away, night, sky)
        q = ImageDraw.Draw(im); cx, cy, w = W / 2, 398, 118 # the car
        q.polygon([(cx - w * .5, cy + 40), (cx - w * .5, cy - 8), (cx - w * .36, cy - 20), (cx - w * .28, cy - 48), (cx + w * .28, cy - 48), (cx + w * .36, cy - 20), (cx + w * .5, cy - 8), (cx + w * .5, cy + 40)], fill=(150, 156, 162) if not night else (34, 37, 42))
        q.rectangle((cx - w * .46, cy - 4, cx - w * .24, cy + 6), fill=(255, 60, 40)); q.rectangle((cx + w * .24, cy - 4, cx + w * .46, cy + 6), fill=(255, 60, 40))
        q.text((12, 10), f"{away} m before it, {mode}", fill=(255, 255, 255))
        sheet.paste(im, (10 + col * (W + 10), 10 + row * (H + 10)))
    # from above, the driver comes from the left
    a, b = np.meshgrid((np.arange(W) + .5) / W * 42 - 34, (np.arange(410) + .5) / 410 * 17.9 - 8.95)
    sheet.paste(draw(b, a, np.ones(a.shape, bool), items[20.0], 20, night, np.zeros(a.shape + (3,))), (10 + col * (W + 10), 10 + len(AWAY) * (H + 10)))
name = os.path.join(out, f"spike_strip_{length}m.png"); sheet.save(name); print(os.path.abspath(name))
