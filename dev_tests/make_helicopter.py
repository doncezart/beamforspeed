"""Builds the police helicopter: body and rotor as COLLADA files, materials, and a rotor sound. Everything is made here from numbers,
nothing is copied from anywhere. Run from the work folder: python dev_tests/make_helicopter.py  (also checks the result and draws a picture)
Axes as in BeamNG: metres, Z up, X right, nose along +Y (quatFromDir turns +Y into the direction asked for). The origin is the middle of the cabin."""
import json, math, os, random, struct, uuid, wave
import xml.etree.ElementTree as ET

OUT = 'policecommand/art/helicopter/'
ROTOR_AT = (0.0, 0.0, 1.95)   # where the rotor sits on the body; the same numbers are in helicopter.lua
COLORS = {                    # base colour, roughness, metallic, glow
    'policecommand_heli_blue':  ((0.012, 0.035, 0.13), 0.35, 0.0, 0),
    'policecommand_heli_white': ((0.80, 0.80, 0.78), 0.35, 0.0, 0),
    'policecommand_heli_glass': ((0.010, 0.013, 0.016), 0.06, 0.0, 0),
    'policecommand_heli_dark':  ((0.03, 0.03, 0.032), 0.6, 0.2, 0),
    'policecommand_heli_red':   ((1.0, 0.03, 0.02), 0.4, 0.0, 3000),
    'policecommand_heli_green': ((0.02, 1.0, 0.12), 0.4, 0.0, 3000),
    'policecommand_heli_lamp':  ((0.95, 0.95, 0.9), 0.2, 0.0, 1500),
    'policecommand_heli_blur':  ((0.05, 0.05, 0.055), 0.9, 0.0, 0),
}
BLUE, WHITE, GLASS, DARK, RED, GREEN, LAMP, BLUR = COLORS


def sub(a, b): return tuple(p - q for p, q in zip(a, b))
def cross(a, b): return (a[1]*b[2]-a[2]*b[1], a[2]*b[0]-a[0]*b[2], a[0]*b[1]-a[1]*b[0])
def dot(a, b): return sum(p * q for p, q in zip(a, b))
def unit(a):
    n = math.sqrt(dot(a, a))
    return tuple(p / n for p in a) if n > 1e-12 else (0.0, 0.0, 1.0)


