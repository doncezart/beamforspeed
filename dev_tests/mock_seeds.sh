# The simulated game with different dice: bash dev_tests/mock_seeds.sh [first seed]. Two parts x 4 seeds, all at once, about a minute.
# Whatever depends on luck (lines "luck" and "none") has to happen in at least half of the runs that show it, everything else in all of them.
a=${1:-1}; o=$(mktemp -d)
for s in $a $((a+1)) $((a+2)) $((a+3)); do for p in 1 heat; do PART=$p SEED=$s timeout 140 python dev_tests/run_lua.py dev_tests/seed_mock.lua > "$o/$p.$s" 2>&1 & done; done; wait
grep -h "^FAIL\|rror:" "$o"/* | cut -c1-200; echo "finished without a failure: $(grep -l '^RESULT: all ok' "$o"/* | wc -l) of 8"
cat "$o"/* | grep "^luck\|^none" | sed 's/[0-9][0-9]*/N/g; s/^\(....\)  /\1|/' | sort | uniq -c | cut -c1-120
echo "side attacks $(cat "$o"/heat.* | grep -c 'comes in from the side'), strips $(cat "$o"/heat.* | grep -c 'has a spike strip')"
