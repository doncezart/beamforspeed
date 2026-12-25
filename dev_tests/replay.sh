#!/bin/bash
# Turns recordings into Lua tables and replays them. Usage: replay.sh <temp folder> <recording.json> ...
T=$1; shift; mkdir -p "$T"
python -I - "$T" "$@" <<'PY'
import json,sys,os
for f in sys.argv[2:]:
    d=json.load(open(f)); t=d['tries'][0]
    open(os.path.join(sys.argv[1],os.path.basename(f)+'.lua'),'w').write("return {name='%s',rows={%s}}"%(os.path.basename(f)[-11:-5],','.join('{'+','.join(repr(float(v)) for v in r)+'}' for r in t['trace'])))
PY
python dev_tests/run_lua.py dev_tests/replay.lua "$T"/*.lua