class Mesh:
    def __init__(self): self.tris = []   # (material, three points, three normals)

    def tri(self, mat, p, n=None):
        face = cross(sub(p[1], p[0]), sub(p[2], p[0]))
        if dot(face, face) < 1e-14: return
        face = unit(face)
        self.tris.append((mat, p, [face] * 3 if n is None else [v if dot(v, face) > .15 else face for v in n]))   # at sharp corners the smooth direction would be wrong

    def quad(self, mat, a, b, c, d, n=None):
        self.tri(mat, (a, b, c), n and [n[0], n[1], n[2]])
        self.tri(mat, (a, c, d), n and [n[0], n[2], n[3]])

    def loft(self, rings, mat, caps=(None, None)):
        """rings: lists of points, each going round the same way; mat: name or function(ring, segment). Smooth normals, pointing outwards."""
        n = len(rings[0])
        middle = [tuple(sum(p[i] for p in r) / n for i in range(3)) for r in rings]
        normal = []
        for i, r in enumerate(rings):
            row = []
            before, after = rings[max(0, i - 1)], rings[min(len(rings) - 1, i + 1)]
            for j in range(n):
                v = unit(cross(sub(r[(j + 1) % n], r[j - 1]), sub(after[j], before[j])))
                if dot(v, sub(r[j], middle[i])) < 0: v = tuple(-c for c in v)
                row.append(v)
            normal.append(row)
        def add(m, ids):
            p, q = [rings[i][j] for i, j in ids], [normal[i][j] for i, j in ids]
            for t in ((0, 1, 2), (0, 2, 3)):
                a, b = [p[k] for k in t], [q[k] for k in t]
                face = cross(sub(a[1], a[0]), sub(a[2], a[0]))
                if dot(face, tuple(sum(v[i] for v in b) for i in range(3))) < 0: a, b = a[::-1], b[::-1]
                self.tri(m, tuple(a), b)
        for i in range(len(rings) - 1):
            for j in range(n):
                k = (j + 1) % n
                add(mat(i, j) if callable(mat) else mat, [(i, j), (i + 1, j), (i + 1, k), (i, k)])
        for m, i, other in ((caps[0], 0, 1), (caps[1], -1, -2)):
            if m:
                out = sub(middle[i], middle[other])
                for j in range(n):
                    a, b = rings[i][j], rings[i][(j + 1) % n]
                    if dot(cross(sub(a, middle[i]), sub(b, middle[i])), out) < 0: a, b = b, a
                    self.tri(m, (middle[i], a, b))

    def tube(self, points, radius, mat, sides=6):
        """a round bar along some points"""
        rings = []
        for i, p in enumerate(points):
            d = unit(sub(points[min(i + 1, len(points) - 1)], points[max(i - 1, 0)]))
            a = unit(cross(d, (0, 0, 1) if abs(d[2]) < 0.9 else (0, 1, 0)))
            b = cross(d, a)
            rings.append([tuple(p[k] + radius * (a[k] * math.cos(t) + b[k] * math.sin(t)) for k in range(3)) for t in (2 * math.pi * s / sides for s in range(sides))])
        self.loft(rings, mat, (mat, mat))

    def slab(self, outline, normal, thick, mat):
        """a flat plate: outline points and the direction it is thick in"""
        n = unit(normal)
        a = [tuple(p[k] + n[k] * thick / 2 for k in range(3)) for p in outline]
        b = [tuple(p[k] - n[k] * thick / 2 for k in range(3)) for p in outline]
        turn = dot(cross(sub(outline[1], outline[0]), sub(outline[2], outline[0])), n) > 0
        if not turn: a, b = a[::-1], b[::-1]
        for i in range(1, len(a) - 1):
            self.tri(mat, (a[0], a[i], a[i + 1]))
            self.tri(mat, (b[0], b[i + 1], b[i]))
        for i in range(len(a)):
            k = (i + 1) % len(a)
            self.quad(mat, b[i], b[k], a[k], a[i])


def ring(y, half, top, bottom, n=20, round_=2.4):
    """one slice through the fuselage, a rounded box; starts on the right and goes over the top"""
    mid, high, pts = (top + bottom) / 2, (top - bottom) / 2, []
    for j in range(n):
        t = 2 * math.pi * j / n
        c, s = math.cos(t), math.sin(t)
        pts.append((half * math.copysign(abs(c) ** (2 / round_), c), y, mid + high * math.copysign(abs(s) ** (2 / round_), s)))
    return pts


