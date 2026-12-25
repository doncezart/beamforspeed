"""Copies of the new driver with single parts of the old one put back, to find out which part makes a difference.
Usage: ablate_parts.py <new driverCore.lua> <old driverCore.lua> <out folder>"""
import sys, re, pathlib
new, old = (open(p, encoding='utf-8').read() for p in sys.argv[1:3])
out = pathlib.Path(sys.argv[3])
def func(s, name):
    i = s.index('local function ' + name + '('); j = s.index('\nend\n', i) + 5
    return i, j
def swap(s, name, src=None, fix=lambda t: t):
    i, j = func(s, name); a, b = func(src or old, name)
    return s[:i] + fix((src or old)[a:b]) + s[j:]
def rep(s, a, b):
    assert s.count(a) == 1, (s.count(a), a[:80]); return s.replace(a, b)
esc = lambda t: t.replace('startEscape(st, e, cmd, ray, angle)', 'startEscape(st, e, cmd, ray, piece, angle)')
def turn(s):
    s = swap(s, 'turnRound', fix=lambda t: esc(t).replace('turnRound(st, e, cmd, ray, angle, dt)', 'turnRound(st, e, cmd, ray, piece, angle, dist, dt)'))
    return s
def cars(s): return rep(s, 'if abs(speed) < 2 then -- it just', 'if false then -- it just')
def slow(s): return rep(s, 'if not cmd.push or lines then want = min(want, slowFor(beyond', 'if lines then want = min(want, slowFor(beyond')
def edge(s): return rep(s, 'local lo, hi = shiftRoom(e, cmd.road)', 'local lo, hi = -99, 99')
def bend(s): return rep(s, 'if way > 2 and not cmd.push then want', 'if false then want')
def jam(s): return rep(s, 'if bestFree < near - 0.01 and bestFree < 5 and v < 1', 'if false and v < 1')
def side(s): return rep(s, 'if (side > 0 and right or side < 0 and left) and', 'if false and')
def lean(s): return rep(s, 'local leaning = cmd.push and v < 0.5', 'local leaning = cmd.push or v < 0.5')
def shft(s): return rep(s, '((cmd.speed < 0 or shifting) and GEAR or 1.6)', '(cmd.speed < 0 and GEAR or 1.6)')
def over(s): return rep(s, 'max(lines and 3 or 4, free * sqrt((lines and 1.2 or 2) * grip / over))', 'max(5, free * sqrt(2 * grip / over) * 1.4)')
def see(s): return rep(s, 'local need = clamp(max(v * 1.5 + 7, min(far, 75)), 9, 75)', 'local need = clamp(v * 1.5 + 7, 9, 55)')
def nobox(s): return rep(s, 'if abs(angle) > 0.8 and abs(e.speed) < 3 and not cmd.push then', 'if false then')
V = {'nobox': [nobox], 'none': [], 'turn': [turn], 'cars': [cars, slow], 'edge': [edge], 'speed': [bend, over, see], 'stuck': [lean, shft, jam], 'side': [side],
     'turn_edge': [turn, edge], 'turn_cars': [turn, cars, slow], 'turn_speed': [turn, bend, over, see], 'notturn': [cars, slow, edge, bend, over, see, lean, shft, jam, side], 'all': [turn, cars, slow, edge, bend, over, see, lean, shft, jam, side]}
for name, parts in V.items():
    s = new
    for p in parts: s = p(s)
    d = out / name / 'lua/vehicle/extensions/policecommand'; d.mkdir(parents=True, exist_ok=True)
    (d / 'driverCore.lua').write_text(s, encoding='utf-8')
print(' '.join(V))
