"""Solid things beside the roads of a level (trees, rocks, poles, guard rails), for dev_tests/race_drive_test.lua. usage: make_things.py <level zip> <roads.lua> <out.lua>"""
import zipfile,json,collections,math,re,sys
Z=zipfile.ZipFile(sys.argv[1])
t=open(sys.argv[2]).read(); i=t.index('links={')
N=dict((m[0],tuple(map(float,m[1:]))) for m in re.findall(r'\["([^"]+)"\]=\{([-\d.]+),([-\d.]+),([-\d.]+),([\d.]+)\}',t[:i]))
L=[(a,b) for a,b,d in re.findall(r'\{"([^"]+)","([^"]+)",([\d.]+),',t[i:]) if float(d)>=0.5]
G=collections.defaultdict(list)
for a,b in L:
    p,q=N[a],N[b]
    for gx in range(int(min(p[0],q[0])//40)-1,int(max(p[0],q[0])//40)+2):
        for gy in range(int(min(p[1],q[1])//40)-1,int(max(p[1],q[1])//40)+2): G[gx,gy].append((p,q))
def over(x,y,z):
    best=99
    for p,q in G.get((int(x//40),int(y//40)),()):
        ex,ey=q[0]-p[0],q[1]-p[1]; k=max(0,min(1,((x-p[0])*ex+(y-p[1])*ey)/max(1e-6,ex*ex+ey*ey)))
        if abs(p[2]+(q[2]-p[2])*k-z)>4: continue
        best=min(best,math.hypot(p[0]+ex*k-x,p[1]+ey*k-y)-p[3]-(q[3]-p[3])*k)
    return best
def size(n):
    n=n.lower()
    if 'guardrail' in n: return 0.15 if 'post' in n else 0
    if any(w in n for w in('bush','fern','clover','group','blocker','wall','low','branches','plant','dais','grass','small_forest','flower')): return None
    if n.startswith('tree_') : return 0.4 if 'large' in n or 'oak' in n else 0.25
    if 'rock_big' in n: return 2.0
    if 'rock_medium' in n: return 0.9
    if 'rock_01_a_large' in n: return 0.9
    if 'pole' in n: return 0.2
    if 'fence' in n: return 0.6
    if 'bollard' in n or n.startswith('sign_') : return None
    return None
out=[];rails=[];hist=collections.Counter()
def take(name,p,o):
    r=size(name)
    if r is None: return
    d=over(p[0],p[1],p[2])
    if r==0:
        if d<8: rails.append((p,o))
        return
    if d<8: out.append((p[0],p[1],r)); hist[(name[:22],math.floor(d))]+=1
for n in Z.namelist():
    if '.forest' in n and n.endswith('.json'):
        for l in Z.read(n).decode('utf8','replace').splitlines():
            try:o=json.loads(l)
            except: continue
            if o.get('pos'): take(o.get('type') or '',o['pos'],o)
    elif n.endswith('items.level.json'):
        for l in Z.read(n).decode('utf8','replace').splitlines():
            if '"TSStatic"' in l:
                o=json.loads(l)
                if o.get('position'): take(o.get('shapeName','').split('/')[-1],o['position'],o)
posts=[(x,y) for x,y,r in out if r==0.15]
segs=[]; S=collections.defaultdict(list)
for k,(x,y) in enumerate(posts): S[int(x//5),int(y//5)].append(k)
done=set()
for k,(x,y) in enumerate(posts):
    near=[]
    for a in(-1,0,1):
        for b in(-1,0,1):
            for j in S[int(x//5)+a,int(y//5)+b]:
                if j!=k: near.append((math.dist(posts[j],(x,y)),j))
    near.sort()
    for d,j in near[:2]:
        if 0.3<d<5 and (min(j,k),max(j,k)) not in done: done.add((min(j,k),max(j,k))); segs.append((x,y,*posts[j]))
print('posts',len(posts),'pieces of rail',len(segs),'other things',len(out)-len(posts),'inside a road',[k for k in hist if k[1]<0])
with open(sys.argv[3],'w',newline='\n') as f:
    f.write('-- made by make_things.py: round things {x, y, radius} and guard rails {x1, y1, x2, y2} beside the roads of the level\nreturn {\nround={')
    f.write(','.join('{%.1f,%.1f,%.2g}'%o for o in out if o[2]!=0.15)); f.write('},\nrails={'); f.write(','.join('{%.1f,%.1f,%.1f,%.1f}'%s for s in segs)); f.write('}}\n')
