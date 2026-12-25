"""What the turns in town_sim.lua look like. Usage: TURNS=1 ... town_sim.lua | python dev_tests/turn_stats.py"""
import sys, collections
R=[l.strip().split(';')[1:] for l in sys.stdin if l.startswith('TURN;')]
def show(name, rows):
    if not rows: return
    f=lambda i: sum(float(r[i]) for r in rows)/len(rows)
    print(f'{name:34s} n {len(rows):4d}  time {f(0):5.1f}  total {f(0)*len(rows):6.0f}  start angle {f(1):4.2f}  speed {f(2):4.1f}  moves {f(3):4.1f}  still {f(4):4.1f}  slowing {f(5):4.1f}  end angle {f(7):4.2f}  free beside {f(8):3.1f}  half road {f(9):3.1f}')
show('all', R)
for name,k in (('keep',6),('moves',3)):
    g=collections.defaultdict(list)
    for r in R: g[r[k]].append(r)
    for v in sorted(g): show(f'  {name} {v}', g[v])
g=collections.defaultdict(list)
for r in R: g[(r[11],r[12])].append(r)
for v in sorted(g): show(f'  planned {v[0]} pieces, first {v[1]}', g[v])
if '-v' in sys.argv: print([ (r[6],r[3],r[13]) for r in R if r[11]=='1' and int(r[3])>0][:40])
show('  start angle under 1.75', [r for r in R if float(r[1])<1.75]); show('  end angle over 1', [r for r in R if float(r[7])>1])
