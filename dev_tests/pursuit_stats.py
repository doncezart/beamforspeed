"""How well did the police keep up? Usage: pursuit_stats.py <boxtest.json> ...  (recording version 8)"""
import json,sys,collections,math
for f in sys.argv[1:]:
    d=json.load(open(f,encoding='utf-8')); print('=====',f[-22:])
    for t in d['tries']:
        tr=t['trace']; W=7
        near=collections.Counter(); spd=collections.defaultdict(lambda:[0,0,0,0,0]); ang=collections.Counter(); lead=[]
        state=collections.Counter()
        for a,b in zip(tr,tr[1:]):
            dt=min(1,b[0]-a[0]); v=a[1]*3.6; k=min(200,int(v//40)*40)
            u=[a[5+i:5+i+W] for i in range(0,len(a)-5,W)]; u=[x for x in u if len(x)==W and all(isinstance(q,(int,float)) for q in x)]
            dd=[math.hypot(x[0],x[1]) for x in u]; close=sum(1 for q in dd if q<30)
            near[min(close,4)]+=dt; s=spd[k]; s[0]+=dt; s[1]+=dt*close; s[4]+=dt*(min(dd) if dd else 999)
            if u: s[2]+=dt*max(x[2] for x in u)*3.6; s[3]+=dt*max(x[3] for x in u)*3.6
            for x in u: state[int(x[4])]+=dt
            for x,q in zip(u,dd):
                if 8<q<200: state['wants >15 km/h more than it does' if x[3]-x[2]>4.2 and x[2]>8 else 'other']+=dt
        print('  events',dict(collections.Counter(r.get('event') for r in t['radio']).most_common(30)))
        print('  seconds with n police cars within 30 m',{k:round(v) for k,v in sorted(near.items())})
        for k in sorted(spd): s=spd[k]; print(f'  suspect {k}-{k+40} km/h: {s[0]:.0f} s, police within 30 m {s[1]/s[0]:.2f}, nearest {s[4]/s[0]:.0f} m, fastest police {s[2]/s[0]:.0f} km/h, asked for {s[3]/s[0]:.0f}')
        tot=sum(v for k,v in state.items() if isinstance(k,int)); print('  car-seconds driving/avoiding/unstuck/turning %',{k:round(100*v/tot) for k,v in state.items() if isinstance(k,int)}, {k:round(v) for k,v in state.items() if not isinstance(k,int)})
        print('  driver log',collections.Counter(x[2] for x in t['driverLog']).most_common(8))
        print('  joined',dict(collections.Counter(j['car'] for j in t['joined'])),'lost',len(t['out']))
