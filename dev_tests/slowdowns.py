"""Every time a police car that was at speed loses it: where, what was it doing just before. Usage: slowdowns.py <boxtest.json>"""
import json,sys,collections,math
D={0:'driving',1:'avoiding',2:'unstuck',3:'turning'}
for f in sys.argv[1:]:
  for t in json.load(open(f,encoding='utf-8'))['tries']:
    tr=t['trace']; n=(max(len(r) for r in tr)-5)//7; names=t.get('crew'); C=collections.Counter(); hard=[]; ex=[]
    touches=[(q['time'],q['unit']) for q in t['touches']]
    for i in range(n):
        car=[(r[0],r[5+7*i:12+7*i],r[1]) for r in tr if len(r)>=12+7*i and all(isinstance(q,(int,float)) for q in r[5+7*i:12+7*i])]
        k=2
        while k<len(car)-2:
            (T0,a,sv),(T1,b,_)=car[k],car[k+1]
            dt=T1-T0
            if 0<dt<0.8 and a[2]>12 and a[2]<90 and math.hypot(a[5]-b[5],a[6]-b[6])<50:
                dec=(a[2]-b[2])/dt
                if dec>5:
                    why='brakes, it was told to' if a[3]<a[2]*0.85 or b[3]<b[2]*0.85 else 'CRASH? wants %s but loses speed'%('to keep going')
                    if dec>14: why='CRASH (over 1.4 g)'
                    C[why]+=1
                    if 'CRASH' in why: ex.append((round(T0),i,'%d->%d km/h asked %d'%(a[2]*3.6,b[2]*3.6,a[3]*3.6),D.get(int(b[4])),'s %.0f l %.0f'%(a[0],a[1])))
                    k+=3
            k+=1
    print('=====',f[-22:],dict(C)); [print('   ',e) for e in ex[:40]]
