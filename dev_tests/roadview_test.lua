-- The road view (roadview.lua) with the real traffic.lua in the simulated game of traffic_city_test.lua: draws everything, every frame, and says why somebody brakes.
-- Run: python dev_tests/run_lua.py dev_tests/roadview_test.lua     It proves that nothing breaks and that the reasons are right, not how it looks.
local file = assert(io.open('dev_tests/traffic_city_test.lua')) local text = file:read('*a'):gsub('\r', '') file:close()
local stop = assert(text:find('\nlocal function load(o', 1, true))
text = text:sub(1, stop) .. [[
return {begin = begin, seconds = seconds, big = big, traffic = traffic, put = put, check = check, frame = frame, player = function() return player end, problems = function() return problems end, score = function() return good, bad end}
]]
local G = assert(loadstring(text, 'game'))()
local check = G.check
local N = {}
local function count(what) N[what] = (N[what] or 0) + 1 end
local function real(p) for _, v in ipairs({p.x, p.y, p.z}) do assert(v == v and math.abs(v) < 1e6, 'a place that is none') end end
debugDrawer = {
  drawLineInstance = function(_, a, b, w, c) real(a) real(b) assert(w > 0 and c) count('lines') end,
  drawSphere = function(_, a, r, c) real(a) assert(r > 0 and c) count('spheres') end,
  drawTextAdvanced = function(_, a, t, c) real(a) assert(type(t) == 'string' and not t:find('nil') and c, t) count('texts') N[t:match('km/h  ([^,]+)') or ''] = true end}
String, ColorF, ColorI = function(t) return t end, function(...) return {...} end, function(...) return {...} end
local shown = {}
local function ptr(v) return {[0] = v} end
local own = {uiscale = {[0] = 1}, BoolPtr = ptr, IntPtr = ptr, ImVec2 = function() return {} end, ImVec4 = function() return {} end, Begin = function() return true end, Button = function() return false end, TextWrapped = function(t) assert(type(t) == 'string') shown[#shown + 1] = t end}
ui_imgui = setmetatable(own, {__index = function(_, k) return k:find('^Col_') and 1 or k:find('^StyleVar') and 1 or function() end end})
local surface = be and be.getSurfaceHeightBelow
be = be or {} if not surface then pcall(function() be.getSurfaceHeightBelow = function(_, p) return p.z - 1.2 end end) end
core_camera = {getPosition = function() local p = G.player() return vec3(p.x, p.y - 12, 8) end, getForward = function() return vec3(0, 0.96, -0.28) end}
package.loaded['/lua/ge/extensions/beamforspeed/traffic'] = G.traffic
local errors = {}
local was = log log = function(l, t, m) if tostring(m):find('Road view, ') then errors[#errors + 1] = m end was(l, t, m) end

print('The road view')
local view = require('/lua/ge/extensions/beamforspeed/roadview')
G.big() G.begin({cars = 12, copies = 110, screen = true}) G.put(1502, 1500, 0, 1)
for _ = 1, 200 * 60 do G.frame(0) G.traffic.progress() if G.traffic.isReady() then break end end
check(G.traffic.isReady(), 'the traffic is there')
view.update(0.016)
check(not N.lines and not view.isOn(), 'off: draws nothing')
view.toggle()
for _, p in pairs(view.show) do p[0] = true end
for _ = 1, 30 * 60 do G.frame(18) view.update(1 / 60) end
check(#errors == 0, 'every part works' .. (errors[1] and ': ' .. errors[1] or ''))
check((N.lines or 0) > 1000 and (N.texts or 0) > 100 and (N.spheres or 0) > 10, string.format('%d lines, %d words, %d balls', N.lines or 0, N.texts or 0, N.spheres or 0))
local p = G.player()
G.put(p.x, p.y, 1, 0) -- across the road, and standing: who comes has to brake
for _ = 1, 40 * 60 do G.frame(0) view.update(1 / 60) end
local reasons = {}
for _, m in ipairs(view.listed) do reasons[#reasons + 1] = m.text:gsub('^#%S+ ', '') end
check(#view.listed > 0 and view.listed[1].text:find('braked from', 1, true), #view.listed .. ' hard brakings in the list: ' .. table.concat(reasons, '; '):sub(1, 260))
local mind = G.traffic.inside()
local none, odd = 0, 0
for _, d in ipairs(mind.drivers) do if d.x and not d.by and d.v0 then none = none + 1 end if d.v0 and d.v0 ~= d.v0 then odd = odd + 1 end end
check(#mind.drivers > 5 and none == 0 and odd == 0, string.format('all %d drivers know what decides their speed', #mind.drivers))
local _, _, S = G.traffic.inside()
local p = G.player()
check(math.abs(S.me.x - (p.x - p.fx * 0.4)) < 0.6 and math.abs((S.me.y - p.y) - -p.fy * 0.4) < 0.6 and (S.me.x ~= p.x or S.me.y ~= p.y), 'the traffic goes by the middle of the player\'s car')
local words = table.concat(shown, '\n')
check(words:find('You: x', 1, true) and words:find('m wide', 1, true), 'the window says where you are')
local before = N.lines
view.toggle() for _ = 1, 60 do G.frame(18) view.update(1 / 60) end
check(N.lines == before and #view.listed == 0, 'off again: draws nothing and keeps nothing')
local good, bad = G.score()
print(good .. ' ok, ' .. bad .. ' wrong') if bad > 0 then error('wrong') end
