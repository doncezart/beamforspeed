-- Jams, obstacles and bumps: the real traffic.lua on the real roads of east_coast_usa (roads_east.lua, made by make_roads.py), with real cars that are honest:
-- they are steered by the same orders through a copy of the game's rules (ai.lua "slotTraffic", arcade gearbox: the brake pedal of a car that stands is reverse),
-- need time to start, swing wide, slide, push each other and get damaged.
-- Run: python dev_tests/run_lua.py dev_tests/traffic_jam_test.lua [part] [seed] [minutes]     part = all, drive, obstacles, bump, keep, after (a chase)
-- The stand-in for the game is the first part of traffic_city_test.lua.
local PART, SEED, MINUTES = arg and arg[1] or 'all', tonumber(arg and arg[2] or nil) or 1, tonumber(arg and arg[3] or nil) or 6
local f = assert(io.open('dev_tests/traffic_city_test.lua', 'rb'))
local head = f:read('*a'):gsub('\r', '') f:close()
head = head:sub(1, assert(head:find('local disk, lent\n', 1, true)) - 1)
f = assert(io.open('dev_tests/traffic_jam_part.lua', 'rb'))
local rest = f:read('*a'):gsub('\r', '') f:close()
arg = {PART, SEED, MINUTES}
assert(loadstring(head .. '\n' .. rest, '=jam'))()
