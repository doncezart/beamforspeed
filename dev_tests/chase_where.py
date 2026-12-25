"""Where everybody was, in metres on the map, plus what each driver did. Usage: chase_where.py <file> [step] [from] [to]"""
import json, sys, math
d = json.load(open(sys.argv[1])); step = int(sys.argv[2]) if len(sys.argv) > 2 else 10; a = float(sys.argv[3]) if len(sys.argv) > 3 else 0; b = float(sys.argv[4]) if len(sys.argv) > 4 else 1e9
for t in d["tries"]:
    log = t["driverLog"]; radio = list(t["radio"]); names = ["Unit 1", "Unit 2", "Unit 3"]
    for n, r in enumerate(t["trace"]):
        while radio and radio[0]["time"] <= r[0]:
            q = radio.pop(0)
            if a <= q["time"] <= b: print("     >>>", q["text"])
        if n % step or not a <= r[0] <= b: continue
        s = f"{r[0]:6.1f} sus {r[1]*3.6:4.0f} ({r[2]:.0f},{r[3]:.0f} {r[4]:.0f})"
        for k in range(3):
            q = r[5 + k*7:12 + k*7]; nm = names[k]
            for j in t["joined"] or []:
                if j["slot"] == k + 1 and j["time"] <= r[0]: nm = j["unit"]
            last = [l for l in log if l[1] == nm and l[0] <= r[0]]; l = last[-1] if last else None
            dist = math.hypot(q[5] - r[2], q[6] - r[3])
            s += f" | {dist:4.0f}m s{q[0]:5.0f} l{q[1]:5.1f} {q[2]*3.6:3.0f}>{q[3]*3.6:3.0f} ({q[5]:.0f},{q[6]:.0f}) {(l[2][:9] + ' ' + str(l[3])) if l and r[0]-l[0] < 1.6 else ''}"
        print(s)
