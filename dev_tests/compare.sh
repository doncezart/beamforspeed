#!/bin/bash
# New against old driving in the town chases. Usage: compare.sh <seeds> <folder of the old version> <result file>
bash dev_tests/town_sum.sh $1 > "$3" 2>&1
[ -n "$2" ] && { echo "--- old"; MOD="$2" bash dev_tests/town_sum.sh $1; } >> "$3" 2>&1
true
