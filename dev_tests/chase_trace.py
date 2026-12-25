"""Prints a recorded chase. Usage: chase_trace.py <file or folder> [step]"""
import json, sys, glob, os
p = sys.argv[1]; step = int(sys.argv[2]) if len(sys.argv) > 2 else 4
f = p if p.endswith(".json") else sorted(glob.glob(os.path.join(p, "policecommand", "boxtest_*.json")))[-1]
d = json.load(open(f, encoding="utf-8")); D = ["", "avoid", "BACK", "TURN"]
print(os.path.basename(f), d.get("level"), "version", d.get("version"))
W = 7 if d.get("version", 0) >= 4 else 5
for t in d["tries"]:
    print({k: v for k, v in t.items() if k not in ("trace", "touches", "radio", "driverLog")})
    radio = list(t.get("radio") or [])
    for n, r in enumerate(t["trace"]):
        while radio and radio[0]["time"] <= r[0]: print(f"        >>> {radio.pop(0)['text']}")
        if n % step: continue
        u = " |".join(f"{r[5+k*W]:7.0f} {r[6+k*W]:6.1f} {r[7+k*W]*3.6:4.0f}>{r[8+k*W]*3.6:4.0f} {D[int(r[9+k*W])]:5s}" for k in range((len(r) - 5) // W))
        print(f"{r[0]:6.1f} sus {r[1]*3.6:4.0f} ({r[2]:6.0f},{r[3]:6.0f} {r[4]:5.0f}) |{u}")
    print("touches:"); 
    for q in t["touches"]: print(f"  {q['time']:6.1f} {q['unit']} [{q.get('job')}] suspect {q['suspectKmh']:.0f} unit {q['unitKmh']:.0f}")
