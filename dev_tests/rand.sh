# random roads, four parts at once: rand.sh <roads per part> [other version of the mod]
for k in 0 1 2 3; do (MOD="${2:-policecommand}" LIST=1 python dev_tests/run_lua.py dev_tests/suspect_random.lua $((k*$1+1)) $((k*$1+$1)) > "$TEMP/r$k.txt" 2>&1) & done; wait
cat "$TEMP"/r[0-3].txt | awk '/runs/{r+=$1;t+=$3;s+=$8;c+=$12;h+=$16;z+=$1*$19} /ERROR|stack/{print} /^[0-9]+:/{for(i=1;i<=NF;i++)if($i!~/:0$/)b=b" "$i} END{printf "%d roads, %d through, touched something on %d (%d touches, %d hard), %.1f s\n%s\n",r,t,s,c,h,z/r,b}'
