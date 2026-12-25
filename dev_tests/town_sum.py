"""Averages of town_all.sh per suspect. Usage: bash dev_tests/town_all.sh 2 | python dev_tests/town_sum.py"""
import sys, re, collections
R = collections.defaultdict(list)
K = [('first', r'first arrest +(\d+)'), ('close', r'within 50 m ([\d.]+)'), ('hits', r'hit things +(\d+)'), ('worst', r'worst +(\d+)'), ('crash', r'each other +(\d+)'), ('still', r'stood still +(\d+)'), ('longest', r'longest +([\d.]+)'), ('radio', r'radio +(\d+)'),
     ('cut', r'cut-offs (\d+)'), ('pit', r'PITs (\d+)'), ('dirt', r'off road +(\d+)'), ('caught', r'caught (\d+)'), ('gone', r'given up (\d+)'), ('dodge', r'fast dodges ([\d.]+)'), ('front', r'in front +(\d+)'), ('tricks', r'squeezes (\d+)'), ('won', r'won (\d+)'), ('escort', r'escort (\d+)'),
     ('turns', r'turned round (\d+)'), ('turnT', r'turned round \d+ in (\d+)'), ('stuckT', r'stuck (\d+) s'), ('heldup', r'held up (\d+)'), ('strips', r'over strips (\d+)'), ('into', r'into roadblock (\d+)')]
for l in sys.stdin:
    if 'police within' in l: R[l.split('|')[1].split()[0]].append([float(m.group(1)) if (m := re.search(p, l)) else 0 for _, p in K])
    elif 'ERROR' in l or '.lua:' in l: print(l.strip()[:300])
def row(name, v): print('%-9s' % name + ''.join('%7.1f' % (max(c) if k in ('worst', 'longest') else sum(c) / len(c)) for (k, _), c in zip(K, zip(*v))))
print('%-9s' % 'suspect' + ''.join('%7s' % k for k, _ in K))
for n, v in R.items(): row(n, v)
if R:
    row('ALL', sum(R.values(), []))
    a = sum(R.values(), []); print('chases with an arrest: %d of %d' % (sum(v[0] < 170 for v in a), len(a)))
