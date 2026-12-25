-- The phone (beamforspeed/phone.lua) and the rules (rulebook.lua): python dev_tests/run_lua.py dev_tests/phone_test.lua
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')
local good, bad = 0, 0
local function check(yes, what) if yes then good = good + 1 else bad = bad + 1 print('  FAIL  ' .. what) end end
local P = dofile('policecommand/lua/ge/extensions/beamforspeed/phone.lua')
local free, rules, chased, busy, car, racer = false, nil, false, nil, true, {100, 0, 0, 900}
local did, led, said = {}, nil, {}
P.start({free = function() return free end, rules = function() return rules end, chased = function() return chased end, busy = function() return busy end, car = function() return car end,
  mechanic = function() return 650, 'Garage' end, call = function(p) did[#did + 1] = 'call' .. p end, place = function(k) return k == 'fuel' and 1234 or nil end, lead = function(k) did[#did + 1] = k end,
  racer = function() if racer then return unpack(racer) end end, guide = function(x, y, z, n) led = x and n or nil end, guiding = function() return led end,
  wanted = function(h) did[#did + 1] = 'heat' .. h end, cars = function() did[#did + 1] = 'cars' end, map = function() did[#did + 1] = 'map' end, say = function(t) said[#said + 1] = t end, ear = function() end})
local function run(s) for _ = 1, s / 0.05 do P.update(0.05) end end
local function tap() check(P.key(true), 'the key is for the phone') run(0.1) P.key(false) run(0.05) end
local function hold() P.key(true) run(0.8) P.key(false) end
local function to(text) for _ = 1, 12 do local f = P.fields() if not f then return end if f.rows[f.at].text == text then return true end tap() end end
check(P.fields() == nil and not P.key(true), 'put away: the action key is not for the phone')
P.press() local f = P.fields()
check(f and f.rows[1].text == 'Call the mechanic' and f.at == 1 and f.rows[1].note:find('%$650'), 'the mechanic is first, with the price')
check(f.rows[2].off and f.rows[2].note == 'None on this map' and f.rows[3].note == '1.2 km', 'no garage: grey; gas station: how far')
for _, r in ipairs(f.rows) do check(r.text ~= 'Start a chase' and r.text ~= 'Another car', 'career: no freeplay rows') end
tap() check(P.fields().at == 3, 'a tap goes on, over the grey one')
hold() check(did[1] == 'fuel' and P.fields() == nil, 'holding takes it and the phone goes away')
P.press() hold() check(did[2] == 'call650', 'the mechanic comes')
P.press() P.key(true) run(0.3) P.key(false) check(#did == 2 and P.isOpen(), 'let go too early: nothing')
P.press() check(not P.isOpen(), 'its key closes it')
chased = true P.press() check(P.fields().rows[1].off and P.fields().rows[1].note == 'Lose the police first', 'no mechanic in a chase') P.press() chased = false
car = false P.press() check(P.fields().rows[1].off, 'on foot there is no car to fetch') P.press() car = true
free, rules, wallet.points = true, 'arcade', true P.press() check(P.fields().rows[1].note:find('^650 pts') and not P.fields().rows[1].note:find('%$'), 'freeplay: points') wallet.points = false
check(to('Start a chase'), 'freeplay: a chase') hold() check(P.fields() and P.fields().title == 'Police' and #P.fields().rows == 5, 'which heat')
check(to('Heat 10'), 'heat 10') hold() check(did[3] == 'heat10' and not P.isOpen(), 'a chase at heat 10')
P.press() check(to('Another car'), 'arcade: another car') P.press()
rules = 'realistic' P.press() check(not to('Another car'), 'realistic: no other car out of thin air') P.press()
P.press() run(13) check(not P.isOpen(), 'forgotten: it goes away') 
P.press() check(to('Find a racer'), 'a racer') hold() run(0.1) check(led == 'A racer', 'directions to them')
racer = {10, 0, 0, 40} run(5) check(led == nil and said[1]:find('There they are'), 'there: directions off')
busy = 'The garage is at work' P.press() check(P.fields().rows[P.fields().at].text == 'Put it away', 'busy: only putting it away') P.press()
P.stop() P.press() check(not P.isOpen(), 'off: nothing')
-- rules
local groups, added = nil, {}
core_input_actionFilter = {createActionTemplate = function(g) groups = g return {'a'} end, setGroup = function() end, addAction = function(f, n, yes) added[#added + 1] = yes end}
local R = dofile('policecommand/lua/ge/extensions/beamforspeed/rulebook.lua')
R.start({file = 'x'}) check(R.mode == 'career' and not R.strict() and #added == 0, 'career: as before') check(R.words('You got away: $500') == 'You got away: $500', 'career: with dollars')
R.start({mode = 'freeplay', rules = 'realistic'}) check(R.free() and R.strict() and added[1] == true and #groups > 4, 'realistic blocks the keys')
for a, b in pairs({['You got away: $1500'] = 'You got away: 1,500 pts', ['Busted: $500 fine'] = 'Busted: 500 pts fine', ['Stop here to repair, $900 for everything'] = 'Stop here to repair, 900 pts for everything', ['Hold {key}: Tyres, $90. Tap for the next'] = 'Hold {key}: Tyres, 90 pts. Tap for the next',
  ['Hold {key} to refuel, $40'] = 'Hold {key} to refuel, 40 pts', ['Push the broken car out of the lane, gently: $120'] = 'Push the broken car out of the lane, gently: 120 pts', ['No dollars here'] = 'No dollars here'}) do check(R.words(a) == b, a .. ' -> ' .. R.words(a)) end
R.start({mode = 'freeplay', rules = 'arcade'}) check(added[2] == false and not R.strict(), 'arcade: open again')
check(R.change('realistic') and R.strict() and added[#added] == true and R.change('arcade') and not R.strict() and added[#added] == false and not R.change('x'), 'changed on the way')
R.start({mode = 'freeplay', rules = 'realistic'}) R.stop() check(added[#added] == false and R.mode == 'career', 'leaving gives the keys back')
print(good .. ' ok, ' .. bad .. ' failed') if bad > 0 then error('failed') end
