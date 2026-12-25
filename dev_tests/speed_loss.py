"""Where do the police lose their speed? For every police car more than 25 m behind: what was it doing, and how hard did it accelerate?"""
import json,sys,collections,math
A=collections.defaultdict(lambda:[0,0,0,0]); acc=collections.defaultdict(list); D={0:'driving',1:'avoiding',2:'unstuck',3:'turning'}
wantlow=[0,0]; tops=collections.defaultdict(list); spells=[]
for f in sys.argv[1:]:
    d=json.load(open(f,encoding='utf-8'))
    for t in d['tries']:
        tr=t['trace']; n=(max(len(r) for r in tr)-5)//7
        for a,b in zip(tr,tr[1:]):
            dt=b[0]-a[0]
            if dt<=0 or dt>0.7: continue
            for i in range(n):
                x,y=a[5+7*i:12+7*i],b[5+7*i:12+7*i]
                if len(x)<7 or len(y)<7 or any(not isinstance(q,(int,float)) for q in x+y): continue
                if math.hypot(y[5]-x[5],y[6]-x[6])>40: continue
                dist=math.hypot(x[0],x[1]); 
                if dist<25 or dist>500: continue
                if x[3]<8: k='told to go slow or wait'
                else: k=D.get(int(x[4]),'?')
                s=A[k]; s[0]+=dt; s[1]+=dt*x[2]; s[2]+=dt*x[3]; s[3]+=dt*a[1]
                if int(x[4])==0 and x[3]-x[2]>5 and x[2]>3: acc[min(150,int(x[2]*3.6//25)*25)].append((y[2]-x[2])/dt)
for k,s in sorted(A.items(),key=lambda q:-q[1][0]): print(f'{k:26s} {s[0]:6.0f} car-seconds  drives {s[1]/s[0]*3.6:4.0f} km/h, asked {s[2]/s[0]*3.6:4.0f}, suspect {s[3]/s[0]*3.6:4.0f}')
print('free road, wants to go 18+ km/h faster: how hard does it accelerate (m/s2)')
for k in sorted(acc): v=sorted(acc[k]); print(f'  at {k}-{k+25} km/h: n {len(v):4d} median {v[len(v)//2]:5.2f}  best quarter {v[3*len(v)//4]:5.2f}  slows down although it wants more: {100*sum(q<-0.5 for q in v)//len(v)} %')
