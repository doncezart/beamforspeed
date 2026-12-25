#!/bin/bash
# Several versions of the driving next to each other. Usage: variants.sh <seeds> "name|ENV=x ENV=y" ...   (env WITH as in town_sim.lua)
T=$(mktemp -d); export SEEDS=$1 T; shift
for v in "$@"; do for s in ${WHO:-drive1 drive2 drive3 circler turner runner town}; do echo "$v~$s"; done; done | xargs -P 8 -d '\n' -I{} bash -c 'a="{}"; v="${a%%~*}"; s="${a##*~}"; env ${v#*|} python dev_tests/run_lua.py dev_tests/town_sim.lua $s > "$T/${v%%|*}.$s" 2>&1'
for v in "$@"; do n="${v%%|*}"; echo "== $n"; cat "$T/$n".* | python dev_tests/town_sum.py | grep -E "$ROWS"; done; rm -r "$T"
