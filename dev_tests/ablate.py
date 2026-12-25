"""Switches one change off at a time and counts what gets hit, to find which change is to blame. Usage: ablate.py [seeds]"""
import os, shutil, subprocess, sys, re, tempfile, concurrent.futures as cf
T = tempfile.mkdtemp(prefix="abl_"); L = "lua/ge/extensions/policecommand/lib/"; D = "lua/vehicle/extensions/policecommand/driverCore.lua"
OLD = sys.argv[2] if len(sys.argv) > 2 else None
R = "      if along > 0.7 and speed > u.speed - 5 and speed > 3 and not u.turning then return end -- driving along with it\n"
SUS = "if not contact and u.kind ~= 'ram' and u.kind ~= 'pit' and suspect.x then"
A = (L+"tactics.lua", R, "      if along > 0.3 and speed > 3 and not u.turning then return end\n")
B = (L+"tactics.lua", R, "      if (along > -0.3 and speed > 3 or speed > 8 and d2 < 144) and not u.turning then return end\n")
S = (L+"tactics.lua", SUS, "if not contact and (u.solo or u.turning or suspect.speed < 3) and suspect.x then")
SM = (L+"tactics.lua", SUS, "if false then")
X = {"as it is": [], "A": [A], "B": [B], "suspect less": [S], "A + suspect less": [A, S], "B + suspect less": [B, S], "B + never suspect": [B, SM]}
if OLD: X["old driver"] = "driver"
def run(name, who):
    d = os.path.join(T, re.sub(r"\W", "_", name))
    r = subprocess.run([sys.executable, "dev_tests/run_lua.py", os.path.join(d, "sim.lua"), sys.argv[1]], env={**os.environ, "SUSPECT": who, "LOG": "1"}, capture_output=True, text=True).stdout
    own = [m for m in re.findall(r"POLE.*touched a car ([\d.]+) s", r)]
    return name, len(own), sum(float(o) >= 3 for o in own), r.count("CRASH"), "ERROR" in r
for name, edits in X.items():
    d = os.path.join(T, re.sub(r"\W", "_", name)); shutil.copytree("policecommand", os.path.join(d, "policecommand"))
    if edits == "driver": shutil.copy(os.path.join(OLD, D), os.path.join(d, "policecommand", D)); edits = []
    for f, a, b in edits:
        p = os.path.join(d, "policecommand", f); s = open(p, encoding="utf-8").read(); assert s.count(a) == 1, (name, s.count(a)); open(p, "w", encoding="utf-8", newline="\n").write(s.replace(a, b))
    s = open("dev_tests/chase_sim.lua", encoding="utf-8").read().replace("'policecommand/lua/", "'%s/policecommand/lua/" % d.replace("\\", "/")).replace(";policecommand/lua/", ";%s/policecommand/lua/" % d.replace("\\", "/"))
    open(os.path.join(d, "sim.lua"), "w", encoding="utf-8").write(s)
tot = {}
with cf.ThreadPoolExecutor(10) as ex:
    for n, a, b, c, e in ex.map(lambda q: run(*q), [(n, w) for n in X for w in ("steady", "weaver", "corner cutter", "stop and go", "reverser", "fast")]):
        t = tot.setdefault(n, [0, 0, 0, False]); t[0] += a; t[1] += b; t[2] += c; t[3] |= e
for n, t in tot.items(): print(f"{n:20s} poles {t[0]:4d}, own fault {t[1]:4d}, police crashes {t[2]:3d}{'  ERROR' if t[3] else ''}")
shutil.rmtree(T)
