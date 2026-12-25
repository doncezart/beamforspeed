import re,sys,collections
n=[0]*9; by=collections.Counter(); cnt=collections.Counter()
for f in sys.argv[2:]:
    s=open(f,encoding='utf-8',errors='replace').read()
    m=re.search(r'TAPS ([\d.]+) a minute.*loses ([\d.]+) m/s.*close for (\d+)',s); a=re.search(r'off the road +(\d+) \(fast +(\d+)\) +spins (\d+) +lost (\d+) of (\d+) +within 40 m +(\d+) % +gap +(\d+)',s)
    if not m or not a: print(sys.argv[1],'FAILED',f,s[-300:]); continue
    c=float(m[3]); n[0]+=float(m[1])*c/60; n[1]+=float(m[2])*c; n[2]+=c
    for i in range(3): n[3+i]+=int(a[i+1])
    n[6]+=int(a[6])/4; n[7]+=int(a[7])/4; n[8]+=int(a[5])
    for q in re.finditer(r'^ +([\d.]+) s +(\d+) x  (.*)$',s,re.M): by[q[3]]+=float(q[1]); cnt[q[3].split(' / ')[0]]+=float(q[1])
print(f"{sys.argv[1]:10} brakes needlessly {n[0]/n[2]*60:.1f}/min, {n[1]/n[2]:.2f} m/s slower, close {n[2]:.0f} s | off road {n[3]} fast {n[4]} spins {n[5]} | <40 m {n[6]:.0f} % gap {n[7]:.0f} replaced {n[8]} |",', '.join(f'{k} {v:.0f} s' for k,v in cnt.most_common(5)))
