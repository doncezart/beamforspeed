"""The roads of a level the way the game itself joins them: takes the road objects out of the level and lets the game's own map.lua build the graph.
Usage: python make_roads.py <level zip> <out.lua> [work folder]     Reads the game folder, writes only out.lua and two files in the work folder"""
import zipfile, json, sys, os, subprocess, tempfile
Z = zipfile.ZipFile(sys.argv[1]); out = os.path.abspath(sys.argv[2]); work = sys.argv[3] if len(sys.argv) > 3 else tempfile.mkdtemp()
def lua(v):
    if isinstance(v, bool): return "true" if v else "false"
    if isinstance(v, (int, float)): return repr(v)
    if isinstance(v, str): return json.dumps(v)
    if isinstance(v, list): return "{" + ",".join(lua(x) for x in v) + "}"
    if isinstance(v, dict): return "{" + ",".join("[%s]=%s" % (lua(k), lua(x)) for k, x in v.items()) + "}"
    return "nil"
roads, points, text = [], [], "nil"
keep = ("name", "drivability", "gatedRoad", "type", "oneWay", "speedLimit", "flipDirection", "autoJunction", "autoLanes", "lanesLeft", "lanesRight", "improvedSpline", "looped", "startTangent", "endTangent", "nodes")
for n in Z.namelist():
    if n.endswith("items.level.json"):
        for l in Z.read(n).decode("utf-8", "replace").splitlines():
            if '"DecalRoad"' in l:
                o = json.loads(l)
                if float(o.get("drivability") or 0) > 0: roads.append({k: o[k] for k in keep if k in o})
            elif '"BeamNGWaypoint"' in l:
                o = json.loads(l)
                if o.get("name") and not o.get("excludeFromMap"): points.append({"name": o["name"], "position": o["position"], "scale": o.get("scale", [1, 1, 1])})
    elif n.endswith("/map.json"): text = json.dumps(Z.read(n).decode("utf-8", "replace"))
inp = os.path.join(work, "roads_in.lua")
with open(inp, "w", newline="\n") as f: f.write("return {roads=%s,points=%s,json=%s}\n" % (lua(roads), lua(points), text))
print(len(roads), "roads,", len(points), "waypoints")
here = os.path.dirname(os.path.abspath(__file__))
sys.exit(subprocess.call([sys.executable, os.path.join(here, "run_lua.py"), os.path.join(here, "make_roads.lua"), inp, out], timeout=120))
