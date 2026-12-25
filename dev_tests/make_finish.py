"""Builds the finish gate of the street races: two posts, a checkered beam (length 1, the script stretches it over the road), a sign, their pictures and materials.
Everything is made here from numbers. Run from the work folder: python dev_tests/make_finish.py"""
import json, sys, uuid
sys.path.insert(0, 'dev_tests')
from make_flame import Mesh, write_dae, OUT, WEB
from PIL import Image, ImageDraw, ImageFont

def box(x0, x1, y0, y1, z0, z1, u=1, v=1):
    m = Mesh()
    def face(corners, normal):
        i = len(m.p)
        m.p += corners; m.n += [normal] * 4; m.uv += [(0, 0), (u, 0), (u, v), (0, v)]; m.c += [(1, 1, 1, 1)] * 4
        m.f += [(i, i + 1, i + 2), (i, i + 2, i + 3)]
    face([(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)], (0, -1, 0))   # what a driver sees who comes along +Y
    face([(x1, y1, z0), (x0, y1, z0), (x0, y1, z1), (x1, y1, z1)], (0, 1, 0))
    face([(x1, y0, z0), (x1, y1, z0), (x1, y1, z1), (x1, y0, z1)], (1, 0, 0))
    face([(x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1)], (-1, 0, 0))
    face([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], (0, 0, 1))
    face([(x0, y1, z0), (x1, y1, z0), (x1, y0, z0), (x0, y0, z0)], (0, 0, -1))
    return m

parts = {'post': box(-.16, .16, -.16, .16, 0, 1), 'beam': box(-.5, .5, -.15, .15, 0, 1.2, 1, .5), 'sign': box(-2.6, 2.6, -.2, .2, -.12, 1.32)}
for name, m in parts.items(): write_dae(m, name, OUT + name + '.dae')

F = 64
img = Image.new('RGBA', (16 * F, 4 * F)); d = ImageDraw.Draw(img)
for i in range(16):
    for j in range(4): d.rectangle([i * F, j * F, i * F + F - 1, j * F + F - 1], fill=(240, 241, 243, 255) if (i + j) % 2 else (14, 15, 18, 255))
img.save(OUT + 'finish.color.png')
s = Image.new('RGBA', (1024, 284), (255, 122, 47, 255)); d = ImageDraw.Draw(s)
font = ImageFont.truetype('C:/Windows/Fonts/bahnschrift.ttf', 230)
try: font.set_variation_by_axes([700, 100])
except Exception: pass
b = d.textbbox((0, 0), 'FINISH', font=font)
d.text((512 - (b[0] + b[2]) / 2, 142 - (b[1] + b[3]) / 2), 'FINISH', font=font, fill=(11, 13, 16, 255))
s.resize((1024, 256), Image.LANCZOS).save(OUT + 'finishsign.color.png') # the game wants powers of two

out = {}
for name, tex, base, glow in (('post', None, [.09, .1, .12, 1], 0), ('beam', 'finish.color.png', [1, 1, 1, 1], .55), ('sign', 'finishsign.color.png', [1, 1, 1, 1], .8)):
    n = 'beamforspeed_' + name
    stage = {'baseColorFactor': base, 'roughnessFactor': .55, 'metallicFactor': 0}
    if tex: stage.update({'baseColorMap': WEB + tex, 'emissive': True, 'emissiveFactor': [1, 1, 1], 'emissiveMap': WEB + tex, 'emissiveIntensityNits': glow, 'emissiveIgnoreExposure': True}) # readable at night too
    out[n] = {'name': n, 'mapTo': n, 'class': 'Material', 'persistentId': str(uuid.uuid5(uuid.NAMESPACE_DNS, n)), 'Stages': [stage, {}, {}, {}], 'castShadows': True, 'version': 1.5}
json.dump(out, open(OUT + 'finish.materials.json', 'w', newline='\n'), indent=2)
print({k: len(m.f) for k, m in parts.items()})
