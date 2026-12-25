"""Turns the roads and trees around recorded chases into a small test world for the simulation.
Usage: make_world.py <level zip> <policecommand results folder> <out.lua>"""
import zipfile, json, math, sys, glob, os, collections
Z = zipfile.ZipFile(sys.argv[1]); traces = []
for f in sorted(glob.glob(os.path.join(sys.argv[2], "boxtest_*.json"))):
    d = json.load(open(f, encoding="utf-8"))
    if (d.get("version") or 0) >= 3:
        for t in d["tries"]: traces.append((os.path.basename(f)[8:-5], t.get("mode", "?"), [(r[0], r[2], r[3]) for r in t["trace"]]))
pts = [(x, y) for _, _, t in traces for _, x, y in t[::4]]
x0, x1 = min(p[0] for p in pts) - 350, max(p[0] for p in pts) + 350; y0, y1 = min(p[1] for p in pts) - 350, max(p[1] for p in pts) + 350
inside = lambda p: x0 < p[0] < x1 and y0 < p[1] < y1
roads, trees, types = [], [], collections.Counter()
for n in Z.namelist():
    if n.endswith("items.level.json"):
        for l in Z.read(n).decode("utf-8", "replace").splitlines():
            if '"DecalRoad"' not in l: continue
            o = json.loads(l)
            if float(o.get("drivability") or 0) > 0 and any(inside(p) for p in o["nodes"]): roads.append(o)
    elif ".forest" in n and n.endswith(".json"):
        for l in Z.read(n).decode("utf-8", "replace").splitlines():
            try: o = json.loads(l)
            except Exception: continue
            p = o.get("pos")
            if p and inside(p): types[o.get("type")] += 1; trees.append((p[0], p[1], o.get("type")))
# nodes: points closer together than a car are the same junction
N, E = [], {}
def node(p, r):
    for i, q in enumerate(N):
        if math.hypot(p[0] - q[0], p[1] - q[1]) < 3.5 and abs(p[2] - q[2]) < 4: return i
    N.append([p[0], p[1], p[2], r]); return len(N) - 1
def link(a, b, one, driv):
    if a != b and (b, a) not in E: E[(a, b)] = (one, driv)
ends = []
for o in roads:
    ids = [node(p, p[3] / 2) for p in o["nodes"]]; one = bool(o.get("oneWay")); driv = float(o["drivability"])
    if o.get("flipDirection"): ids.reverse()
    if o.get("looped"): ids.append(ids[0])
    for a, b in zip(ids, ids[1:]): link(a, b, one, driv)
    ends += [ids[0], ids[-1]]
for e in set(ends): # a road that ends on another road joins it there
    if sum(e in k for k in E) > 1: continue
    p, best = N[e], None
    for (a, b), v in E.items():
        if e in (a, b): continue
        A, B = N[a], N[b]; ex, ey = B[0] - A[0], B[1] - A[1]; L = math.hypot(ex, ey) or 1e-9
        t = max(0, min(1, ((p[0] - A[0]) * ex + (p[1] - A[1]) * ey) / L / L)); d = math.hypot(A[0] + ex * t - p[0], A[1] + ey * t - p[1])
        if d < max(A[3], B[3]) + 2 and abs(p[2] - A[2]) < 5 and (not best or d < best[0]): best = (d, (a, b), v)
    if best:
        (a, b), v = best[1], best[2]; del E[(a, b)]; link(a, e, *v); link(e, b, *v)
near = set()
for x, y in pts:
    near.add((int(x // 30), int(y // 30)))
T = [t for t in trees if any((int(t[0] // 30) + i, int(t[1] // 30) + j) in near for i in (-1, 0, 1) for j in (-1, 0, 1))]
small = ("grass", "bush", "shrub", "fern", "flower", "pebble", "plant", "weed", "twig", "debris")
T = [t for t in T if not any(s in (t[2] or "").lower() for s in small)]
with open(sys.argv[3], "w", newline="\n") as f:
    f.write("-- made by make_world.py\nreturn {\nnodes={" + ",".join("{%.2f,%.2f,%.2f,%.2f}" % tuple(n) for n in N) + "},\nedges={" +
            ",".join("{%d,%d,%s,%.2f}" % (a + 1, b + 1, str(v[0]).lower(), v[1]) for (a, b), v in E.items()) + "},\ntrees={" + ",".join("{%.1f,%.1f}" % t[:2] for t in T) + "},\ndrives={")
    for name, mode, t in traces: f.write('{name="%s",mode="%s",%s},\n' % (name, mode, ",".join("{%.2f,%.1f,%.1f}" % p for p in t)))
    f.write("}}\n")
deg = collections.Counter(k for e in E for k in e)
print(len(roads), "roads,", len(N), "nodes,", len(E), "edges, one-way", sum(v[0] for v in E.values()), "junctions", sum(v > 2 for v in deg.values()), "dead ends", sum(v == 1 for v in deg.values()), "trees", len(T)); print(types.most_common(12))
import subprocess
try:
    from PIL import Image, ImageDraw
    S = 0.9; W, H = int((x1 - x0) * S), int((y1 - y0) * S); im = Image.new("RGB", (W, H), "white"); dr = ImageDraw.Draw(im); q = lambda x, y: ((x - x0) * S, H - (y - y0) * S)
    for t in T: a = q(*t[:2]); dr.point(a, "#7a7")
    for (a, b), v in E.items(): dr.line([q(*N[a][:2]), q(*N[b][:2])], "#c33" if v[0] else "#888", max(1, int(N[a][3] * 2 * S * .6)))
    for (nm, md, t), c in zip(traces, ("#06f", "#f80", "#080")): dr.line([q(x, y) for _, x, y in t], c, 2)
    im.save(sys.argv[4])
except ImportError: pass
