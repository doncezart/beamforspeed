-- Racers come across the player's way, on the real roads. Run: python dev_tests/run_lua.py dev_tests/meet_racers_test.lua [seed]
-- Five minutes at 130 km/h. By chance alone the last racer near him was 50 s ago on average, and up to 200 s
local env, was, met, wait = os.getenv, print, nil, nil
os.getenv = function(k) return k == 'HOUSES' and '1' or k == 'SPEED' and '36' or env(k) end
print = function(...)
  local m, w = tostring((...)):match('RACERS.-met (%d+) times.-the last one ([%d.]+) s ago')
  if m then met, wait = tonumber(m), tonumber(w) end
end
arg = {'drive', arg and arg[1] or 3, 5}
local ok, e = pcall(dofile, 'dev_tests/traffic_jam_test.lua')
print = was
ok = ok and met and met >= 2 and wait < 55
print(string.format('  %s  met %s racers in 5 minutes, the last one %s s ago on average', ok and 'ok   ' or 'FAIL', tostring(met or e), tostring(wait)))
if not ok then error('failed', 0) end
print('1 ok, 0 failed')
