"""Builds what a robbery shows in the world: the bag of money and the light round the place to stand, as COLLADA files, their materials, and the
picture on the ground. Everything is made here from numbers. Run from the work folder: python dev_tests/make_cash.py [picture.png]

Both shapes only add light (like the flame, see make_flame.py). They are white: lua/ge/extensions/beamforspeed/cashview.lua gives the colour.
bag: stands on the origin, 1 high along +Z. zone: an open ring of light, radius 1, height 1, brightest at the ground."""
import json, math, sys, uuid
import numpy as np
from PIL import Image
sys.path.insert(0, 'dev_tests')
from make_flame import Mesh, write_dae, ease

OUT, WEB = 'policecommand/art/beamforspeed/', '/art/beamforspeed/'
STRIP = 'policecommand/art/strip/'

# height, radius: a full sack, tied at the neck
SACK = [(0, 0), (.01, .20), (.04, .29), (.11, .355), (.22, .385), (.34, .375), (.46, .33), (.57, .255), (.66, .165), (.705, .115), (.75, .13), (.82, .185), (.90, .225), (.905, .19), (.84, .10), (.80, 0)]
def radius(z, rows=SACK[:13]):
    for (a, ra), (b, rb) in zip(rows, rows[1:]):
        if a <= z <= b: return ra + (rb - ra) * (z - a) / (b - a)
    return rows[-1][1]

def lathe(m, rows, light, around=20, folds=.04):
    first = len(m.p)
    for i, (z, r) in enumerate(rows):
        for k in range(around + 1):
            w = 2 * math.pi * k / around
            q = r * (1 + folds * math.cos(5 * w) * ease(.45, .8, z)) # the cloth is gathered at the neck
            m.p.append((q * math.cos(w), q * math.sin(w), z)); m.n.append((math.cos(w), math.sin(w), 0)); m.uv.append((k / around, z)); m.c.append((light, light, light, 1))
    for i in range(len(rows) - 1):
        for k in range(around):
            a = first + i * (around + 1) + k; b = a + around + 1
            m.f += [(a, a + 1, b), (a + 1, b + 1, b)]

def ring(m, z, thick, light, out=1.012): # a bright line round it
    lathe(m, [(z - thick / 2, radius(z - thick / 2) * out), (z + thick / 2, radius(z + thick / 2) * out)], light)

def line(m, points, wide, light): # a flat line over the belly. points: (x to the side, z). Only on the side towards -Y: seen through the bag a second one would make it unreadable
    for face in (-1,):
        for (x0, z0), (x1, z1) in zip(points, points[1:]):
            dx, dz = x1 - x0, z1 - z0; n = math.hypot(dx, dz) or 1; ox, oz = -dz / n * wide / 2, dx / n * wide / 2; first = len(m.p)
            for x, z in ((x0 + ox, z0 + oz), (x0 - ox, z0 - oz), (x1 + ox, z1 + oz), (x1 - ox, z1 - oz)):
                r = radius(z) * 1.03; y = math.sqrt(max(0, r * r - x * x))
                m.p.append((x * face * -1, y * face, z)); m.n.append((0, face, 0)); m.uv.append((.5, z)); m.c.append((light, light, light, 1))
            m.f += [(first, first + 1, first + 2), (first + 1, first + 3, first + 2)]

def bag():
    m = Mesh()
    lathe(m, SACK, .16)
    lathe(m, [(z * .94 + .02, r * .8) for z, r in SACK[:12]], .07) # something inside
    for z in (.05, .22, .40, .57): ring(m, z, .014, .34)
    ring(m, .705, .05, .85, 1.12)                       # the cord
    ring(m, .895, .02, .6, 1.02)                        # the hem
    for k in range(5): # seams from the ground to the neck
        w = 2 * math.pi * (k + .5) / 5; first = len(m.p); rows = SACK[1:11]
        for z, r in rows:
            for side in (-1, 1):
                q = w + side * .008 / max(r, .05); m.p.append((r * 1.012 * math.cos(q), r * 1.012 * math.sin(q), z)); m.n.append((math.cos(w), math.sin(w), 0)); m.uv.append((.5, z)); m.c.append((.30, .30, .30, 1))
        for i in range(len(rows) - 1): a = first + 2 * i; m.f += [(a, a + 1, a + 2), (a + 1, a + 3, a + 2)]
    s = [(.10 * math.cos(t), .385 + .062 * math.sin(t)) for t in np.linspace(.4, math.pi * 1.5, 12)] + [(.10 * math.cos(t), .261 + .062 * math.sin(t)) for t in np.linspace(math.pi / 2, -math.pi + .4, 12)][1:]
    line(m, s, .036, 1.0); line(m, [(0, .17), (0, .476)], .020, .8)
    return m

def zone(around=72):
    m = Mesh(); fade = lambda z: (1 - z) ** 1.7
    rows = [(-.22, .0), (0, .75), (.035, .75), (.05, .34)] + [(z, .30 * fade(z)) for z in (.12, .22, .34, .48, .64, .82, 1)]
    for i, (z, light) in enumerate(rows):
        for k in range(around + 1):
            w = 2 * math.pi * k / around
            m.p.append((math.cos(w), math.sin(w), z)); m.n.append((math.cos(w), math.sin(w), 0)); m.uv.append((k / around * 6, z)); m.c.append((light, light, light, 1))
    for i in range(len(rows) - 1):
        for k in range(around):
            a = i * (around + 1) + k; b = a + around + 1; m.f += [(a, a + 1, b), (a + 1, b + 1, b)]
    return m

