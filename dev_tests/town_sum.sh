#!/bin/bash
# Averages of town_all.sh per suspect. Usage: town_sum.sh <seeds>
bash dev_tests/town_all.sh ${1:-4} | python dev_tests/town_sum.py
