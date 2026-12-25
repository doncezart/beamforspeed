# The whole pack around a moment of a recording: python pack.py run.json 175.3 [seconds]. gap / side / speed / wanted, and what each car says
import json,sys,bisect,collections
d=json.load(open(sys.argv[1])); t=d['tries'][0]; T=t['trace']; J=t['jobLog']; N=[c['name'] for c in t['crew']]; P=t['pedals']
L=collections.defaultdict(list)
for x in J: L[x[1]].append((x[0],x[2]))
def job(n,tm):
    a=L[N[n]]; i=bisect.bisect_right([q[0] for q in a],tm)-1
    return a[i][1] if i>=0 else ''
for a in sys.argv[2].split(','):
    a=float(a); w=float(sys.argv[3]) if len(sys.argv)>3 else 1
    for i,r in enumerate(T):
        if a-w<=r[0]<=a+w:
            c=[]
            for n in range((len(r)-5)//7):
                f=r[5+7*n:12+7*n]
                if -90<f[0]<120 and job(n,r[0])!='out': c.append((f[0],f"{n}{'*' if f[4] else ''}[{f[0]:.0f}/{f[1]:.1f} {f[2]*3.6:.0f}>{f[3]*3.6:.0f} f{P[i][7*n+6]:.0f} {job(n,r[0])[:22]}{' '+t['limits'][i][n] if t.get('limits') and t['limits'][i][n] else ''}]"))
            print(f"{r[0]:.1f} S{r[1]*3.6:.0f}",' '.join(x[1] for x in sorted(c,reverse=True)))
    print()