def body():
    m = Mesh()
    # cabin: y, half width, top, bottom
    cabin = [(3.55, .06, -.32, -.44), (3.42, .34, -.10, -.66), (3.12, .60, .16, -.82), (2.66, .80, .52, -.93), (2.10, .91, .86, -.99), (1.50, .96, 1.02, -1.02),
             (0.95, .97, 1.06, -1.03), (0.85, .97, 1.06, -1.03), (0.05, .97, 1.07, -1.02), (-.05, .97, 1.07, -1.02), (-.80, .93, 1.07, -.94), (-1.50, .78, 1.03, -.70), (-2.20, .52, .96, -.28), (-2.75, .32, .88, .12)]
    def paint(i, j):
        t = (j + .5) / 20 * 360                                     # 0 right, 90 up, 180 left
        side = min(abs((t + 180) % 360 - 180), abs(t - 180))       # degrees above or below the side
        up = t < 180
        if i in (1, 2, 3) and up and side > 8: return GLASS         # windscreen
        if i in (2, 3) and not up and side < 48: return GLASS       # chin windows
        if i in (4, 5, 7) and up and 8 < side < 50: return GLASS    # door windows
        if not up: return BLUE
        return WHITE if side < 45 and i >= 5 else BLUE
    m.loft([ring(*c) for c in cabin], paint, (DARK, None))
    boom = [(-2.75, .32, .88, .12), (-3.6, .23, .84, .28), (-4.8, .17, .80, .40), (-6.0, .13, .76, .48), (-6.7, .10, .74, .52)]
    m.loft([ring(y, w, t, b, 20, 2.1) for y, w, t, b in boom], lambda i, j: WHITE if i in (1, 2) else BLUE, (None, BLUE))
    # engine housing with exhausts, mast
    m.loft([ring(y, w, t, b, 12, 3) for y, w, t, b in [(1.0, .30, 1.10, .9), (.65, .46, 1.42, .9), (-.7, .50, 1.46, .9), (-1.7, .40, 1.30, .9), (-2.3, .22, 1.02, .85)]], WHITE, (DARK, DARK))
    for x in (-.27, .27): m.tube([(x, -1.4, 1.28), (x, -1.85, 1.36), (x * 1.3, -2.05, 1.38)], .11, DARK, 8)
    m.tube([(0, 0, 1.40), (0, 0, 1.92)], .09, DARK, 8)
    # tail: fin, ducted rotor, tailplane with end plates
    m.slab([(0, -6.15, .70), (0, -6.95, 1.95), (0, -7.35, 1.95), (0, -7.05, .62), (0, -7.05, .1), (0, -6.75, -.30), (0, -6.45, -.30), (0, -6.15, .48)], (1, 0, 0), .16, BLUE)
    for x in (-.10, .10):
        hub = (x, -6.62, .55)
        m.loft([[(x * k, hub[1] + r * math.cos(t), hub[2] + r * math.sin(t)) for t in (2 * math.pi * s / 14 for s in range(14))] for k, r in ((.8, .44), (1.15, .40))], WHITE, (None, DARK))
    m.slab([(-1.15, -5.15, .66), (-1.15, -5.65, .66), (1.15, -5.65, .66), (1.15, -5.15, .66)], (0, 0, 1), .06, WHITE)
    for x in (-1.15, 1.15): m.slab([(x, -5.0, .45), (x, -5.75, .40), (x, -5.85, 1.12), (x, -5.45, 1.15)], (1, 0, 0), .05, BLUE)
    # skids
    for x in (-1.12, 1.12):
        m.tube([(x, 2.55, -1.55), (x, 2.25, -1.78), (x, 1.9, -1.82), (x, -1.5, -1.82), (x, -1.65, -1.80)], .055, DARK)
    for y in (1.35, -.85):
        m.tube([(-1.12, y, -1.80), (-.95, y, -1.35), (-.55, y, -.98), (.55, y, -.98), (.95, y, -1.35), (1.12, y, -1.80)], .05, DARK)
    # camera ball under the nose, searchlight on the left, lights
    def ball(x, y, z, r, mat):
        m.loft([[(x + r * math.sin(a) * math.cos(t), y + r * math.sin(a) * math.sin(t), z + r * math.cos(a)) for t in (2 * math.pi * s / 10 for s in range(10))] for a in (.15, .7, 1.2, 1.7, 2.3, 2.95)], mat, (mat, mat))
    m.tube([(.25, 2.35, -.88), (.25, 2.35, -1.06)], .10, DARK)
    ball(.25, 2.35, -1.20, .21, DARK)
    m.tube([(-.62, 1.0, -.92), (-.62, 1.0, -1.2)], .05, DARK)
    m.tube([(-.62, .78, -1.24), (-.62, 1.16, -1.34)], .17, DARK, 10)
    m.tube([(-.62, 1.16, -1.34), (-.62, 1.18, -1.345)], .15, LAMP, 10)
    ball(1.19, -5.40, .66, .06, GREEN)
    ball(-1.19, -5.40, .66, .06, RED)
    ball(0, -1.3, -.84, .07, RED)
    return m


