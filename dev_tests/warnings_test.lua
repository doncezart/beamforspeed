-- The warnings: which sound when, what the circle shows, the words at the top. run_lua.py dev_tests/warnings_test.lua
local W = dofile((os.getenv('MOD') or 'policecommand') .. '/lua/ge/extensions/policecommand/lib/warnings.lua')
local bad = 0
local function check(name, ok, more) if not ok then bad = bad + 1 end print((ok and 'ok   ' or 'FAIL ') .. name .. (more and '  (' .. tostring(more) .. ')' or '')) end
local function files() local f = {}; for _, n in ipairs({'side', 'spikes', 'emp_hit', 'grapple', 'grapple_throw', 'net_on', 'net_off'}) do f[n] = true end for i = 1, 6 do f['emp_' .. i] = true end  return f end
local have = files()
for n in pairs(have) do local f = io.open('policecommand/art/sound/policecommand_fx/' .. n .. '.ogg', 'rb'); check('file ' .. n, f ~= nil); if f then f:close() end end
local function new() local log = {}; local w = W.new(function(n) assert(have[n], 'no such sound: ' .. n); log[#log + 1] = n end) return w, log end
local function sus() return {x = 0, y = 0, dx = 0, dy = 1, speed = 30, length = 4.6} end
local function count(log, what) local n = 0 for _, x in ipairs(log) do if x:find(what) then n = n + 1 end end return n end

do -- lining up, cutting in: only the circle shows it, no sound
  local w, log = new(); local u = {id = 1, s = -13, l = 0, x = 0, y = -13, length = 4.8, strike = {kind = 'ram', phase = 'line up'}}
  local S = {suspect = sus(), units = {u}, heat = 5}; local l
  for i = 1, 240 do u.s = -13 + 8 * i / 240; u.y = u.s; l = w:update(1 / 60, S) end
  check('level rises to almost 1', l[1].level > 0.9 and l[1].kind == 'ram', l[1].level); u.strike.phase = 'strike'; for _ = 1, 60 do w:update(1 / 60, S) end
  u.strike, u.solo, u.s, u.y = nil, {job = 'block'}, 40, 40; l = w:update(1 / 60, S); check('and all of that is silent', #log == 0 and l[1].kind == 'cutoff', #log)
end
do -- the heavy one that comes head-on: announced in time, no sound, over once it is past
  local w, log = new(); local solo = {job = 'ram', line = {}, eta = 12, away = 700, lane = 'left', words = 'Left side'}; local u = {id = 5, s = 700, l = -2, x = -2, y = 700, length = 5, solo = solo, ram = true}
  local S = {suspect = sus(), units = {u}, heat = 10}; local l = w:update(1 / 60, S); check('ram unit: nothing yet 12 s before', #l == 0 and not w.alert)
  solo.eta, solo.away = 7, 420; l = w:update(1 / 60, S); check('ram unit: 7 s before: the words, no sign on the circle', #l == 0 and w.alert.text == 'RAMMER AHEAD', w.alert and w.alert.sub)
  local n = w.alert.n; solo.eta = 2; l = w:update(1 / 60, S); check('ram unit: said once, no sound', w.alert.n == n and #log == 0 and #l == 0)
  solo.passed = 1; l = w:update(1 / 60, S); check('ram unit: past, no mark any more', #l == 0)
end
do -- EMP: charges up, then the hit
  local w, log = new(); local u = {id = 1, s = -16, l = 0, x = 0, y = -16, length = 4.8}; local g = {emp = {unit = u}, stun = 0}
  local S = {suspect = sus(), units = {u}, gadgets = g}
  for i = 1, 180 do u.s = -16 + 11.3 * i / 180 w:update(1 / 60, S) end
  check('charge rises', log[1] == 'emp_1' and log[#log] == 'emp_6' and #log >= 8 and #log <= 11, table.concat(log, ' ')); g.emp, g.stun = nil, 2; w:update(1 / 60, S); check('hit: the sound, no words at the top', log[#log] == 'emp_hit' and not w.alert); local n = #log; for _ = 1, 60 do w:update(1 / 60, S) end; check('only once', #log == n)
end
do -- strips, roadblock, interceptor
  local w, log = new(); local site = {x = 0, y = 400, spikes = true, lane = 1, along = -400, away = 400, eta = 13, cars = {{id = 7}}}; local S = {suspect = sus(), units = {}, sites = {site}}
  local l = w:update(1 / 60, S); check('strip laid: metal at once, words, not yet on the circle', log[1] == 'spikes' and w.alert.text == 'SPIKES AHEAD' and w.alert.sub == 'Right side, 400 m' and #l == 0, w.alert.sub)
  for i = 1, 60 do w:update(1 / 60, S) end; check('one sound for one strip', #log == 1); site.eta, site.away = 4, 120; l = w:update(1 / 60, S); check('on the circle when it is near', l[1] and l[1].kind == 'spikes' and l[1].id == 7 and abs == nil and math.abs(l[1].level - 0.5) < 0.01)
  site.passed = true; check('gone when it is behind', #w:update(1 / 60, S) == 0)
  local b = {x = 0, y = 600, along = -600, away = 600, eta = 20}; S.sites = {b}; w:update(1 / 60, S); check('roadblock far away: nothing yet', #log == 1); b.away, b.eta = 200, 6.6; w:update(1 / 60, S); check('roadblock near: words, no sound', #log == 1 and w.alert.text == 'ROADBLOCK AHEAD')
  local c = {x = 0, y = 150, along = -150, away = 150, eta = 5, kind = 'chaser'}; S.sites = {c}; w:update(1 / 60, S); check('interceptor: words, no sound', #log == 1 and w.alert.text == 'INTERCEPTOR AHEAD')
  local d = {x = 0, y = 200, along = -204, away = 204, eta = 7, shut = true}; w, log = new(); S.sites = {d}; w:update(1 / 60, S); check('closed road: says so in time, and what to do', w.alert and w.alert.text == 'ROAD CLOSED AHEAD' and w.alert.sub == 'Take another road, 200 m', w.alert and w.alert.sub)
end
do -- out of a side road: nothing while it hides
  local w, log = new(); local u = {id = 3, s = 90, l = 40, x = 40, y = 90, solo = {job = 'side', junction = {}}}; local S = {suspect = sus(), units = {u}}
  check('it hides: no hint', #w:update(1 / 60, S) == 0 and #log == 0); u.solo.ready = true; w:update(1 / 60, S); check('it gets ready: the sound, no words yet', #log == 1 and log[1] == 'side' and not w.alert); u.solo.went, u.solo.ram = 1, true; local l = w:update(1 / 60, S); check('it moves off: horn, side and words', log[1] == 'side' and l[1].kind == 'side' and w.alert.text == 'FROM THE RIGHT' and #log == 1)
  u.solo = {job = 'side', junction = {}, went = 1}; w:update(1 / 60, S); check('one that comes at once is heard too', #log == 2)
end
do -- net, heat, lost, caught
  local w, log = new(); local u = {id = 1, s = -8, l = 0, x = 0, y = -8}; local g = {strap = {unit = u, aim = 0.2}, stun = 0}; local S = {suspect = sus(), units = {u}, gadgets = g, heat = 4, lost = false}
  for i = 1, 60 do g.strap.aim = 0.2 + 0.8 * i / 60 w:update(1 / 60, S) end; check('ratchet', count(log, '^grapple$') >= 1 and count(log, '^grapple$') <= 3, count(log, '^grapple$')); g.strap.fly = true; w:update(1 / 60, S); check('thrown: the sound, no words at the top', log[#log] == 'grapple_throw' and not w.alert)
  S.gadgets, S.heat = nil, 5; w:update(1 / 60, S); check('heat goes up: the heat bar shows it, no words', not w.alert); S.lost = true; w:update(1 / 60, S); check('lost', w.alert.text == 'THEY LOST YOU' and w.alert.tone == 'good'); S.lost = false; w:update(1 / 60, S); check('seen again', w.alert.text == 'THEY SEE YOU')
  S.caught = true; check('caught: silence', #w:update(1 / 60, S) == 0); local n = w.n; w:reset(); check('a new chase starts clean, numbers go on', w.alert == nil and w.n == n)
end
print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' FAILED')
