# Needless braking close behind the player, on the last recorded run cut into 4 pieces that run at the same time (world_runh.lua).
# Usage: tap.sh "name|MOD=path CARS=5" ...
D=$(mktemp -d); export D
for v in "$@"; do for i in 1 2 3 4; do echo "$v~$i"; done; done | xargs -P 8 -d '\n' -I{} bash -c 'a="{}"; v="${a%%~*}"; i="${a##*~}"; env WORLD=runh TAP=1 ${v#*|} timeout 170 python dev_tests/run_lua.py dev_tests/fast_sim.lua $i > "$D/${v%%|*}.$i" 2>&1'
for v in "$@"; do n="${v%%|*}"; python dev_tests/tap_sum.py "$n" "$D/$n".*; done; rm -r "$D"
