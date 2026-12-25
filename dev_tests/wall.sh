#!/bin/bash
# How fast do the pursuers get past their own roadblock? Usage: wall.sh <seeds> "name|MOD=path" ...
T=$(mktemp -d); export SEEDS=$1 T WITH=wall NOARREST=1; shift
for v in "$@"; do for s in drive1 drive2 drive3 circler runner town; do echo "$v~$s"; done; done | xargs -P 6 -d '\n' -I{} bash -c 'a="{}"; v="${a%%~*}"; s="${a##*~}"; env ${v#*|} python dev_tests/run_lua.py dev_tests/town_sim.lua $s > "$T/${v%%|*}.$s" 2>&1'
for v in "$@"; do n="${v%%|*}"; grep -h ERROR "$T/$n".* | head -2; grep -h '^PAST' "$T/$n".* | awk -F';' -v n="$n" '{k+=$2;a+=$3;l+=$4;s+=$5;b+=$6} END {if(k) printf "%-5s %d passages: %.0f km/h on average, slowest moment %.0f km/h, %d did not get past in 12 s, %d bumps into it\n",n,k,a/k,l/k,s,b; else print n " none"}'; done; rm -r "$T"
