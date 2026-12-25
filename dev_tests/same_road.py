"""At the same spot of road: how fast was the suspect, how fast did a police car behind it want to go, how fast did it go?  Also: impossible speeds, how cars get lost."""
import json,sys,collections,math
D={0:'driving',1:'avoiding',2:'unstuck',3:'turning'}
for f in sys.argv[1:]:
  for t in json.load(open(f,encoding='utf-8'))['tries']:
    tr=t['trace']; n=(max(len(r) for r in tr)-5)//7
    hist=[]; R=collections.defaultdict(lambda:[0,0,0,0]); why=collections.Counter(); why2=collections.defaultdict(float); mad=[]
    prev=None
    for r in tr:
        T,v,x,y=r[0],r[1],r[2],r[3]
        for i in range(n):
            c=r[5+7*i:12+7*i]
            if len(c)<7 or any(not isinstance(q,(int,float)) for q in c): continue
            if c[2]>90: mad.append((T,i,c))
            if c[0]>-10 or c[0]<-400: continue
            best=None
            for h in reversed(hist[-160:]):
                d=math.hypot(h[1]-c[5],h[2]-c[6])
                if d<6 and (best is None or d<best[0]): best=(d,h[3],T-h[0])
            if best and best[1]>8:
                k=int(best[1]*3.6//40)*40; s=R[k]; s[0]+=1; s[1]+=best[1]; s[2]+=c[3]; s[3]+=min(c[2],90)
                a='asked slower than the suspect drove there' if c[3]<best[1]*0.95 else ('gets there slower, still speeding up' if c[2]<best[1]*0.95 else 'as fast or faster')
                why[D.get(int(c[4]),'?')+': '+a]+=1
        hist.append((T,x,y,v))
    print('=====',f[-22:]); 
    for k in sorted(R): s=R[k]; print(f'  suspect {k}-{k+40}: n {s[0]:4d} suspect {s[1]/s[0]*3.6:4.0f}  asked {s[2]/s[0]*3.6:4.0f}  police {s[3]/s[0]*3.6:4.0f} km/h')
    tot=sum(why.values()); [print(f'   {100*v/tot:4.0f} % {k}') for k,v in why.most_common(9)]
    print('  impossible speeds:',len(mad),[(round(m[0]),m[1],[round(q) for q in m[2]]) for m in mad[:14]])
    print('  out:',collections.Counter(o.get('why') or o.get('reason') or str(sorted(o)) if isinstance(o,dict) else str(o)[:60] for o in t['out']).most_common(8)); print('   ',t['out'][:3])
