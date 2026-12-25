# Which road was the test on, and which road point was handed to the suspect first?
import zipfile, json, math, sys
z = zipfile.ZipFile(sys.argv[1]); sus = (1778.627, -1537.672); rear = (1788.284, -1547.143)
roads = []
for n in z.namelist():
    if n.endswith("items.level.json"):
        for line in z.read(n).decode("utf-8", "ignore").splitlines():
            if '"DecalRoad"' in line:
                try: o = json.loads(line)
                except Exception: continue
                if o.get("nodes") and float(o.get("drivability", 1) or 0) > 0: roads.append(o)
print(len(roads), "drivable roads")
best = []
for o in roads:
    ns = o["nodes"]
    for i in range(len(ns) - 1):
        a, b = ns[i], ns[i + 1]; ex, ey = b[0] - a[0], b[1] - a[1]; L = math.hypot(ex, ey) or 1e-9
        t = max(0, min(L, ((sus[0] - a[0]) * ex + (sus[1] - a[1]) * ey) / L))
        d = math.hypot(a[0] + ex * t / L - sus[0], a[1] + ey * t / L - sus[1]); best.append((d, L, t, i, o))
best.sort(key=lambda q: q[0])
h = (sus[0] - rear[0], sus[1] - rear[1]); hl = math.hypot(*h); print("suspect heading", round(h[0] / hl, 2), round(h[1] / hl, 2))
for d, L, t, i, o in best[:3]:
    ns = o["nodes"]; print(f"\n{o.get('persistentId','')[:8]} dist {d:.1f} seg {i}/{len(ns)-1} len {L:.0f} at {t:.0f} oneWay {o.get('oneWay')} lanes {o.get('lanesLeft')}/{o.get('lanesRight')} drivability {o.get('drivability')}")
    for k in range(max(0, i - 3), min(len(ns), i + 5)):
        n = ns[k]; f = ((n[0] - sus[0]) * h[0] + (n[1] - sus[1]) * h[1]) / hl; r = ((n[0] - sus[0]) * h[1] - (n[1] - sus[1]) * h[0]) / hl
        print(f"   node {k}: {f:7.1f} m ahead, {r:6.1f} m right, width {n[3]:.1f}")
