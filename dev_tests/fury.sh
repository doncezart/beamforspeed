#!/bin/bash
# Like variants.sh with fury_sim.lua. Usage: fury.sh <seeds> "name|ENV=x" ...   (env WHO, WITH, ALLROWS=1)
T=$(mktemp -d); export SEEDS=$1 T; shift
for v in "$@"; do for s in ${WHO:-drive1 drive2 circler turner runner}; do echo "$v~$s"; done; done | xargs -P 8 -d '\n' -I{} bash -c 'a="{}"; v="${a%%~*}"; s="${a##*~}"; env ${v#*|} python dev_tests/run_lua.py dev_tests/fury_sim.lua $s > "$T/${v%%|*}.$s" 2>&1'
for v in "$@"; do n="${v%%|*}"; cat "$T/$n".* | python dev_tests/fury_sum.py "$n" | grep -E "${ROWS:-.}"; [ -n "$BY" ] && grep -h FURY "$T/$n".* | sed 's/.*pits/pits/' | head -$BY; done; rm -r "$T"
