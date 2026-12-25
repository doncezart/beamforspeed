#!/bin/bash
# Runs all Snowy Mountain chases, two at a time. Usage: town_all.sh [seeds]   env MOD, DRIVER, GRIP, WITH (see town_sim.lua)
T=$(mktemp -d); export SEEDS=${1:-1} T
printf '%s\n' drive1 drive2 drive3 circler turner runner town | xargs -P 2 -I{} sh -c 'python dev_tests/run_lua.py dev_tests/town_sim.lua {} > "$T/{}" 2>&1'
cat "$T"/*; rm -r "$T"
