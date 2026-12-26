-- One challenge for every rival with a name (lib/rivals.lua) through races.challenge() and races.outcome(), on the real roads: he is brought, races, the end is told
-- once, nothing is paid here, and his car goes home. Then every other way it can end. The world is that of race_drive_test.lua, with an empty road.
-- Run: python dev_tests/run_lua.py dev_tests/race_challenge_test.lua
CHALLENGE = true
do local n = function() end package.loaded['policecommand/lua/ge/extensions/beamforspeed/wayline'] = {show = n, update = n, draw = n, hide = n} package.loaded['policecommand/lua/ge/extensions/beamforspeed/finishline'] = {show = n, update = n, draw = n, hide = n, remove = n} end -- carcard_test.lua looks at the gate
dofile('dev_tests/race_drive_test.lua')
