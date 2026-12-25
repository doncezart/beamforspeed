# Police among civilian cars, on the recorded drives. Usage: civ.sh "name|CIV=2 MOD=..." ...   CIV=0 none, 1 = police do not know, 2 = they know
T=$(mktemp -d)
for v in "$@"; do n="${v%%|*}"; for i in 1 2 3 4 5; do (env ${v#*|} timeout 100 python dev_tests/run_lua.py dev_tests/fast_sim.lua $i > "$T/$n.$i" 2>&1) & done; done; wait
for v in "$@"; do n="${v%%|*}"; python - "$n" "$T" <<'P'
import sys,re
n,T=sys.argv[1:]; o=[0]*6; sec=0; near=0
for i in range(1,6):
    s=open(f"{T}/{n}.{i}").read()
    m=re.search(r'(\d+) s  off the road\s+(\d+) \(fast\s+(\d+)\)  spins (\d+).*?within 40 m\s+(\d+)',s)
    if not m: print(n,i,s[-300:]); continue
    t=int(m[1]); sec+=t; o[0]+=int(m[2]); o[1]+=int(m[3]); o[2]+=int(m[4]); near+=t*int(m[5])
    c=re.search(r'police: (\d+), hard (\d+)',s)
    if c: o[3]+=int(c[1]); o[4]+=int(c[2])
print(f"{n:14} off the road {o[0]:3} (fast {o[1]:3})  spins {o[2]:3}  civilians hit {o[3]:3} (hard {o[4]:3})  within 40 m {near/max(1,sec):.0f} %")
P
done; rm -r "$T"