def scan(size=128): # fine lines that wander, the way a hologram is drawn. Repeats without a seam
    y = np.arange(size) / size
    v = .74 + .16 * np.sign(np.sin(2 * np.pi * y * 16)) + .10 * np.cos(2 * np.pi * y)
    return np.repeat(np.clip(v, .1, 1)[:, None], size, 1)

def ground(size=512): # white, how much of it is in the alpha. The edge of the picture is 1.08 times the radius
    q = (np.arange(size) + .5) / size * 2 - 1; x, y = np.meshgrid(q, q); r = np.hypot(x, y) * 1.08; w = np.arctan2(y, x)
    band = lambda at, wide: np.exp(-((r - at) / wide) ** 4)
    a = .95 * band(.975, .022) + .45 * band(.90, .008) + .22 * np.clip((r - .35) / .6, 0, 1) ** 2 * (r < .97)
    ticks = (np.cos(w * 24) > .82) * band(.855, .018); a = a + .55 * ticks
    for k in range(4): # four corners pointing at the middle
        c = math.pi / 4 + k * math.pi / 2; u, v = x * math.cos(c) + y * math.sin(c), -x * math.sin(c) + y * math.cos(c)
        a = a + .75 * ((np.abs(np.abs(v) * .9 - (u - .52)) < .022) & (np.abs(v) < .10))
    return Image.fromarray(np.dstack([np.full((size, size, 3), 255, 'uint8'), (np.clip(a, 0, 1) * 255).astype('uint8')]))

def materials(path):
    out = {}
    for part, nits, speed in (('bag', 2.6, .25), ('zone', 1.6, .18)):
        name = 'beamforspeed_' + part
        stage = {'baseColorFactor': [0, 0, 0, 1], 'roughnessFactor': 1, 'metallicFactor': 0, 'opacityMap': WEB + 'scan.data.png', 'opacityFactor': 1, 'emissive': True, 'emissiveFactor': [1, 1, 1],
                 'emissiveIntensityNits': nits, 'emissiveIgnoreExposure': True, 'vertColor': True, 'vertColorEmissive': True, 'instanceEmissive': True, 'instanceOpacity': True, 'animFlags': 1, 'scrollDir': [0, 1], 'scrollSpeed': speed}
        out[name] = {'name': name, 'mapTo': name, 'class': 'Material', 'persistentId': str(uuid.uuid5(uuid.NAMESPACE_DNS, name)), 'Stages': [stage, {}, {}, {}],
                     'translucent': True, 'translucentBlendOp': 'AddAlpha', 'translucentZWrite': False, 'doubleSided': True, 'castShadows': False, 'version': 1.5}
    json.dump(out, open(path, 'w', newline='\n'), indent=2)

def picture(path, shapes): # adds the light up, as the graphics card will
    W, H, tex, shots = 420, 420, scan(), []
    for m, scale, color, nits, turn, tilt in shapes:
        img = np.zeros((H, W, 3)) + .05; a, b = math.radians(turn), math.radians(tilt); P, C, T = np.array(m.p), np.array(m.c)[:, 0], np.array(m.uv)
        X = W / 2 + (P[:, 0] * math.cos(a) + P[:, 1] * math.sin(a)) * scale
        deep = -P[:, 0] * math.sin(a) + P[:, 1] * math.cos(a); Y = H * .78 - (P[:, 2] * math.cos(b) + deep * math.sin(b)) * scale
        for tri in m.f:
            t = list(tri); x, y = X[t], Y[t]; x0, x1, y0, y1 = max(0, int(x.min())), min(W - 1, int(x.max()) + 1), max(0, int(y.min())), min(H - 1, int(y.max()) + 1)
            det = (y[1] - y[2]) * (x[0] - x[2]) + (x[2] - x[1]) * (y[0] - y[2])
            if abs(det) < 1e-9 or x1 < x0 or y1 < y0: continue
            gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + .5, np.arange(y0, y1 + 1) + .5)
            u = ((y[1] - y[2]) * (gx - x[2]) + (x[2] - x[1]) * (gy - y[2])) / det; v = ((y[2] - y[0]) * (gx - x[2]) + (x[0] - x[2]) * (gy - y[2])) / det; w = 1 - u - v
            hit = (u >= 0) & (v >= 0) & (w >= 0)
            if hit.any(): k = np.stack((u, v, w), -1); img[y0:y1 + 1, x0:x1 + 1] += ((k @ C[t]) * tex[((k @ T[t][:, 1]) * 128).astype(int) % 128, 0] * hit * nits)[..., None] * np.array(color)
        shots.append(img)
    img = np.concatenate(shots, 1); Image.fromarray(((img / (1 + img * .6)).clip(0, 1) ** (1 / 2.2) * 255).astype('uint8')).save(path)

if __name__ == '__main__':
    parts = {'bag': bag(), 'zone': zone()}
    for name, m in parts.items():
        c = np.array(m.c); assert 0 <= c.min() and c.max() <= 1 and np.isfinite(np.array(m.p)).all(), name
        write_dae(m, name, OUT + name + '.dae'); print(name, len(m.f), 'triangles')
    Image.fromarray((scan() * 255).astype('uint8')).save(OUT + 'scan.data.png'); ground().save(STRIP + 'cash_zone.png'); materials(OUT + 'cash.materials.json')
    if len(sys.argv) > 1:
        green, blue = (.40, 1, .62), (.42, .78, 1)
        picture(sys.argv[1], [(parts['bag'], 330, green, 2.6, 0, 8), (parts['bag'], 330, green, 2.6, 50, 15), (parts['zone'], 180, blue, 1.6, 0, 22)])
        g = Image.new('RGBA', (512, 512), (60, 62, 66, 255)); g.alpha_composite(ground()); g.convert('RGB').save(sys.argv[1].replace('.png', '_ground.png'))
