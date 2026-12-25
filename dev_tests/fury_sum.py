"""Averages of fury_sim.lua. Usage: ... | python dev_tests/fury_sum.py <name>"""
import sys, re, collections
N, R = sys.argv[1], collections.defaultdict(list)
for l in sys.stdin:
    if l.startswith('FURY'): R[l.split()[1]].append(({k: float(v) for k, v in re.findall(r'(\w+) (?:of )?(-?[\d.]+)', l.split('| ', 1)[1].rsplit('|', 1)[0])} | {'cars': float(re.search(r'of ([\d.]+)', l).group(1))}))
    elif 'ERROR' in l or '.lua:' in l: print(l.strip()[:300])
def row(n, v):
    s = lambda k: sum(x[k] for x in v); m = max(0.1, s('moving') / 60)
    print('%-12s %-8s arrests %2d/%2d first %4.0f s | contact/min %4.1f hard/min %4.1f spins/min %4.2f push/min %4.0f | <30 m %3.0f %% | told slow %3.0f %% | slow: cars near %.2f | walls %.1f (worst %3.0f) crash %.1f wrecked %.2f turns %.1f' % (N, n, s('arrest'), len(v), s('first') / len(v), s('contacts') / m, s('hard') / m, s('spins') / m, s('impulse') / m, 100 * s('near') / max(1, s('moving')), 100 * s('slowcars') / max(1, s('cars')), s('slowNear') / max(1, s('slowT')), s('hits') / len(v), max(x['worst'] for x in v), s('crash') / len(v), s('wrecked') / len(v), s('turns') / len(v)))
for n, v in R.items(): row(n, v)
if R: row('ALL', sum(R.values(), []))
