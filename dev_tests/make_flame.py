"""Builds the nitrous flame: outer flame, core with shock diamonds and the orange pop as COLLADA files, a streak picture, materials.
Everything is made here from numbers, nothing is copied from anywhere. Run from the work folder: python dev_tests/make_flame.py [picture.png]

How it gets its volume: each part is a set of closed skins inside each other, like an onion, and each skin only adds a little light. A ray through
the middle passes all of them and one at the rim passes few, so it is bright inside and soft outside from every side, also from straight behind.
Axes: the pipe ends at the origin and the flame leaves along +Y. Length and radius are 1: lua/ge/extensions/beamforspeed/glow.lua gives the real size."""
import json, math, sys, uuid
import numpy as np
from PIL import Image

OUT, WEB = 'policecommand/art/beamforspeed/', '/art/beamforspeed/'
AROUND = 18
ease = lambda a, b, x: (lambda k: k * k * (3 - 2 * k))(min(1, max(0, (x - a) / (b - a))))
mix = lambda a, b, k: tuple(p + (q - p) * k for p, q in zip(a, b))

class Mesh:
    def __init__(s): s.p, s.n, s.uv, s.c, s.f = [], [], [], [], []
    def skin(s, rings, light, streaks=2.0):
        """rings: [(y, radius)], light(y): what this skin adds, r g b. Both ends are closed because the radius is 0 there"""
        first, top = len(s.p), len(rings)
        for i, (y, r) in enumerate(rings):
            a, b = rings[max(0, i - 1)], rings[min(top - 1, i + 1)]
            dy, dr = b[0] - a[0], b[1] - a[1]
            long = math.hypot(dy, dr) or 1
            for k in range(AROUND + 1):
                w = 2 * math.pi * k / AROUND
                s.p.append((r * math.cos(w), y, r * math.sin(w)))
                s.n.append((dy / long * math.cos(w), -dr / long, dy / long * math.sin(w)))
                s.uv.append((k / AROUND * 2, y * streaks)); s.c.append((*light(y), 1))
        for i in range(top - 1):
            for k in range(AROUND):
                a = first + i * (AROUND + 1) + k; b = a + AROUND + 1
                s.f += [(a, b, a + 1), (a + 1, b, b + 1)]

def weights(count, soft=2.7):  # how much light each skin adds, so that together they fall off like a soft bell from the middle to the rim
    bell = lambda x: (1 - x * x) ** soft      # flat at the rim: no edge to be seen there
    edge = [(i + 1) / count for i in range(count)]
    return [(e, bell(e - 1 / count) - bell(e)) for e in edge]

ROWS = [0, .015, .04, .08, .13, .2, .28, .37, .47, .57, .67, .76, .84, .91, .96, 1]

def outer():
    m = Mesh()
    wide = lambda y: (0.50 + 0.50 * ease(0, .22, y)) * (1 - .82 * ease(.15, 1.1, y)) # leaves the pipe narrow, swells, and gets thin
    def color(y): return mix(mix((.05, .22, 1), (.07, .11, 1), ease(0, .35, y)), (.26, .05, .9), ease(.3, .95, y))
    fade = lambda y: (.55 + .45 * ease(0, .1, y)) * (1 - ease(.05, 1, y)) ** 1.4
    for e, w in weights(9):
        end = 1 - .35 * (e - 1 / 9)              # the outer skins are a little shorter, so the tip is soft too
        rows = [(y * end, 0 if y in (0, 1) else e * wide(y)) for y in ROWS]
        m.skin(rows, lambda y: tuple(c * w * 3 * fade(y / end) for c in color(y / end)), 1.6)
    return m

def core():
    m = Mesh()
    wide = lambda y: (0.62 + 0.38 * ease(0, .1, y)) * (1 - .9 * ease(.1, 1.02, y))
    color = lambda y: mix((.42, .72, 1), (.05, .22, 1), ease(.0, .7, y))
    fade = lambda y: (1 - ease(.05, 1, y)) ** 1.1
    for e, w in weights(6):
        m.skin([(y, 0 if y in (0, 1) else e * wide(y) * .8) for y in ROWS], lambda y: tuple(c * w * 1.1 * fade(y) for c in color(y)), 1.2)
    # shock diamonds: bright knots where the gas is squeezed, closer and weaker towards the tip
    at, step = .10, .185
    for i in range(5):
        half, r, power = step * .5, .62 * (1 - .13 * i), .80 ** i
        for e, w in weights(5):
            rows = [(at + half * e * k, 0 if abs(k) == 1 else e * r * (1 - abs(k)) ** 1.15) for k in (-1, -.72, -.45, -.2, 0, .2, .45, .72, 1)]
            m.skin(rows, lambda y: tuple(c * w * 2 * power for c in (.80, .86, 1)), .3)
        at += step; step *= .90
    return m