def rotor():
    m = Mesh()
    m.tube([(0, 0, -.14), (0, 0, .12)], .20, DARK, 10)
    for k in range(4):
        a = math.pi / 2 * k
        c, s = math.cos(a), math.sin(a)
        def at(r, w, z): return (r * c - w * s, r * s + w * c, z)
        for r0, r1, w0, w1, z0, z1 in ((.1, .75, .06, .06, 0, .01), (.75, 5.0, .15, .14, .01, .16)):   # the blades bend up a little
            up, low = .03, -.02
            p = [at(r0, -w0, z0), at(r1, -w1, z1), at(r1, w1, z1), at(r0, w0, z0)]
            top = [(x, y, z + up) for x, y, z in p]; bot = [(x, y, z + low) for x, y, z in p]
            tip = WHITE if r1 > 4 else DARK
            m.quad(DARK, *top); m.quad(DARK, *bot[::-1])
            for i in range(4):
                j = (i + 1) % 4
                m.quad(tip if i == 1 else DARK, bot[i], bot[j], top[j], top[i])
    n = 32   # a faint disc, so that the turning blades look like more than four sticks
    for i in range(n):
        a, b = 2 * math.pi * i / n, 2 * math.pi * (i + 1) / n
        A, B = (4.95 * math.cos(a), 4.95 * math.sin(a), .13), (4.95 * math.cos(b), 4.95 * math.sin(b), .13)
        a2, b2 = (.8 * math.cos(a), .8 * math.sin(a), .02), (.8 * math.cos(b), .8 * math.sin(b), .02)
        m.quad(BLUR, a2, A, B, b2)
    return m


def write_dae(mesh, name, path):
    def table(rows):
        index, order, ids = {}, [], []
        for r in rows:
            k = tuple(round(v, 4) + 0.0 for v in r)
            if k not in index: index[k] = len(order); order.append(k)
            ids.append(index[k])
        return order, ids
    pos, pi = table([p for _, tri, _ in mesh.tris for p in tri])
    nor, ni = table([p for _, _, tri in mesh.tris for p in tri])
    tex, ti = table([(p[1] * .1 + .5, p[2] * .1 + .5) for _, tri, _ in mesh.tris for p in tri])
    mats = []
    for t in mesh.tris:
        if t[0] not in mats: mats.append(t[0])
    x = ['<?xml version="1.0" encoding="utf-8"?>', '<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">',
         '<asset><contributor><authoring_tool>make_helicopter.py</authoring_tool></contributor><created>2026-12-22T00:00:00</created><modified>2026-12-22T00:00:00</modified><unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>', '<library_effects>']
    for m in mats:
        r, g, b = COLORS[m][0]
        x.append(f'<effect id="{m}-effect"><profile_COMMON><technique sid="common"><lambert><diffuse><color>{r} {g} {b} 1</color></diffuse></lambert></technique></profile_COMMON></effect>')
    x.append('</library_effects><library_materials>')
    for m in mats: x.append(f'<material id="{m}-material" name="{m}"><instance_effect url="#{m}-effect"/></material>')
    x.append(f'</library_materials><library_geometries><geometry id="{name}-mesh" name="{name}"><mesh>')
    for part, rows, axes in (('positions', pos, 'XYZ'), ('normals', nor, 'XYZ'), ('uv', tex, 'ST')):
        x.append(f'<source id="{name}-{part}"><float_array id="{name}-{part}-array" count="{len(rows) * len(axes)}">' + ' '.join('%g' % v for r in rows for v in r) + '</float_array>'
                 f'<technique_common><accessor source="#{name}-{part}-array" count="{len(rows)}" stride="{len(axes)}">' + ''.join(f'<param name="{a}" type="float"/>' for a in axes) + '</accessor></technique_common></source>')
    x.append(f'<vertices id="{name}-vertices"><input semantic="POSITION" source="#{name}-positions"/></vertices>')
    for m in mats:
        p = [f'{pi[3*i+k]} {ni[3*i+k]} {ti[3*i+k]}' for i, t in enumerate(mesh.tris) if t[0] == m for k in range(3)]
        x.append(f'<triangles material="{m}-material" count="{len(p) // 3}"><input semantic="VERTEX" source="#{name}-vertices" offset="0"/><input semantic="NORMAL" source="#{name}-normals" offset="1"/><input semantic="TEXCOORD" source="#{name}-uv" offset="2" set="0"/><p>' + ' '.join(p) + '</p></triangles>')
    x.append('</mesh></geometry></library_geometries><library_visual_scenes><visual_scene id="Scene" name="Scene"><node id="base00" name="base00" type="NODE"><node id="start01" name="start01" type="NODE">')
    # the number at the end is the size in pixels below which the game stops drawing it
    x.append(f'<node id="{name}_a2" name="{name}_a2" type="NODE"><instance_geometry url="#{name}-mesh"><bind_material><technique_common>' + ''.join(f'<instance_material symbol="{m}-material" target="#{m}-material"/>' for m in mats) + '</technique_common></bind_material></instance_geometry></node>')
    x.append('</node></node></visual_scene></library_visual_scenes><scene><instance_visual_scene url="#Scene"/></scene></COLLADA>')
    open(path, 'w', encoding='utf-8', newline='\n').write('\n'.join(x))


