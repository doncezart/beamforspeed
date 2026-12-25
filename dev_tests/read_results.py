import json, sys, glob, os
files = sorted(glob.glob(os.path.join(sys.argv[1], "policecommand", "boxtest_*.json")))
print(len(files), "result files")
for f in files:
    d = json.load(open(f, encoding="utf-8"))
    print("\n##", os.path.basename(f), d.get("level"))
    for i, t in enumerate(d["tries"], 1):
        print(f"{i:2d} {t.get('speedKmh')} km/h {'PASS' if t['pass'] else 'FAIL'} ({t['reason']}) held {t['heldSeconds']:.1f} formed {t.get('formedAfter')} contacts {t['contacts']} damage {t['unitDamage']:.0f} worst {t['worstError']:.1f} avgErr {t.get('averageError')} suspect avg {t['averageSuspectKmh']:.0f} km/h fps {t['fps']:.0f} trace {len(t['trace'])}")
