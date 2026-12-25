#!/bin/bash
# Runs every escaping driver two at a time and adds the results up. Usage: chase_all.sh <seeds> [gentle] [blind]
T=$(mktemp -d)
i=0; for n in steady weaver "corner cutter" "stop and go" reverser fast; do SUSPECT="$n" python dev_tests/run_lua.py dev_tests/chase_sim.lua "$@" > "$T/${n// /_}" & i=$((i+1)); [ $((i % 2)) = 0 ] && wait; done; wait
cat "$T"/* | grep -E "PIT hits [0-9]+$" > "$T/rows"; [ -n "$SHOW" ] && cat "$T/rows"
grep -hE "ERROR|^calm" "$T"/* | sort -u
cat "$T"/* | grep ^TOTAL | sed -E 's/[^0-9. ]//g' | awk '{n+=$1;p+=$2;if($3>w)w=$3;c+=$4;if($5>f)f=$5;h+=$6} END {printf "%s chases: %d pole hits (worst %d km/h), %d police crashes, longest freeze %.1f s, %d PIT hits\n",n,p,w,c,f,h}'
awk '{for(i=1;i<=NF;i++){if($i=="box")b+=$(i+1);if($i=="press")p+=$(i+1);if($i=="pin")q+=$(i+1);if($i=="pit")t+=$(i+1);if($i=="ram")r+=$(i+1)}} END {print "plays: box "b", press "p", pin "q", pit "t", ram "r}' "$T/rows"
rm -r "$T"
