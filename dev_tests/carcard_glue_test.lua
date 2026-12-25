-- The panel beside a racer's car with the real races.lua: runs races_test.lua glue and looks at the panel in every frame.
-- Run: python dev_tests/run_lua.py dev_tests/carcard_glue_test.lua
arg = {[0] = 'races_test.lua', 'glue'}
local file = assert(io.open('dev_tests/races_test.lua', 'rb')) local src = file:read('*a') file:close()
local seen, bad, faults, last, n, asked, near = {}, {}, {}, nil, 0, 0, 0
local cards
debugDrawer = debugDrawer or setmetatable({}, {__index = function() return function() end end})
Engine = Engine or {Render = {DynamicDecalMgr = {addDecals = function() end}}} -- the picture on the road, which races_test.lua does not have
function PANEL(races, W, dt)
  cards = cards or require('/lua/ge/extensions/beamforspeed/carcard')
  local ok, err = pcall(races.draw, dt)
  if not ok then faults[#faults + 1] = tostring(err) return end
  local f, phase = cards.fields(), races.info().phase or 'none'
  n = n + 1
  local key = races.interested()
  if key then near = near + 1 end
  if f then
    seen[phase] = (seen[phase] or 0) + 1
    if not (f.name and f.his and f.his.hp > 0 and f.mine and f.go) then bad[#bad + 1] = 'empty in ' .. phase end
    if phase == 'none' and key == false then bad[#bad + 1] = 'without interest' end
  end
  if last and not f and phase == 'count' then asked = asked + 1 end
  last = f ~= nil
end
local hooked, times = src:gsub('  races%.fields%(HUD%)\n', '  PANEL(races, W, DT)\n  races.fields(HUD)\n', 1)
assert(times == 1, 'races_test.lua has changed')
local quiet, exit, say = print, os.exit, {}
print = function(...) local t = {} for i = 1, select('#', ...) do t[i] = tostring(select(i, ...)) end say[#say + 1] = table.concat(t, ' ') end
local ok, err = pcall(assert(loadstring(hooked, '@races_test.lua')))
print = quiet
local list = {} for k, v in pairs(seen) do list[#list + 1] = k .. ' ' .. v end table.sort(list)
print(string.format('%d frames, the player shows interest in %d, the panel is there in: %s', n, near, table.concat(list, ', ')))
local failed = 0
local function check(good, text) if not good then failed = failed + 1 end print((good and '  ok    ' or '  FAIL  ') .. text) end
check(ok or tostring(err):find('failed') ~= nil, 'the races ran to the end: ' .. (ok and 'yes' or tostring(err)))
check(#faults == 0, 'no error in races.draw, also after a race when he has no number' .. (faults[1] and ': ' .. #faults .. 'x ' .. faults[1] or ''))
check(#bad == 0, 'complete, and never without interest' .. (bad[1] and ': ' .. #bad .. 'x ' .. bad[1] or ''))
check((seen.none or 0) > 0 and not seen.count and not seen.race and not seen.after, 'only before the countdown')
for _, l in ipairs(say) do if os.getenv('ALL') or l:find('trouble') or l:find('ok, ') then print('  races_test: ' .. l) end end
print(failed == 0 and 'all fine' or failed .. ' failed')