def write_materials(path):
    out = {}
    for m, (c, rough, metal, glow) in COLORS.items():
        stage = {'baseColorFactor': [*c, 1], 'roughnessFactor': rough, 'metallicFactor': metal}
        if glow: stage.update(emissive=True, emissiveFactor=list(c), emissiveIntensityNits=glow)
        d = {'name': m, 'mapTo': m, 'class': 'Material', 'persistentId': str(uuid.uuid5(uuid.NAMESPACE_DNS, m)), 'Stages': [stage, {}, {}, {}], 'translucentBlendOp': 'None', 'version': 1.5}
        if m == BLUR:
            stage['opacityFactor'] = 0.13
            d.update(translucent=True, translucentBlendOp='LerpAlpha', translucentZWrite=False, doubleSided=True, castShadows=False)
        out[m] = d
    json.dump(out, open(path, 'w', newline='\n'), indent=2)


def write_sound(path, rate=22050, seconds=2.0):
    """The rotor: four blade beats per turn, a turbine whine and air noise. Every part repeats a whole number of times, so the loop has no seam."""
    random.seed(4)
    n = int(rate * seconds)
    noise = [0.0] * n
    for _ in range(420):   # noise out of many whole-number tones: it loops by itself
        k = int(2 * 2 ** random.uniform(5, 11)); a = 6.0 / k ** .55; ph = random.uniform(0, 2 * math.pi); w = 2 * math.pi * k / n
        for i in range(n): noise[i] += a * math.sin(w * i + ph)
    beats, s = int(21 * seconds), []
    for i in range(n):
        t = i / n
        b = (t * beats) % 1
        thump = math.exp(-b * 7) * (1 - math.exp(-b * 90))
        whine = .05 * math.sin(2 * math.pi * 1240 * t * seconds) + .03 * math.sin(2 * math.pi * 2110 * t * seconds)
        low = math.sin(2 * math.pi * 3 * b) * math.exp(-b * 4) + .5 * math.sin(2 * math.pi * 5 * b) * math.exp(-b * 6)
        s.append(.9 * low * (1 - math.exp(-b * 60)) + noise[i] * (.10 + .55 * thump) + whine)
    top = max(abs(v) for v in s)
    with wave.open(path, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
        w.writeframes(b''.join(struct.pack('<h', int(v / top * 26000)) for v in s))
    return max(abs(s[0] - s[-1]) / top, 0)


def check(path):
    """reads the file back the way the game would"""
    N = '{http://www.collada.org/2005/11/COLLADASchema}'
    root = ET.parse(path).getroot()
    src = {s.get('id'): list(map(float, s.find(N + 'float_array').text.split())) for s in root.iter(N + 'source')}
    for s in root.iter(N + 'source'): assert len(src[s.get('id')]) == int(s.find(N + 'float_array').get('count'))
    P = next(v for k, v in src.items() if k.endswith('positions')); Q = next(v for k, v in src.items() if k.endswith('normals'))
    ids = {e.get('id') for e in root.iter() if e.get('id')}
    for e in root.iter():
        for a in ('url', 'source', 'target'):
            if e.get(a): assert e.get(a)[1:] in ids, e.get(a)
    assert all(m.get('name') in COLORS for m in root.iter(N + 'material'))
    tris, wrong, badn = [], 0, 0
    for t in root.iter(N + 'triangles'):
        v = list(map(int, t.find(N + 'p').text.split())); assert len(v) == 9 * int(t.get('count'))
        for i in range(0, len(v), 9):
            p = [tuple(P[3*v[i+3*k]:3*v[i+3*k]+3]) for k in range(3)]; q = [tuple(Q[3*v[i+3*k+1]:3*v[i+3*k+1]+3]) for k in range(3)]
            f = unit(cross(sub(p[1], p[0]), sub(p[2], p[0])))
            wrong += any(dot(f, n) <= 0 for n in q); badn += any(abs(dot(n, n) - 1) > .01 for n in q)
            tris.append((t.get('material')[:-9], p, f))
    box = [(min(P[i::3]), max(P[i::3])) for i in range(3)]
    print(f'{path}: {len(tris)} triangles, {wrong} with a normal against their face, {badn} normals not of length 1, box x {box[0]} y {box[1]} z {box[2]}, {os.path.getsize(path) // 1024} KB')
    assert len(tris) < 3000 and wrong == 0 and badn == 0
    return tris


def picture(body_, rotor_, path):
    import matplotlib; matplotlib.use('Agg')
    import matplotlib.pyplot as plt
    from mpl_toolkits.mplot3d.art3d import Poly3DCollection
    fig = plt.figure(figsize=(15, 10), facecolor='#9fb4c8')
    sun = unit((.5, .4, .8))
    for k, (el, az) in enumerate(((18, 40), (8, 0), (-30, 60), (75, 45))):
        ax = fig.add_subplot(2, 2, k + 1, projection='3d', facecolor='#9fb4c8'); ax.set_proj_type('ortho')
        polys, cols = [], []
        look = (math.cos(math.radians(el)) * math.cos(math.radians(az)), math.cos(math.radians(el)) * math.sin(math.radians(az)), math.sin(math.radians(el)))
        for tris, off in ((body_, (0, 0, 0)), (rotor_, ROTOR_AT)):
            for m, p, f in tris:
                if m != BLUR and dot(f, look) <= 0: continue   # the game does not draw backs either, so holes would show
                c = COLORS[m][0]; l = .45 + .55 * max(0, dot(f, sun))
                polys.append([tuple(a + b for a, b in zip(q, off)) for q in p]); cols.append((*[min(1, (v ** .45) * l) for v in c], .10 if m == BLUR else 1))
        ax.add_collection3d(Poly3DCollection(polys, facecolors=cols, edgecolors='none'))
        ax.set_xlim(-6.2, 6.2); ax.set_ylim(-7.4, 5); ax.set_zlim(-4.5, 4.5); ax.set_box_aspect((1.24, 1.24, .9), zoom=1.45); ax.view_init(el, az); ax.set_axis_off()
    plt.subplots_adjust(0, 0, 1, 1, 0, 0); plt.savefig(path, dpi=75); print('picture:', path)


if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    write_dae(body(), 'policecommand_heli_body', OUT + 'helicopter_body.dae')
    write_dae(rotor(), 'policecommand_heli_rotor', OUT + 'helicopter_rotor.dae')
    write_materials(OUT + 'main.materials.json')
    print('sound seam:', round(write_sound(OUT + 'rotor_loop.wav'), 3))
    a, b = check(OUT + 'helicopter_body.dae'), check(OUT + 'helicopter_rotor.dae')
    picture(a, b, 'dev_tests/helicopter.png')