def pop():
    m = Mesh()
    wide = lambda y: math.sin(math.pi * min(1, y ** .75)) ** .8 if 0 < y < 1 else 0
    color = lambda y: mix((1, .42, .10), (1, .13, .01), ease(.0, .7, y))
    for e, w in weights(8, 3.6):
        a, b = .5 - .5 * e, .5 + .5 * e
        m.skin([(max(0, a - .12) + y * (b - max(0, a - .12)), e * wide(y)) for y in ROWS], lambda y: tuple(c * w * 1.9 * (1 - .6 * ease(.3, 1, y)) for c in color(y)), .8)
    return m

def write_dae(m, name, path):
    src = lambda part, rows, axes: (f'<source id="{name}-{part}"><float_array id="{name}-{part}-array" count="{len(rows) * len(axes)}">' + ' '.join('%.5g' % v for r in rows for v in r) + '</float_array>'
        f'<technique_common><accessor source="#{name}-{part}-array" count="{len(rows)}" stride="{len(axes)}">' + ''.join(f'<param name="{a}" type="float"/>' for a in axes) + '</accessor></technique_common></source>')
    mat = 'beamforspeed_' + name
    x = ['<?xml version="1.0" encoding="utf-8"?>', '<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">',
         '<asset><contributor><authoring_tool>make_flame.py</authoring_tool></contributor><created>2026-12-23T00:00:00</created><modified>2026-12-23T00:00:00</modified><unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>',
         f'<library_effects><effect id="{mat}-effect"><profile_COMMON><technique sid="common"><lambert><diffuse><color>0 0 0 1</color></diffuse></lambert></technique></profile_COMMON></effect></library_effects>',
         f'<library_materials><material id="{mat}-material" name="{mat}"><instance_effect url="#{mat}-effect"/></material></library_materials>',
         f'<library_geometries><geometry id="{name}-mesh" name="{name}"><mesh>', src('positions', m.p, 'XYZ'), src('normals', m.n, 'XYZ'), src('uv', m.uv, 'ST'), src('colors', m.c, 'RGBA'),
         f'<vertices id="{name}-vertices"><input semantic="POSITION" source="#{name}-positions"/></vertices>',
         f'<triangles material="{mat}-material" count="{len(m.f)}"><input semantic="VERTEX" source="#{name}-vertices" offset="0"/><input semantic="NORMAL" source="#{name}-normals" offset="0"/>'
         f'<input semantic="TEXCOORD" source="#{name}-uv" offset="0" set="0"/><input semantic="COLOR" source="#{name}-colors" offset="0"/><p>' + ' '.join('%d %d %d' % f for f in m.f) + '</p></triangles>',
         '</mesh></geometry></library_geometries><library_visual_scenes><visual_scene id="Scene" name="Scene"><node id="base00" name="base00" type="NODE"><node id="start01" name="start01" type="NODE">',
         # the number at the end is the size in pixels below which the game stops drawing it
         f'<node id="{name}_a2" name="{name}_a2" type="NODE"><instance_geometry url="#{name}-mesh"><bind_material><technique_common><instance_material symbol="{mat}-material" target="#{mat}-material"/></technique_common></bind_material></instance_geometry></node>',
         '</node></node></visual_scene></library_visual_scenes><scene><instance_visual_scene url="#Scene"/></scene></COLLADA>']
    open(path, 'w', encoding='utf-8', newline='\n').write('\n'.join(x))

BRIGHT = {'flame': 1.7, 'core': 3.6, 'pop': 3.5}  # against the picture on the screen, not against the sun: see emissiveIgnoreExposure
SCROLL = {'flame': 3.2, 'core': 4.5, 'pop': 1.5}

def write_materials(path):
    out = {}
    for part, nits in BRIGHT.items():
        name = 'beamforspeed_' + part
        stage = {'baseColorFactor': [0, 0, 0, 1], 'roughnessFactor': 1, 'metallicFactor': 0, 'opacityMap': WEB + 'streaks.data.png', 'opacityFactor': 1,
                 'emissive': True, 'emissiveFactor': [1, 1, 1], 'emissiveIntensityNits': nits, 'emissiveIgnoreExposure': True, 'vertColor': True, 'vertColorEmissive': True,
                 'instanceEmissive': True, 'instanceOpacity': True, 'animFlags': 1, 'scrollDir': [0, 1], 'scrollSpeed': SCROLL[part]}
        out[name] = {'name': name, 'mapTo': name, 'class': 'Material', 'persistentId': str(uuid.uuid5(uuid.NAMESPACE_DNS, name)), 'Stages': [stage, {}, {}, {}],
                     'translucent': True, 'translucentBlendOp': 'AddAlpha', 'translucentZWrite': False, 'doubleSided': True, 'castShadows': False, 'version': 1.5}
    json.dump(out, open(path, 'w', newline='\n'), indent=2)

