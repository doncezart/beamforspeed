#!/bin/bash
# The player stands in the road at five places: how does the traffic get past him? Usage: flow_me.sh <mod folder>...    env N, TIME
i=0
while read -r me; do i=$((i+1)); for m in "$@"; do
  ( r=$(ME=$me MOD=$m N=${N:-60} TIME=${TIME:-140} REACH=260 AT=${me%%,*},$(echo $me | cut -d, -f2) timeout 80 python dev_tests/run_lua.py dev_tests/flow_sim.lua 2>&1 | grep 'came to\|ERROR' | cut -c1-230); echo "$i $(basename $m) $r" ) &
done; done <<'P'
775.70,-398.36,-0.069,0.998
777.70,-398.22,-0.069,0.998
773.85,-398.49,-0.069,0.998
775.20,-398.36,0.998,0.069
P
wait
