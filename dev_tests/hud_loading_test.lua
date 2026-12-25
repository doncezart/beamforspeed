-- beamforspeed/loading.lua against a small stand-in for the game: every way out, and that keys, car and sound come back each time.
-- Run: python dev_tests/run_lua.py dev_tests/hud_loading_test.lua      It does not prove that the real game shows the page.
local PATH = 'policecommand/lua/ge/extensions/beamforspeed/loading.lua'
local good, bad = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and '  ok    ' or '  FAIL  ') .. text) end
local now, lines, sent, blocked, groups, cars, frozen, params, player, loadingMap, answer, broken = 0
os.clockhp = function() return now end
log = function(level, _, text) lines[#lines + 1] = level .. ' ' .. text end
local function fail(name) if broken[name] then error('broken: ' .. name) end end
local L
local function world()
  now, lines, sent, blocked, groups, cars, frozen, params, player, loadingMap, answer, broken = 0, {}, {}, {}, {}, {}, {}, {}, 11, false, true, {}
  getPlayerVehicle = function() fail('player') return cars[player] end
  getObjectByID = function(id) return cars[id] end
  for _, id in ipairs({11, 12}) do
    cars[id] = {getID = function() return id end, queueLuaCommand = function(_, t)
      assert(loadstring(t)) if t:find('setFreeze%(1%)') then frozen[id] = true elseif t:find('setFreeze%(0%)') then frozen[id] = nil end
    end}
  end
  core_input_actions = {getActiveActions = function() fail('actions') return {accelerate = {}, toggleMenues = {}, beamforspeed_nitrous = {}, quit = {}, customModifier1 = {}, lua_reload = {}} end}
  core_input_actionFilter = {setGroup = function(n, t) fail('setGroup') groups[n] = t end, getGroup = function(n) return groups[n] end,
    addAction = function(_, n, on) fail(on and 'block' or 'unblock') blocked[n] = on or nil end}
  SFXSystem = {setGlobalParameter = function(k, v) fail('sound') params[k] = v end}
  core_gamestate = {loading = function() return loadingMap end}
  core_levels = {getLevelByName = function() fail('level') return {previews = {'/levels/italy/a.jpg'}} end}
  getCurrentLevelIdentifier = function() return 'italy' end
  guihooks = {trigger = function(event, d)
    fail('trigger')
    assert(event == 'BeamForSpeedLoading')
    local copy = {} for k, v in pairs(d) do copy[k] = v end
    copy.steps = {} for i, s in ipairs(d.steps or {}) do copy.steps[i] = s.state .. ':' .. s.text end
    sent[#sent + 1] = copy
    if answer and d.on then L.pending = d.n end
  end}
  extensions = nil
  beamforspeed_loading = nil
  L = dofile(PATH)
  beamforspeed_loading = L
end
local function run(s, dt) -- the game's frames; the page answers between two of them
  dt = dt or 0.05
  for _ = 1, math.floor(s / dt + 0.5) do now = now + dt L.onUpdate(dt) if L.pending then local n = L.pending L.pending = nil L.heard(n) end end
end
local function free() return not next(blocked) and not next(frozen) and (params.g_GameLoading or 0) == 0 and not L.isUp() end
local function warned(text) for _, l in ipairs(lines) do if l:find(text, 1, true) then return true end end return false end

print('Up, on, away')
world() run(0.1)
check(L.isUp() == false and not L.covered() and sent[#sent].on == false, 'nothing is up, and an old page is told so')
check(L.show('Building the city') and L.isUp() and not L.covered(), 'show: up, but not covered before the page has answered')
check(blocked.beamForSpeedLoading and frozen[11] and params.g_GameLoading == 1, 'keys blocked, car held, sound down')
local has = {} for _, n in ipairs(groups.beamForSpeedLoading) do has[n] = true end
check(has.accelerate and has.toggleMenues and has.beamforspeed_nitrous and not has.quit and not has.customModifier1 and not has.lua_reload, 'all the keys of the game, but not quit and reload')
run(0.1) check(not L.covered(), 'the page fades in') run(0.6) check(L.covered(), 'then it covers everything')
check(sent[#sent].title == 'Building the city' and sent[#sent].image == '/levels/italy/a.jpg' and #sent[#sent].tip > 10, 'title, picture of the map, a tip')
local steps = {{text = 'Roads', state = 'now'}, {text = 'Traffic', state = 'next'}}
L.set(0.3, 'Reading the roads', steps) local d = sent[#sent]
check(d.part == 0.3 and d.text == 'Reading the roads' and d.steps[1] == 'now:Roads' and d.steps[2] == 'next:Traffic', 'set is sent at once')
local n = #sent for _ = 1, 50 do L.set(0.3, 'Reading the roads', steps) end check(#sent == n, 'the same again sends nothing')
steps[1].state, steps[2].state = 'done', 'now' L.set(0.2, 'Traffic: 1 of 12', steps) d = sent[#sent]
check(d.steps[1] == 'done:Roads' and d.part == 0.3, 'his table may be used again, and the bar never goes back')
L.set(0 / 0, nil, 'x') L.set('rubbish') L.set(7) run(0.6) check(sent[#sent].part == 1, 'rubbish does no harm, more than all is all')
n = #sent run(5) check(#sent - n >= 8 and #sent - n < 30 and sent[#sent].n > d.n, 'it keeps saying that it is there')
local tip = sent[#sent].tip run(10) check(sent[#sent].tip ~= tip, 'another tip after a while')
L.hide() check(free() and L.why() == 'done' and sent[#sent].on == false, 'hide: keys, car and sound are back in the same moment')
n = #sent run(3) check(#sent > n and #sent < n + 8 and sent[#sent].on == false, 'the page is told a few times') n = #sent run(5) check(#sent == n, 'then it is quiet')
L.hide() L.hide() check(free() and L.why() == 'done', 'hide without a screen does nothing') L.set(0.5, 'x') check(#sent > 0 and sent[#sent].on == false, 'set without a screen neither')
L.heard(5) check(sent[#sent].on == false, 'a page that still shows it is told that it is over')
check(not warned('W '), 'no complaints in the log')

print('Freeplay and career')
do
  world() beamforspeed_career = {mode = function() return 'freeplay', 'realistic' end}
  L.show('Beam for Speed') check(sent[#sent].title == 'Freeplay' and sent[#sent].tip:find('mechanic'), 'freeplay: its name, and first of all what realistic means')
  local money = false for _ = 1, 20 do run(10) L.hide() L.show('Beam for Speed') money = money or sent[#sent].tip:find('money') end
  for _, t in ipairs(L.FREE_TIPS) do money = money or t:find('money') or t:find('prize') end
  check(#L.FREE_TIPS >= 8 and not money, 'and no word about money: ' .. #L.FREE_TIPS .. ' tips')
  L.hide() beamforspeed_career.mode = function() return 'career', 'arcade' end
  L.show('Beam for Speed') check(sent[#sent].title == 'Career', 'career: its name') L.hide()
  beamforspeed_career.mode = function() error('x') end
  L.show() check(sent[#sent].title == 'Building the city', 'nobody knows the mode: as before') L.show('Something else') check(sent[#sent].title == 'Something else', 'a title of its own stays') L.hide()
  beamforspeed_career = nil
end

print('The display does not answer')
world() answer = false L.show('x') run(4.8) check(L.isUp(), 'it gets five seconds') run(0.6) check(free() and L.why() == 'the display does not answer' and warned('does not answer'), 'then the player gets the game back, with a line in the log')
world() answer = false L.show('x') run(18, 3) check(L.isUp(), 'frames of 3 s: six frames are not enough to say so') run(15, 3) check(free(), 'but it ends there too')
world() L.show('x') run(20) answer = false run(9) check(L.isUp(), 'it was there and is silent: more patience') run(3) check(free() and L.why() == 'the display does not answer', 'and then out')
world() answer = false L.show('x') run(4) L.heard(999) run(2) check(free(), 'an answer to something never said does not count')

print('Too long, errors, the map')
world() L.show('x') run(299, 0.1) check(L.isUp(), '299 s') L.show('Still building') run(2, 0.1) check(free() and L.why() == 'it took too long' and warned('too long'), '300 s in all, also when show was called again')
world() L.show('x') run(1) L.onClientEndMission() check(free() and L.why() == 'the map is closing', 'the map closes')
world() L.show('x') run(1) L.onExtensionUnloaded() check(free(), 'the extension is unloaded')
world() L.show('x') run(1) L.onSerialize() check(free(), 'Lua is loaded anew: given back before')
world() L.show('x') run(1) n = #sent L.onUIInitialised() check(#sent == n + 1 and sent[#sent].on and sent[#sent].title == 'x', 'the page is loaded anew: it gets everything again at once') run(3) check(L.isUp(), 'and it goes on')
world() blocked.beamForSpeedLoading, groups.beamForSpeedLoading = true, {'accelerate'} run(0.1) check(free(), 'keys still blocked from before (Lua crashed): freed with the first frame')
world() L.show('x') run(1) loadingMap = true L.hide() check(params.g_GameLoading == 1 and not next(blocked), 'the game itself is loading a map: its sound is left alone')

print('The player\'s car')
world() L.show('x') run(1) player = 12 run(1) check(frozen[12], 'another car: held as well') L.hide() check(free(), 'both are free')
world() L.show('x') run(1) frozen[11] = nil L.onVehicleResetted(11) check(frozen[11], 'made anew: held again') cars[11] = nil frozen[11] = nil L.hide() check(free(), 'the car is gone: no trouble')
world() player = 99 check(L.show('x') and L.isUp(), 'no car at all') run(1) L.hide() check(free(), 'and away')

print('Things that throw')
for _, name in ipairs({'player', 'actions', 'setGroup', 'block', 'sound', 'level', 'trigger'}) do
  world() broken[name] = true
  local ok = pcall(function() L.show('x') L.set(0.5, 'y', {{text = 'a', state = 'now'}}) run(6) L.hide() end)
  broken[name] = nil run(12)
  check(ok and free(), name .. ' throws: no error comes out, everything is given back')
end
world() L.show('x') run(1) broken.unblock = true L.hide() check(blocked.beamForSpeedLoading and warned('Giving back keys'), 'giving the keys back throws') run(2) broken.unblock = nil run(1) check(free(), 'it is tried again until it works')
world() L.show('x') run(1) L.test().tips = nil L.test().tipSince = -99 run(0.2) check(free() and L.why() == 'an error', 'an error of our own: out')

print('With require instead of the extension')
world() local copy = L beamforspeed_loading = nil
extensions = {load = function(n) L = dofile(PATH) _G[n] = L end}
check(copy.show('x') and L ~= copy and L.isUp() and copy.isUp() and copy.test() == nil, 'show loads the extension and hands it on')
copy.set(0.4, 'y') run(1) check(sent[#sent].part == 0.4 and copy.covered(), 'set and covered too') copy.hide() check(free() and not copy.isUp() and copy.why() == 'done', 'and hide')

print(('%d checks, %d failed'):format(good + bad, bad))
