-- The drunk driver who does not want to stop, on the real roads: the simulation of events_chase.lua with one ordinary car instead of the convoy.
-- Run: python dev_tests/run_lua.py dev_tests/drunk_chase.lua [ram|block|follow|beside|nothing]   env RUNS, SEED, LOG=1, TRACE=1
local f = assert(io.open('dev_tests/events_chase.lua', 'rb'))
local s = f:read('*a'):gsub('\r', '') f:close()
local function swap(a, b) local i, j = s:find(a, 1, true) assert(i, 'not found: ' .. a) s = s:sub(1, i - 1) .. b .. s:sub(j + 1) end
swap("  guard = {weight = 1900,", "  plain = {weight = 1450, hp = 150, length = 4.6, width = 1.85, lf = 1.25, lr = 1.4, mu = 0.95, lag = 0.05, stiff = 11, lock = 0.6, late = 2},\n  guard = {weight = 1900,")
swap("  local T, parked, nextKey = {}, {}, 0\n", "  local T, parked, nextKey = {}, {truck = {key = 'k99', id = 77, s = 130, v = 12, kind = 'civil', what = 'plain', length = 4.6, width = 1.85, z = 0}}, 0\n")
swap("kind = 'civil', length = 4.6, width = 1.85, z = 0} end\n", "kind = 'racer', length = 4.6, width = 1.85, z = 0} end\n")
swap("rules.RULES[kind].bank and 9001 or nil", "nil")
swap("x + 1100, y + 100", "x + 400, y + 100")
swap("local info = E.info() info = info and info.events[1]\n", "local info = E.info() info = info and info.events[1]\n        if info then info = {phase = info.phase == 'hunt' and 'flee' or info.phase} end\n")
swap("    local e = E.info().events[1]\n    if e and (e.phase", "    local e = E.info().events[1]\n    if e then e = {phase = e.phase == 'hunt' and 'flee' or e.phase} end\n    if e and (e.phase")
swap("ipairs(rules.TIERS)", "ipairs({'drunk'})")
swap("rules.RULES[kind].bags", "r.bags")
swap("    for _ = 1, 10 / DT do truck:step() end\n", "    for _ = 1, 6 / DT do truck:step() end\n    x0, y0 = truck.x, truck.y -- he may roll out first\n    for _ = 1, 60 / DT do truck:step() end\n")
if os.getenv('LOG') then swap("'  IT DRIVES ON'", "'  IT DRIVES ON ' .. r.creeps") end
s = s:gsub("%(r%.creeps or 0%) > 1", "(r.creeps or 0) > 3") -- he rolls out from walking pace
assert(loadstring(s, '=drunk'))(...)
