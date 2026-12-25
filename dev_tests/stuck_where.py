"""Every 'is stuck' of a recording: what the car did in the seconds before. Usage: stuck_where.py <boxtest json> [seconds before]"""
import json, math, sys
t = json.load(open(sys.argv[1], encoding='utf-8'))['tries'][0]
back = float(sys.argv[2]) if len(sys.argv) > 2 else 12
crew = [c['name'] for c in t['crew']]; R, tr = t['radio'], t['trace']
print('crew', crew, 'stuck', sum(r['event'] == 'stuck' for r in R), 'disabled', sum(r['event'] == 'disabled' for r in R))
for r in R:
    if r['event'] != 'stuck': continue
    n = r['text'].split(' is ')[0]; k = crew.index(n); row = []
    for l in tr:
        dt = l[0] - r['time']
        if -back <= dt <= 0.3 and len(l) > 11 + 7 * k: v = l[5 + 7 * k:12 + 7 * k]; row.append((dt, v[2] * 3.6, v[3] * 3.6, v[4], v[5], v[6], v[0], v[1]))
    if not row: continue
    said = [(round(x['time'] - r['time'], 1), x['text'].replace(n, '').strip()) for x in R if x['text'].startswith(n) and -25 < x['time'] - r['time'] < 0]
    doing = [f"{d[0] - r['time']:.0f}:{d[2]}" for d in t['driverLog'] if d[1] == n and -back <= d[0] - r['time'] <= 0]
    drops = [(round(b[0], 1), round(a[1]), round(b[1])) for a, b in zip(row, row[1:]) if a[1] - b[1] > 18 and math.hypot(b[4] - a[4], b[5] - a[5]) < 40]
    print(f"\n{r['time']:6.1f} {n} at {row[-1][4]:.0f},{row[-1][5]:.0f}, suspect {math.hypot(row[-1][6], row[-1][7]):.0f} m away (s {row[-1][6]:.0f} l {row[-1][7]:.0f})")
    print('   km/h', [round(x[1]) for x in row[::3]], 'wanted', [round(x[2]) for x in row[::3]])
    print('   sudden stops', drops, '| said', said); print('   driver', doing[-8:])