def streaks(size=256):  # long soft streaks along the flame. It repeats in both directions without a seam
    rng = np.random.default_rng(3); f = np.fft.fftfreq(size) * size
    layer = lambda along, across: np.fft.ifft2(np.fft.fft2(rng.standard_normal((size, size))) * np.exp(-(f[:, None] / along) ** 2 - (f[None] / across) ** 2)).real
    a, b = layer(4, 11), layer(12, 22)
    y = a / a.std() + .5 * b / b.std()
    return np.clip(.66 + .20 * y, .15, 1)

def picture(meshes, path):
    """adds the light of all skins up, the way the graphics card will: from the side, at an angle, and from the camera behind the car"""
    tex, shots = streaks(), []
    W, H = 620, 230
    for turn, tilt in ((90, 0), (35, 12), (8, 10)):
        img = np.zeros((H, W, 3)); a, b = math.radians(turn), math.radians(tilt)
        for m, (r, long), nits in meshes:
            P = np.array(m.p) * (r, long, r); C = np.array(m.c)[:, :3] * nits; T = np.array(m.uv)
            # right and up of the camera; turn 90 = from the side, 0 = looking along the flame from behind
            right = np.array((math.cos(a), math.sin(a), 0)); back = np.array((math.sin(a) * math.cos(b), -math.cos(a) * math.cos(b), -math.sin(b)))
            up = np.cross(right, back) * (1 if np.cross(right, back)[2] > 0 else -1)
            X, Y = P @ right * 420 + (60 if turn == 90 else W / 2 - 60), H / 2 - P @ up * 420
            for tri in m.f:
                x, y = X[list(tri)], Y[list(tri)]
                x0, x1, y0, y1 = max(0, int(x.min())), min(W - 1, int(x.max()) + 1), max(0, int(y.min())), min(H - 1, int(y.max()) + 1)
                det = (y[1] - y[2]) * (x[0] - x[2]) + (x[2] - x[1]) * (y[0] - y[2])
                if abs(det) < 1e-9 or x1 < x0 or y1 < y0: continue
                gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + .5, np.arange(y0, y1 + 1) + .5)
                u = ((y[1] - y[2]) * (gx - x[2]) + (x[2] - x[1]) * (gy - y[2])) / det; v = ((y[2] - y[0]) * (gx - x[2]) + (x[0] - x[2]) * (gy - y[2])) / det; w = 1 - u - v
                hit = (u >= 0) & (v >= 0) & (w >= 0)
                if not hit.any(): continue
                k = np.stack((u, v, w), -1); st = k @ T[list(tri)]
                img[y0:y1 + 1, x0:x1 + 1] += (k @ C[list(tri)]) * tex[(st[..., 1] * 256).astype(int) % 256, (st[..., 0] * 256).astype(int) % 256][..., None] * hit[..., None]
        shots.append(img)
    img = np.concatenate(shots); img += .02
    Image.fromarray((np.clip(img * (1 + img / 16) / (1 + img), 0, 1) ** (1 / 2.2) * 255).astype('uint8')).save(path)

if __name__ == '__main__':
    parts = {'flame': outer(), 'core': core(), 'pop': pop()}
    for name, m in parts.items():
        c = np.array(m.c); assert c.min() >= 0 and c.max() <= 1 and np.isfinite(np.array(m.p)).all(), (name, c.max())
        write_dae(m, name, OUT + name + '.dae'); print(name, len(m.f), 'triangles, brightest skin', round(float(c[:, :3].max()), 2))
    Image.fromarray((streaks() * 255).astype('uint8')).save(OUT + 'streaks.data.png')
    write_materials(OUT + 'main.materials.json')
    if len(sys.argv) > 1:
        picture([(parts['flame'], (.10, 1.1), BRIGHT['flame']), (parts['core'], (.05, .66), BRIGHT['core'])], sys.argv[1])
        picture([(parts['pop'], (.14, .42), BRIGHT['pop'])], sys.argv[1].replace('.png', '_pop.png'))
