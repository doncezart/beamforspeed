-- Runs the real boxTest.lua from start to finish against a small stand-in for BeamNG.
-- It catches crashes, wrong calls and broken state changes. It does not prove real driving quality.
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/common/'
package.path = GAME .. '?.lua;' .. package.path
table.clear = require('table.clear'); pcall(function() table.new = require('table.new') end)
nop = function() end
log = function(l, t, m) if l ~= 'D' then print('  [' .. l .. '] ' .. tostring(m)) end end
local ok, err = pcall(dofile, GAME .. 'mathlib.lua')
assert(ok and vec3 and quatFromDir, 'mathlib: ' .. tostring(err))
function deepcopy(t) if type(t) ~= 'table' then return t end local r = {} for k, v in pairs(t) do r[deepcopy(k)] = deepcopy(v) end return r end
function serialize(v) if type(v) == 'table' then local r = {} for _, x in ipairs(v) do r[#r + 1] = serialize(x) end return '{' .. table.concat(r, ',') .. '}' end return type(v) == 'string' and string.format('%q', v) or tostring(v) end
ColorF = function(...) return {...} end
TEXTS = {}
guihooks = {trigger = function(name, d) HUD = HUD or {}; HUD[name] = (HUD[name] or 0) + 1; assert(type(d) == 'table'); if name == 'PoliceChaseHud' then HUD.last = d; if d.warn and d.warn[1] then WARNED = (WARNED or 0) + 1 end if d.alert then SAID = (SAID or 0) + 1 end; if d.st then HUD.states = HUD.states or {}; HUD.states[d.st] = (HUD.states[d.st] or 0) + 1 end; if not d.on then HUD.how = d.how end; local function look(t, n) assert(n < 8); for k, v in pairs(t) do if type(v) == 'number' then assert(v == v and math.abs(v) < 1e9, 'display: bad number ' .. tostring(k)) elseif type(v) == 'table' then look(v, n + 1) end end end look(d, 0) end end}; String = tostring; ColorI = ColorF; ui_message = function(m) RADIO = (RADIO or 0) + 1 assert(type(m) == 'string') end
debugDrawer = {drawCylinder = function(_, a, b, r, c) assert(a.x and b.x and r > 0 and c) end, drawTextAdvanced = function(_, p, t, c) assert(p.x and c and type(t) == 'string'); TEXTS[t] = (TEXTS[t] or 0) + 1 end, drawSphere = function(_, p, r, c) assert(p.x and r and c) end, drawLine = function(_, a, b, c) assert(a.x and b.x and c) end}
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', (os.getenv('MOD') or 'policecommand') .. '/lua/ge/extensions/'))) end
package.path = '?.lua;' .. package.path
local clamp = function(v, a, b) return math.max(a, math.min(b, v)) end

-- cars ------------------------------------------------------------------------------------------
local positions = {}
local cars, nextId, playerId, maxCars = {}, 100, nil, 0
local Car = {}; Car.__index = Car
local ext
function Car:getID() return self.id end
function Car:getSpawnWorldOOBB() local s = self return {getCenter = function() return vec3(s.x, s.y, 0.7) end} end
function Car:getDirectionVector() return vec3(-math.sin(self.h), math.cos(self.h), 0) end
function Car:getDirectionVectorUp() return vec3(0, 0, self.flipped and -1 or 1) end
function Car:getVelocity() return self:getDirectionVector() * self.v end
function Car:getPosition() return vec3(self.x, self.y, 0) end
function Car:getJBeamFilename() return self.model end
function Car:getRefNodeId() return 0 end
function Car:getInitialNodePosition() return vec3(-3.9, 0, 0) end -- a strip has it at one end
function Car:setPosRot(x, y, z, a, b, c, d) assert(self.model == 'spikestrip'); self:place(vec3(x, y, z), quat(a, b, c, d)) STRIPS_SET = (STRIPS_SET or 0) + 1 end
function Car:getInitialLength() return self.length end
function Car:getInitialWidth() return self.width end
function Car:setActive(a) self.active = a if a ~= 1 then self.v = 0 self.target = nil end end
function Car:delete() cars[self.id] = nil; if ext then ext.onVehicleDestroyed(self.id) end end
function Car:place(pos, rot) local d = rot * vec3(0, 1, 0); self.x, self.y, self.h, self.v, self.yaw, self.steer, self.thr, self.brk = pos.x, pos.y, math.atan2(-d.x, d.y), 0, 0, 0, 0, 0 end
function Car:queueLuaCommand(text)
  local env = {ai = {}, electrics = {set_lightbar_signal = nop, set_warn_signal = function(v) assert(type(v) == "boolean") end}}
  env.ai.setAggression = nop
  env.policecommand_driver = nil
  env.ai.driveInLane, env.ai.setTargetObjectID = nop, function(id) assert(cars[id]) end
  env.extensions = {load = function(n) assert(n == 'policecommand_gadgets' or n == 'policecommand_driver' or n == 'policecommand_watcher' or n == 'policecommand_fugitive'); if n == 'policecommand_fugitive' then self.helper = true; env.policecommand_fugitive = env.HELP elseif n == 'policecommand_watcher' then self.watcher = true env.policecommand_watcher = env.WATCH else self.driver = true end end}
  env.WATCH = {start = function() self.watched = true end, stop = function() self.watched = nil end}
  env.policecommand_watcher = self.watcher and env.WATCH or nil
  env.policecommand_gadgets = {oil = function(t, g) assert(t >= 0 and (t == 0 or g > 0 and g < 1)) if t > 0 then OILED = OILED or {} OILED[self.id] = true end end, smoke = function(t) assert(t > 0) SMOKED = self.id end, emp = function(t) assert(t > 0) EMPS = (EMPS or 0) + 1 end, pull = function(x, y, z, t, p) assert(x == x and y == y and t >= 0) PULLS = (PULLS or 0) + 1 end, net = function(side, t) assert((side == 1 or side == -1 or t == 0) and t >= 0 and t < 5); NETS = (NETS or 0) + 1 end, stop = nop}
  env.HELP = {start = function(id) assert(type(id) == 'number') self.helped = true end, stop = function() self.helped = nil end, setTarget = function(id) assert(cars[id]) end, police = function(l) assert(#l % 6 == 0) HELPS = (HELPS or 0) + 1 end, hazards = function(l) assert(#l % 8 == 0) for _, v in ipairs(l) do assert(v == v) end HAZARDS = (HAZARDS or 0) + (#l > 0 and 1 or 0) end}
  env.policecommand_fugitive = self.helper and env.HELP or nil
  env.POLICE = {tune = function(r, m, p, b) assert(r >= 0 and m >= 1 and p >= 0 and b >= 0) TUNES = (TUNES or 0) + 1; self.tuned = {r, m, p, b} end, disable = function() self.target = nil; self.disabled = true end, join = function(l, v) assert(l == 1 or l == 2); assert(self.active == 1 and self.model ~= 'spikestrip'); self.disabled, self.joined = nil, true; self.v = v or self.v end, off = function() self.target = nil end,
    drive = function(x, y, z, v, push, cars, path, walls, road, start) assert(start == 0 or start == 1 or start == 2); STARTS = STARTS or {}; STARTS[start] = (STARTS[start] or 0) + 1; assert(#walls % 4 == 0 and (#road == 0 or #road == 8)); ROADS, WALLS = (ROADS or 0) + (#road > 0 and 1 or 0), (WALLS or 0) + (#walls > 0 and 1 or 0); assert(type(path) == 'table' and #path % 2 == 0); for _, c in ipairs(path) do assert(c == c) end; assert(type(cars) == 'table' and #cars % 6 == 0); for _, c in ipairs(cars) do assert(c == c) end; assert(x == x and y == y and z == z and v == v and (type(push) == 'boolean' or push == 2)); self.target = {x, y, math.max(0, v), 0} end}
  env.policecommand_driver = self.driver and env.POLICE or nil
  env.ai.setMode = function(m) assert(m == 'disabled' or m == 'flee'); self.target, self.path, self.manual = nil, nil, m == 'flee' and 12 or nil end
  env.ai.setSlotTrafficTarget = function(x, y, z, v) assert(x == x and y == y and z == z and v == v and v >= 0); self.target = {x, y, v, 0} end
  env.ai.driveUsingPath = function(a) assert(#a.path > 1 and a.routeSpeed > 0 and a.routeSpeedMode == 'limit'); 
    -- the real AI starts a three-point turn when the first route point is behind the car (seen in game, 22 Dec)
    local p, d = positions[a.path[1]], self:getDirectionVector()
    assert((p.x - self.x) * d.x + (p.y - self.y) * d.y > 5, 'first route point is behind or beside the suspect: it would turn around')
    self.path, self.pathI, self.want = a.path, 1, a.routeSpeed end
  env.tostring = tostring env.ipairs, env.pcall, env.string = ipairs, env.pcall or pcall, env.string or string env.obj = env.obj or {getId = function() return self.id end, calcBeamStats = function() return {total_weight = 1500} end, queueGameEngineLua = function(_, t) assert(loadstring(t, t))() end} env.powertrain = env.powertrain or {getDevicesByCategory = function() return {{maxPower = 300}} end}
  local base = env.extensions.load; env.extensions.load = function(n) base(n); if n == 'policecommand_driver' then env.policecommand_driver = env.POLICE end end
  setfenv(assert(loadstring(text), text), env)()
end
local function newCar(pos, rot) nextId = nextId + 1; local c = setmetatable({id = nextId, length = 5, width = 1.95, active = 1}, Car); c:place(pos, rot); cars[c.id] = c
  local n = 0 for _ in pairs(cars) do n = n + 1 end; maxCars = math.max(maxCars, n) return c end
getObjectByID = function(id) return cars[id] end
getPlayerVehicle = function() return cars[playerId] end
be = {enterVehicle = function(_, _, v) assert(cars[v.id]); playerId = v.id end, getSurfaceHeightBelow = function() return 0 end}
core_vehicles = {spawnNewVehicle = function(m, o) assert(m and o.pos and o.rot and o.autoEnterVehicle == false); local c = newCar(o.pos, o.rot); c.model, c.config = m, o.config; c.initialNodePosBB = {getCenter = function() return vec3(0, 0, 0) end}; if m == 'spikestrip' and o.safeSpawn ~= false then LYING = (LYING or 0) + 1 return nil end; -- seen in the game, 22 Dec: it lies there and the game says it failed
  MODELS = MODELS or {}; MODELS[m .. '/' .. tostring(o.config)] = (MODELS[m .. '/' .. tostring(o.config)] or 0) + 1; if m == 'spikestrip' then c.length = 0.3 end; return c end}
spawn = {safeTeleport = function(v, p, r) v:place(p, r); v.flipped = nil end}

-- road ------------------------------------------------------------------------------------------
local graph, radius, order = {}, {}, {}
local function link(a, b) local e = {inNode = a, drivability = 1, oneWay = false}; graph[a] = graph[a] or {}; graph[b] = graph[b] or {}; graph[a][b] = e; graph[b][a] = e end
do local x, y, h = 0, 0, 0
  for i = 1, 110 do local id = 'n' .. i; order[i] = id; positions[id] = vec3(x, y, 0); radius[id] = 5
    if i > 1 then link('n' .. (i - 1), id) end
    if i % 9 == 0 then positions['x' .. i] = vec3(x + 40, y, 0); radius['x' .. i] = 5; link(id, 'x' .. i) end -- side roads
    h = h + (i % 30 > 20 and 0.04 or 0) x, y = x - math.sin(h) * 30, y + math.cos(h) * 30 end end
map = {objects = {}, getRoadRules = function() return {rightHandDrive = false} end, surfaceNormal = function() return vec3(0, 0, 1) end,
  getGraphpath = function() return {graph = graph, positions = positions, radius = radius} end,
  findClosestRoad = function(p) local b, bd for i = 1, #order - 1 do local m = (positions[order[i]] + positions[order[i + 1]]) * 0.5; local d = m:distance(p) if not bd or d < bd then b, bd = i, d end end return order[b + 1], order[b], math.max(0, bd - 15) end}
core_camera = {getPosition = function() return vec3(cars[playerId].x, cars[playerId].y - 8, 3) end, getForward = function() return vec3(0, 1, 0) end}
castRayStatic = function(a, d, l) assert(a.x and d.x and l > 0); return BLIND and l > 26 and l * 0.5 or l end
gameplay_walk = {isWalking = function() return false end}
local traffic = 'off'
gameplay_traffic = {getState = function() return traffic end}
local level = 'mock'
getCurrentLevelIdentifier = function() return level end
local saved
jsonWriteFile = function(f, t) saved = {f, deepcopy(t)} end

-- window ----------------------------------------------------------------------------------------
local press
local function ptr(v) return {[0] = v} end
ui_imgui = setmetatable({BoolPtr = ptr, IntPtr = ptr, ImVec2 = function() return {} end, Cond_FirstUseEver = 1, Begin = function() return true end,
  Button = function(t) if press and t:find(press, 1, true) then press = nil return true end return false end, Checkbox = function(t, p) assert(p, t) if press and t:find(press, 1, true) then press = nil p[0] = not p[0] return true end return false end, SliderInt = nop,
  Text = function(t) assert(type(t) == 'string') end, TextWrapped = function(t) assert(type(t) == 'string') end, SameLine = nop, Separator = nop, End = nop, SetNextWindowSize = nop, RadioButton2 = function(t, p, v) assert(p[0] and v) end,
  PushStyleVar1 = function(i, v) assert(i and type(v) == 'number') end, PopStyleVar = nop, PushStyleColor2 = nop, PopStyleColor = nop, ImVec4 = function(...) return {...} end},
  {__index = function(_, k) if k:find('^Col_') or k:find('^StyleVar_') then return 1 elseif k == 'uiscale' then return nil end error('unknown imgui call ' .. k) end})
do -- the two thinking windows: every call is checked for its arguments, and what is written is kept
  local im, SEEN = ui_imgui, {}
  WORDS, SHAPES, WINDOW, CLIPS = SEEN, 0, nil, {}
  local function num(...) for i = 1, select('#', ...) do local v = select(i, ...) assert(type(v) == 'number' and v == v and math.abs(v) < 1e7, 'bad number ' .. tostring(v)) end end
  local function pt(p) num(p.x, p.y) end
  local function word(t) assert(type(t) == 'string' and #t < 160, 'bad text') assert(not t:find('nil') and not t:find('nan') and not t:find('inf'), t); SEEN[t] = (SEEN[t] or 0) + 1; if #t > (WIDEST or 0) then WIDEST, WIDEST_TEXT = #t, t end end
  im.ImVec2 = function(x, y) num(x, y) return {x = x, y = y} end
  im.ImVec4 = function(a, b, c, d) num(a, b, c, d) return {a, b, c, d} end
  im.FloatPtr, im.uiscale, im.Col_Text, im.styles = ptr, {[0] = 1}, 0, 0
  im.Begin = function(t) WINDOW, im.open = t, im.styles return true end
  im.End = function() assert(im.styles == im.open, 'style left over') WINDOW = nil end
  im.GetMainViewport = function() return {Pos = {x = 0, y = 0}, Size = {x = 1920, y = 1080}} end
  im.SetNextWindowPos = function(p, c) pt(p) assert(c) end
  im.SetNextWindowBgAlpha = num
  im.GetWindowDrawList = function() return {} end
  im.GetCursorScreenPos = function() return {x = 100, y = 100} end
  im.GetContentRegionAvailWidth = function() return 400 end
  im.GetTextLineHeight = function() return 14 end
  im.GetColorU322 = function(c) assert(#c == 4) return 1 end
  im.CalcTextSize = function(t) word(t) return {x = #t * 7, y = 14} end
  im.Dummy = pt
  im.IsItemHovered = function() HOVER = ((HOVER or 0) + 1) % 7 return HOVER == 0 end
  im.GetMousePos = function() return {x = 100 + (HOVER_X or 0), y = 100} end
  im.SetTooltip = function(t) assert(not t:find('%%'), 'percent sign in a tooltip'); for l in t:gmatch('[^\n]+') do word(l) end TOOLTIPS = (TOOLTIPS or 0) + 1 end
  im.PushStyleColor2 = function(i, c) assert(i and #c == 4) im.styles = (im.styles or 0) + 1 end
  im.PopStyleColor = function(n) im.styles = im.styles - n end
  im.TextUnformatted = word
  im.SliderFloat = function(t, p, a, b) num(p[0], a, b) end
  im.ImDrawList_AddCircle = function(l, a, r, c) assert(l and c) pt(a) num(r) end
  im.ImDrawList_AddRectFilled = function(l, a, b, c) assert(l and c) pt(a) pt(b) SHAPES = SHAPES + 1 end
  im.ImDrawList_AddRect, im.ImDrawList_AddLine = im.ImDrawList_AddRectFilled, im.ImDrawList_AddRectFilled
  im.ImDrawList_AddText1 = function(l, a, c, t) assert(l and c) pt(a) word(t) end
  im.ImDrawList_AddText2 = function() error('no font to give it: this failed in the game') end
  im.GetFont = function() error("bad argument #3 to 'GetFont' (table expected, got nil)") end -- as the game does
  im.GetFontSize, im.Cond_Always = function() return 14 end, 2
  for _, k in ipairs({'NoTitleBar', 'NoResize', 'NoMove', 'NoScrollbar', 'NoInputs', 'NoSavedSettings', 'NoFocusOnAppearing', 'NoDocking'}) do im['WindowFlags_' .. k] = 1 end
  im.ImDrawList_AddCircleFilled = function(l, a, r, c) assert(l and c) pt(a) num(r) DOTS = (DOTS or 0) + 1 end
  im.ImDrawList_AddQuadFilled = function(l, a, b, c, d, u) assert(l and u) pt(a) pt(b) pt(c) pt(d) end
  im.ImDrawList_PushClipRect = function(l, a, b) CLIP = (CLIP or 0) + 1 pt(a) pt(b) end
  im.ImDrawList_PopClipRect = function() CLIP = CLIP - 1 end
  -- PICTURE = {} keeps one frame of drawing calls, laid out like the real thing, for dev_tests/picture.py
  local cur, style = {x = 0, y = 0}, {}
  local ids = {}
  im.GetColorU322 = function(c) ids[#ids + 1] = c return #ids end
  local function rec(k, ...) if PICTURE and WINDOW ~= 'Police Command' then local l = {WINDOW, k, ...} for i, v in ipairs(l) do l[i] = tostring(v) end PICTURE[#PICTURE + 1] = table.concat(l, '\t') end end
  local function colour(u) local c = ids[u] return string.format('%.3f,%.3f,%.3f,%.3f', c[1], c[2], c[3], c[4]) end
  local begin, dummy, unformatted, separator = im.Begin, im.Dummy, im.TextUnformatted, im.Separator
  im.Begin = function(t) cur = {x = 8, y = 28} WIDTH = t:find('police') and 414 or 384 return begin(t) end
  im.GetCursorScreenPos = function() return {x = cur.x, y = cur.y} end
  im.GetContentRegionAvailWidth = function() return WIDTH end
  im.Dummy = function(p) dummy(p) cur.y = cur.y + p.y + 4 end
  im.Separator = function() rec('line', 8, cur.y + 1, 8 + (WIDTH or 0), cur.y + 1, '0.4,0.4,0.45,0.6', 1) cur.y = cur.y + 5 end
  local push = im.PushStyleColor2 im.PushStyleColor2 = function(i, c) push(i, c) style = c end
  im.TextUnformatted = function(t) unformatted(t) rec('text', cur.x, cur.y, string.format('%.3f,%.3f,%.3f,1', style[1], style[2], style[3]), t) cur.y = cur.y + 18 end
  local f = {} for _, k in ipairs({'AddRectFilled', 'AddLine', 'AddText1', 'AddCircleFilled', 'AddQuadFilled', 'AddRect', 'PushClipRect', 'PopClipRect'}) do f[k] = im['ImDrawList_' .. k] end
  im.ImDrawList_AddRectFilled = function(l, a, b, c, q) f.AddRectFilled(l, a, b, c) rec('rect', a.x, a.y, b.x, b.y, colour(c)) end
  im.ImDrawList_AddRect = function(l, a, b, c) f.AddRect(l, a, b, c) rec('box', a.x, a.y, b.x, b.y, colour(c)) end
  im.ImDrawList_AddLine = function(l, a, b, c, w) f.AddLine(l, a, b, c) rec('line', a.x, a.y, b.x, b.y, colour(c), w or 1) end
  im.ImDrawList_AddText1 = function(l, a, c, t) f.AddText1(l, a, c, t) rec('text', a.x, a.y, colour(c), t) end
  im.ImDrawList_AddCircleFilled = function(l, a, q, c) f.AddCircleFilled(l, a, q, c) rec('dot', a.x, a.y, q, colour(c)) end
  im.ImDrawList_AddQuadFilled = function(l, a, b, c, d, u) f.AddQuadFilled(l, a, b, c, d, u) rec('quad', a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y, colour(u)) end
  im.ImDrawList_PushClipRect = function(l, a, b) f.PushClipRect(l, a, b) rec('clip', a.x, a.y, b.x, b.y) end
  im.ImDrawList_PopClipRect = function() f.PopClipRect() rec('unclip') end
end
FS = {findFiles = function(_, dir, pat, depth) assert(dir == '/art/sound/policecommand/' and pat == '*.ogg' and depth == 0); local out = {}
  for n in pairs(dofile((os.getenv('MOD') or 'policecommand') .. '/lua/ge/extensions/policecommand/lib/clipLengths.lua')) do
    if n:find('^cmd_') or n:find('^air_') or n:find('^[ab]%d_') then assert(io.open('policecommand/art/sound/policecommand/' .. n .. '.ogg', 'rb')):close() out[#out + 1] = dir .. n .. '.ogg' end
  end return out end}
Engine = {Audio = {intercomPlayPacenote = function(o) local fx = o.filename:match('^/art/sound/policecommand_fx/(.+)%.ogg$') if fx then assert(io.open('policecommand' .. o.filename, 'rb'), 'no such sound'):close() FX = FX or {} FX[fx] = (FX[fx] or 0) + 1 return 1 end assert(o.filename:find('^/art/sound/policecommand/.+%.ogg$')); CLIPS[#CLIPS + 1] = o.filename:match('([^/]+)%.ogg'); return #CLIPS end, playOnce = function(ch, f, o) if f:find('^/art/sound/policecommand_fx/') then local h = assert(io.open('policecommand' .. f, 'rb'), 'no such sound ' .. f) h:close() assert(ch == 'AudioGui' and o.volume > 0) FX = FX or {} local n = f:match('([^/]+)%.ogg') FX[n] = (FX[n] or 0) + 1 return {len = 1} end assert(ch == 'AudioGui' and f:find('^/art/sound/policecommand/.+%.ogg$') and o.volume); CLIPS[#CLIPS + 1] = f:match('([^/]+)%.ogg') return {len = 2.5} end}}
-- the light on spike strips (gadgetView.flares): pictures on the road and, at night, lamps
FS.fileExists = function(_, f) if f:find('%.ogg$') then return true end local h = f:find('^art/strip/') and io.open('policecommand/' .. f, 'rb') if h then h:close() end return h and true or false end
Engine.Render = {DynamicDecalMgr = {addDecals = function(list, n) assert(n > 0); for i = 1, n do local d = list[i]; assert(FS:fileExists(d.texture), d.texture); for _, v in ipairs({d.position.x, d.position.y, d.position.z, d.forwardVec.x, d.normal.z, d.scale.x, d.scale.y, d.scale.z, d.color.r, d.color.g, d.color.b, d.color.a}) do assert(v == v and math.abs(v) < 1e6) end assert(d.scale.x > 0 and d.scale.y > 0 and d.color.a > 0 and d.color.a <= 1) end; DECALS, DECALS_MOST = (DECALS or 0) + 1, math.max(DECALS_MOST or 0, n) end}}
LAMPS, core_environment = {}, {getLightState = function() return {isNight = true} end}
scenetree = {findObject = function(name) for _, o in pairs(LAMPS) do if o.name == name then return o end end end, findObjectById = function(id) return LAMPS[id] end}
createObject = function(class) assert(class == 'PointLight', class); local o = {class = class, setField = function(self, k, at, v) assert(at == 0 and type(v) == 'string', k); self[k] = v end, setPosition = function(_, p) assert(p.x == p.x) end, postApply = nop, getId = function(self) return self.id end}
  o.registerObject = function(self, name) self.name, self.id = name, #LAMPS + 1; LAMPS[self.id] = self; LAMPS_MADE = (LAMPS_MADE or 0) + 1 end; o.delete = function(self) LAMPS[self.id] = nil end; return o end

-- physics, as in sim.lua -------------------------------------------------------------------------
local function step(c, dt)
  if c.active ~= 1 then return end
  if c.jam and not c.disabled then c.jam = c.jam + dt; c.x = c.x + math.sin(c.jam * 2) * dt * 1.5; c.h = c.h + math.cos(c.jam * 3) * dt * 0.3; c.v = 0.8; return end
  local tx, ty, want
  if c.path then
    while c.pathI < #c.path do local p = positions[c.path[c.pathI]]; local d = c:getDirectionVector(); if (p.x - c.x) * d.x + (p.y - c.y) * d.y > 5 + c.v * 0.5 then break end c.pathI = c.pathI + 1 end
    local a, b = positions[c.path[math.max(1, c.pathI - 1)]], positions[c.path[c.pathI]]
    local d = (b - a); d:normalize(); local s = clamp((c.x - a.x) * d.x + (c.y - a.y) * d.y + 8 + c.v * 0.5, 0, 1e4)
    tx, ty, want = a.x + d.x * s + d.y * 2.5, a.y + d.y * s - d.x * 2.5, c.want
  elseif c.target then c.target[4] = c.target[4] + dt; tx, ty, want = c.target[1], c.target[2], c.target[4] <= 0.5 and c.target[3] or 0
  elseif c.manual then tx, ty, want = c.x - math.sin(c.h) * 10, c.y + math.cos(c.h) * 10, c.manual
  else tx, ty, want = c.x - math.sin(c.h), c.y + math.cos(c.h), 0 end
  local dx, dy = -math.sin(c.h), math.cos(c.h)
  local vx, vy = tx - c.x - dx * 2.5, ty - c.y - dy * 2.5
  local ang = math.asin(clamp((vx * dy - vy * dx) / (math.sqrt(vx * vx + vy * vy) + 1e-9), -1, 1))
  c.steer = c.steer + clamp(ang - c.steer, -3 * dt, 3 * dt)
  c.thr = c.thr + (clamp(want - c.v, 0, 1) - c.thr) * math.min(1, dt / 0.25); c.brk = c.brk + (clamp(c.v - want, 0, 1) - c.brk) * math.min(1, dt / 0.1)
  local yaw = clamp(c.v / 2.9 * math.tan(c.steer * 0.6) / (1 + 0.0015 * c.v * c.v), -8.3 / math.max(c.v, 1), 8.3 / math.max(c.v, 1))
  c.yaw = c.yaw + (yaw - c.yaw) * math.min(1, dt / 0.15); c.h = c.h - c.yaw * dt
  local cap = 1e9 -- a car cannot drive through the one in front (needed for the squeeze)
  for _, o in pairs(cars) do if o ~= c and o.active == 1 and not c.ghost then local rx, ry = o.x - c.x, o.y - c.y; local a, l = rx * dx + ry * dy, math.abs(rx * dy - ry * dx); if a > 0 and a < 5.3 and l < 1.9 then cap = math.min(cap, o.v) end end end
  c.v = math.min(cap, math.max(0, c.v + (c.thr * math.min(5, 130 / math.max(c.v, 1)) - c.brk * 8 - 0.1 - 0.0005 * c.v * c.v) * dt))
  c.x, c.y = c.x - math.sin(c.h) * c.v * dt, c.y + math.cos(c.h) * c.v * dt
end
ext = arg[1] and dofile(arg[1]) or realRequire((os.getenv('MOD') or 'policecommand') .. '/lua/ge/extensions/policecommand/boxTest')
TRACE = os.getenv('TRACE')
local tick = 0
ext.options({heat = false, minds = true}); if ext.hudShown then ext.hudShown(false) end
local function report(c) -- what the cars send five times a second
  if c.watched then
    local r
    if c.manual == 12 then r = {} for k = 0, 24 do local d = c:getDirectionVector(); local side = k > 12 and (k - 12) * 9 or 0; for _, v in ipairs({c.x + d.x * k * 9 + d.y * side, c.y + d.y * k * 9 - d.x * side, 0, k < 20 and 20 - k * 0.5 or -1}) do r[#r + 1] = v end end r = {length = 216, want = 18, points = r} end
    local route = r; if r and tick % 600 < 24 then route = false end
    ext.telemetry(c.id, {throttle = c.revs or c.thr, brake = c.brk, steer = c.steer, hand = 0, gear = 'D', rpm = 2000, maxRpm = 6000, speed = c.v, wheelSpeed = c.v, flat = c.flat or 0, grip = 0.9, ground = 'ASPHALT', wheelsOff = 0, engineDead = false, ai = c.manual == 12 and 'flee' or 'disabled', target = 0, knows = true}, route)
  elseif c.target then ext.telemetry(c.id, {throttle = c.thr, brake = c.brk, steer = c.steer, gear = 'D', rpm = 2000, speed = c.v, near = 2, free = 7.5, stuck = 0, way = 0, wayTime = 0, episodes = 0, retrace = false, detour = false, ground = c.y > 400 and 'ICE' or 'SNOW_PACKED', x = c.x, y = c.y, grip = c.y > 400 and 0.35 or 0.6}) end
end
local function frames(sec, stopWhen) for i = 1, sec * 60 do for _, c in pairs(cars) do step(c, 1 / 60) end
  tick = tick + 1 HOVER_X = tick % 400 if tick % 12 == 0 then for _, c in pairs(cars) do report(c) end end
  for id in pairs(map.objects) do map.objects[id] = nil end for id in pairs(cars) do map.objects[id] = {damage = 0, objectCollisions = TOUCHED and id == TOUCHED[1] and {[TOUCHED[2]] = 1} or {}} end
  ext.onUpdate(1 / 60, 1 / 60); if stopWhen and stopWhen() then return i / 60 end end end
local function count() local n = 0 for _, c in pairs(cars) do if c.active == 1 or c == OWN then n = n + 1 end end return n end -- hidden ones do not count
local function hidden() local n = 0 for _, c in pairs(cars) do if c.active ~= 1 and c ~= OWN then n = n + 1 assert(c.playerUsable == false, 'you could switch into a hidden car') end end return n end
local function go(what) -- presses a button (or startAuto was called) and waits until the cars are there
  if what then press = what end
  for i = 1, 3000 do ext.onUpdate(1 / 60, 1 / 60) if ext.getState() ~= 'garage' then break end end
end
local function idle() return (ext.getState()) == 'idle' end
if os.getenv('PART') ~= 'city' and os.getenv('PART') ~= 'life' then beamforspeed_career = beamforspeed_career or {debug = function() return true end} end -- the Police Command window only shows with debug on; these parts press its buttons
local function check(name, cond) print((cond and 'ok    ' or 'FAIL  ') .. name); if not cond then BAD = true end end
local function luck(name, cond) print((cond and 'luck  ' or 'none  ') .. name) end -- depends on the dice; dev_tests/mock_seeds.sh plays it several times and wants to see each of them

local own = newCar(vec3(positions.n3.x + 2.5, positions.n3.y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); playerId = own.id; OWN = own
if os.getenv('PART') == 'powers' then -- the driver's own powers, with the police really after him
  print('-- powers'); policecommand_boxTest = ext
  local x = require('/lua/ge/extensions/beamforspeed/extras'); x.trafficOn = false; x.start({say = function(t) print('  said: ' .. t) end})
  local realMap = map.objects
  own:place(vec3(positions.n3.x + 2.5, positions.n3.y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); own.path, own.pathI, own.want = order, 4, 24; own.ghost = true
  ext.options({heat = true, startHeat = 5}); go('Chase me'); select(3, ext.getChase()).noArrest = true
  local function play(sec, each) return frames(sec, function()
    local c = own; realMap[c.id].pos, realMap[c.id].vel, realMap[c.id].dirVec = vec3(c.x, c.y, 0), c:getVelocity(), c:getDirectionVector()
    x.update(1 / 60, 1 / 60, c.id, false); return each and each() end) end
  local function behind() local n = 0 for _, u in ipairs(select(1, ext.getChase()).units) do if u.x and not u.out and (u.x - own.x) ^ 2 + (u.y - own.y) ^ 2 < 60 * 60 and (u.x - own.x) * u.dx + (u.y - own.y) * u.dy < 0 then n = n + 1 end end return n end
  play(20, function() return behind() >= 2 end); local hud = {}; x.fields(hud); check('four powers on the display, oil picked, key ' .. tostring(hud.powersKey), #hud.powers == 4 and hud.powers[1].pick)
  check('oil goes out', x.use()); play(8); local n = 0 for id in pairs(OILED or {}) do n = n + 1 assert(id ~= own.id) end; check('police cars that drove over it: ' .. n, n >= 1)
  play(20, function() return behind() >= 2 end); x.next(); check('smoke goes out', x.use() and SMOKED == own.id); local blind, slow = {}, 0
  play(7, function() for _, u in ipairs(select(1, ext.getChase()).units) do if u.blind then blind[u.id] = true if u.wantSpeed < 15 then slow = slow + 1 end end end end)
  n = 0 for _ in pairs(blind) do n = n + 1 end; check('police cars that saw nothing: ' .. n .. ', told to go slow in ' .. slow .. ' frames', n >= 1)
  x.next(); check('jammer', x.use()); play(1); local said = #select(3, ext.getChase()).events; local c = ext.getChase(); check('radio dead for ' .. math.floor(c.jam) .. ' s', c.jam > 9); play(13); check('and back', c.jam <= 0)
  x.next(); EMPS = 0; check('pulse', x.use()); play(1); print('  cut by the pulse: ' .. EMPS); check('and none is left', x.use() == false)
  x.stop(); check('all put away', c.clouds == nil); frames(3); policecommand_boxTest = nil 
print(BAD and 'RESULT: FAILURES' or 'RESULT: all ok') return end
if os.getenv('PART') == 'city' then -- patrol cars in the traffic, fines, and nobody vanishes after a chase
  local kept, asked, made = {}, 0, 0
  local function put(n, v) own:place(vec3(positions[n].x + 2.5, positions[n].y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); own.path, own.pathI, own.want = order, tonumber(n:sub(2)) + 1, v; own.manual = nil end
  local function all() local n = 0 for _ in pairs(cars) do n = n + 1 end return n end
  ext.city({patrol = function(x, y, reach) asked = asked + 1 return nil end, keep = function(u, wreck) kept[#kept + 1] = {id = u.id, car = u.car, wreck = wreck}; return true end}, 4)
  ext.options({heat = true, startHeat = 1}); put('n3', 0); own.ghost = true
  check('the garage is filled', ext.prepare()); go(); local total = all(); local patrols = ext.lendPatrols(); check('four patrol cars of ' .. total - 1 .. ' vehicles for the traffic', #patrols == 4 and select(2, ext.getChase()).lent[patrols[1].id] ~= nil)
  local function entry(e, back) local c = cars[e.id]; c.active = 1; c:place(vec3(own.x - own:getDirectionVector().x * back, own.y - own:getDirectionVector().y * back, 0), quatFromDir(own:getDirectionVector(), vec3(0, 0, 1))); return {id = e.id, car = e.car, length = 5, width = 1.95, x = c.x, y = c.y, z = 0, dx = own:getDirectionVector().x, dy = own:getDirectionVector().y, speed = 0} end
  local function chase() return ext.getChase() end
  local function heat() return chase().heat.level end
  print('-- seen speeding, pulls over'); put('n6', 14); frames(3); ext.startOnPlayer({heat = 1, units = {entry(patrols[1], 40)}}); go(); check('the patrol car itself is the first one', ext.getUnits()[1].id == patrols[1].id and #ext.getUnits() == 1)
  frames(6); local u = ext.getUnits()[1]; check('it follows, ' .. tostring(u.text), select(3, ext.getChase()).play == 'follow' and u.solo == nil); own.want = 0; own.manual = 0
  local near, touched = 1e9, false; frames(40, function() near = math.min(near, math.sqrt((u.x - own.x) ^ 2 + (u.y - own.y) ^ 2)) return idle() end); local _, m = ext.getState()
  check(string.format('%s  nearest %.1f m between the middles', m, near), idle() and m:find('^Fined') and near > 5 and near < 15); check('the car is handed over, nobody hidden', #kept == 1 and not kept[1].wreck and cars[kept[1].id].active == 1 and all() == total)
  check('and comes back when the city says so', ext.takeBack(kept[1].id) and cars[kept[1].id].active == 0)
  print('-- does not stop'); kept = {}; put('n6', 27); frames(3); ext.startOnPlayer({heat = 1, units = {entry(patrols[2], 35)}}); go(); local seenAt, away, before = {}, 1e9, {}; before[patrols[2].id] = true
  local far, contacts = 1e9, 0
  frames(75, function() for _, c in ipairs(ext.getUnits()) do if c.x and not before[c.id] then before[c.id] = true; far = math.min(far, math.sqrt((c.x - own.x) ^ 2 + (c.y - own.y) ^ 2)) end end return heat() >= 4 end)
  check('heat goes up to ' .. heat() .. ' for it after ' .. math.floor(chase().heat.time) .. ' s', heat() >= 3 and select(3, ext.getChase()).follow == false); check(string.format('others join, the nearest one appeared %.0f m away', far), far > 45); check('no car was made for it ' .. all() .. ' of ' .. total, all() == total); check('patrol cars were asked for first: ' .. asked, asked > 0)
  local out; for i, c in ipairs(ext.getUnits()) do if not c.out and not c.joining then out = c break end end; ext.jolt(out.id, 30); frames(1); check('one is wrecked', out.out); own.want = 60; BLIND = true; local goneAt; frames(15, function() if out.gone and cars[out.id].active == 0 then goneAt = math.sqrt((cars[out.id].x - own.x) ^ 2 + (cars[out.id].y - own.y) ^ 2) end return goneAt end); check(string.format('and gone once it is out of range, %.0f m away (after that it is repaired and may come again)', goneAt or -1), goneAt and goneAt > 170); frames(9)
  check('nobody reports him while they see him or are on his trail', select(1, ext.report({x = own.x, y = own.y, z = 0, hard = 0.5})) == false or chase().lost ~= nil)
  frames(60, function() return chase().lost and select(3, ext.getChase()) and chase().patrol.time > 15 end)
  if ext.getState() == 'run' and chase().lost then local px, py, before = own.x - 300, own.y, #select(3, ext.getChase()).events
    check('reported while they search', ext.report({x = px, y = py, z = 0, dx = 0, dy = 1, hard = 0.6, line = 'Caller reports a white coupe, hit a car. Nearest units, respond'})); frames(0.5)
    local c, team = chase(), select(3, ext.getChase()); check(string.format('the search begins again there, last seen there, %.0f m wide', c.patrol.radius), math.abs(c.lastSeen.x - px) < 1 and math.abs(c.patrol.x - px) < 1 and c.patrol.radius < 160)
    local said for i = before + 1, #team.events do said = said or team.events[i].event == 'report' end; check('and the radio says it', said) end
  frames(200, idle); _, m = ext.getState(); check(m .. ' ' .. #kept .. ' cars drive home', idle() and m:find('got away') and #kept >= 1); BLIND = false
  for _, k in ipairs(kept) do ext.takeBack(k.id) end
  print('-- somebody calls, nobody near'); put('n40', 20); frames(3); ext.startOnPlayer({heat = 5, why = 'call'}); go(); frames(0.05); far = 1e9; for _, c in ipairs(ext.getUnits()) do if c.x then far = math.min(far, math.sqrt((c.x - own.x) ^ 2 + (c.y - own.y) ^ 2)) end end
  check(string.format('they come from %.0f m', far), #ext.getUnits() >= 1 and far > 150); check('worse things raise it', ext.raise(7, 'robbery') and (frames(0.1) or heat() >= 7)); check('arrest instead of a fine', select(3, ext.getChase()).noArrest == false); frames(12); check('still no new car', all() == total)
  do -- a patrol car that was with a bank truck joins in the middle of it: life.lua hands it over like this
    local _, desk, team = ext.getChase(); local p; for _, q in ipairs(patrols) do if ext.isOut(q.id) then p = q break end end
    local g = p and desk:adopt(nil, entry(p, 60))
    if g then g.joining = 0.01; team:say(g.name .. ' is joining the chase', 'joining', g); own.want = 0; own.manual = 0; frames(1.5); local mine; for _, c in ipairs(ext.getUnits()) do mine = mine or c == g end
      check('a guard of a truck is one of them, ' .. tostring(g.text), mine and not g.joining and not g.gone and not ext.isOut(p.id) and all() == total)
    else check('a guard of a truck: no patrol car is out, or no seat (' .. tostring(p and p.id) .. ', ' .. #ext.getUnits() .. ' units)', false) end
  end
  ext.stop()
  frames(1); for _, k in ipairs(kept) do ext.takeBack(k.id) end; for _, q in ipairs(patrols) do ext.takeBack(q.id) end
  print('-- a police car he has just raced past') -- it stands across his way back, looks the other way and needs a while to turn
  for _, way in ipairs({'coming the other way', 'standing'}) do
    kept = {}; put('n6', 45); frames(4)
    local e = entry(patrols[2], 25); local d = own:getDirectionVector(); cars[e.id]:place(vec3(e.x - d.y * 4, e.y + d.x * 4, 0), quatFromDir(vec3(-d.x, -d.y, 0), vec3(0, 0, 1))); e.dx, e.dy = -d.x, -d.y; if way ~= 'standing' then e.speed = 14 end
    ext.startOnPlayer({heat = 1, units = {e}}); go(); local lostAt, far, t = nil, 0, 0
    frames(20, function() t = t + 1 / 60; local g = ext.getUnits()[1]; if g and g.x then far = math.max(far, math.sqrt((g.x - own.x) ^ 2 + (g.y - own.y) ^ 2)) end if chase().lost and not lostAt then lostAt = chase().unseen; print('  lost after', select(1, chase().heat.time), 'far', far) end return lostAt or idle() end)
    check(way .. string.format(': 20 s later they are still after him (at most %.0f m behind)', far), not lostAt and ext.getState() == 'run'); ext.stop(); frames(1); for _, k in ipairs(kept) do ext.takeBack(k.id) end; for _, q in ipairs(patrols) do ext.takeBack(q.id) end
  end
print(BAD and 'RESULT: FAILURES' or 'RESULT: all ok') return end
if os.getenv('PART') == 'life' then -- the whole city with the real police: loading, a fine, a flight, a call, wrecks and the way home. The traffic is a simple stand-in
  policecommand_boxTest = ext; Engine = Engine or {}; core_input_actionFilter = {setGroup = nop, addAction = nop}; SFXSystem = {setGlobalParameter = nop, getGlobalParameter = function() return 1 end}; Engine.Platform = {getMemoryInfo = function() return {availableBytes = 9 * 1024 ^ 3} end}; settings = {getValue = function() return 'metric' end}; core_input_bindings = nil
  local city = require('/lua/ge/extensions/beamforspeed/life'); local realMap = map.objects
  local T = {bodies = {}, keys = {}}
  function T.start(o) T.on = o.screen and o.patrols return true end function T.stop() T.on = false T.keys = {} T.bodies = {} end function T.update() end function T.progress() return 1, 'Building traffic' end function T.isReady() return true end
  function T.lend(l) for _, c in ipairs(l) do T.bodies[c.id] = c end end
  function T.cars() local l = {} for id, k in pairs(T.keys) do local c = cars[id]; local d = c:getDirectionVector(); l[#l + 1] = {key = 'k' .. id, id = id, kind = k, x = c.x, y = c.y, z = 0, dx = d.x, dy = d.y, speed = c.v, length = 5, width = 1.95, real = true} end return l end
  function T.nearest(kind, x, y, max) local b, bd for _, c in ipairs(T.cars()) do local d = math.sqrt((c.x - x) ^ 2 + (c.y - y) ^ 2) if c.kind == kind and d < max and (not b or d < bd) then b, bd = c, d end end return b end
  function T.take(key) for _, c in ipairs(T.cars()) do if c.key == key then T.keys[c.id] = nil return c.id, c.x, c.y, c.z, c.dx, c.dy, c.speed end end end
  function T.giveBack(id, kind) T.keys[id] = kind GIVEN = (GIVEN or 0) + 1 return 'k' .. id end function T.goTo(key, x, y) GOES = (GOES or 0) + 1 end function T.free() end function T.vanish() end
  function T.reclaim(id) if HOMECOMING and T.keys[id] then T.keys[id] = nil return true end return not T.keys[id] end function T.road() return {on = true, limit = 14, against = false} end function T.spot() end
  local purse, results = 1000, {}; local old = guihooks.trigger; guihooks.trigger = function(n, d) if n == 'BeamForSpeedResult' then if d.on then results[#results + 1] = deepcopy(d) end return end return old(n, d) end
  local function all() local n = 0 for _ in pairs(cars) do n = n + 1 end return n end
  local S, news = {cops = {}}, nil
  local watch = require('/lua/ge/extensions/beamforspeed/lib/chasewatch')
  local function put(n, v) own:place(vec3(positions[n].x + 2.5, positions[n].y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); own.path, own.pathI, own.want = order, tonumber(n:sub(2)) + 1, v; own.manual = nil end
  local function play(sec, each) return frames(sec, function()
    local c, d = own, own:getDirectionVector(); realMap[c.id] = realMap[c.id] or {}; local o = realMap[c.id]; o.pos, o.vel, o.dirVec, o.damage = vec3(c.x, c.y, 0), c:getVelocity(), d, o.damage or 0
    for i = #S.cops, 1, -1 do S.cops[i] = nil end
    if ext.getState() == 'run' then for _, u in ipairs(ext.getUnits()) do if u.x and not u.gone and not u.joining then S.cops[#S.cops + 1] = {id = u.id, x = u.x, y = u.y, z = 0, dx = u.dx, dy = u.dy, speed = u.speed or 0, siren = true, out = u.out} end end end
    city.update(1 / 60, 1 / 60, S, {id = c.id, x = c.x, y = c.y, z = 0, dx = d.x, dy = d.y, length = 5, width = 1.95}, {ground = 1})
    return each and each() end) end
  put('n3', 0); own.ghost = true; ext.options({heat = true, startHeat = 1})
  city.start({say = function(t) print('  said: ' .. t) end, earn = function(a) purse = purse + a end, pay = function() return true end, money = function() return purse end, record = function() RECORD = RECORD or {} return RECORD end}, T)
  play(60, city.isRunning); local n = 0 for _ in pairs(T.bodies) do n = n + 1 end; local total = all(); check('loaded: ' .. total - 1 .. ' vehicles, ' .. n .. ' patrol cars lent', city.isRunning() and n == 3 and T.on)
  local id = next(T.bodies); local p = cars[id]; put('n6', 27); p.active = 1; p:place(vec3(positions.n11.x, positions.n11.y, 0), quatFromDir(vec3(0, -1, 0), vec3(0, 0, 1))); T.keys[id] = 'patrol'
  play(25, function() return ext.getState() == 'run' end); play(0.3); do local e = select(3, ext.getChase()).events[1]; print('  first words: ' .. tostring(e and e.text)); check('the first words say what he did', e and e.text:find('zone, in pursuit')) end check('speeding past a patrol: it comes after you at heat ' .. tostring(ext.getState() == 'run' and ext.getChase().heat.level), ext.getState() == 'run' and ext.getUnits()[1].id == id and ext.getChase().heat.level <= 2)
  local hud = {}; play(4); city.fields(hud); check('on the display: ' .. tostring(hud.stop and hud.stop.text) .. ', $' .. tostring(hud.stop and hud.stop.fine), hud.stop and hud.stop.fine > 0); own.want, own.manual = 0, 0
  play(50, idle); local _, m = ext.getState(); check(m, idle() and m:find('^Fined')); check('it goes back on patrol by itself, not to the station', T.keys[id] == 'patrol' and not GOES and cars[id].active == 1); local fine = city.ticket(purse); city.over('fined', -fine); check('fine $' .. fine .. ' and a result page', fine > 0 and results[1] and results[1].how == 'fined')
  HOMECOMING = true; play(8); check('and becomes a patrol again', T.bodies[id] and cars[id].active == 0); HOMECOMING = false
  print('-- a call'); put('n20', 25); play(1); check('they come', city.wanted(5, 'a call')); local function close(u) return u.x and not u.joining and (u.x - own.x) ^ 2 + (u.y - own.y) ^ 2 < 60 * 60 end; play(30, function() local c = false for _, u in ipairs(ext.getUnits()) do c = c or close(u) end return c and #ext.getUnits() >= 3 end); local out; for _, u in ipairs(ext.getUnits()) do if u.x and not u.joining and (not out or (u.x - own.x) ^ 2 + (u.y - own.y) ^ 2 < (out.x - own.x) ^ 2 + (out.y - own.y) ^ 2) then out = u end end; print('  wrecked at ' .. math.floor(math.sqrt((out.x - own.x) ^ 2 + (out.y - own.y) ^ 2)) .. ' m'); own.want = 0; own.manual = 0; ext.jolt(out.id, 30); play(3); realMap[own.id].damage = 6000; play(1.5); check('one is wrecked', out.out)
  local st = city.world().chase; check('the city knows: heat ' .. st.heat .. ', ' .. #city.world().cops .. ' cars', st.on and st.heat >= 5); ext.stop('You got away!'); play(0.5); city.over('escaped', 800); local w = city.info()
  check(string.format('afterwards %d drive home, %d wait for the tow truck, nobody vanished', w.home, w.wrecks), w.home >= 2 and w.wrecks == 1 and cars[out.id].active == 1); play(4.5); check('statistics: ' .. #results[2].groups .. ' groups', #results[2].groups >= 2 and RECORD.chases == 2)
  for _, g in ipairs(results[2].groups) do for _, r in ipairs(g.rows) do print('    ' .. g.name .. ': ' .. r.name .. ' = ' .. tostring(r.value)) end end
  own.want = 40; BLIND = true; play(60, function() return city.info().wrecks == 0 end); check('the wreck is cleared once it is out of range', city.info().wrecks == 0 and cars[out.id].active == 0); BLIND = false
  print('-- a second chase uses the cars on their way home'); GIVEN = 0; local homes = city.info().home; own.want = 20; play(1); for k in pairs(T.keys) do cars[k]:place(vec3(own.x - 5, own.y - 80, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))) break end; city.wanted(4, 'again'); play(3); check('from ' .. homes .. ' to ' .. city.info().home, city.info().home < homes)
  check('no car was made on the way: ' .. all(), all() == total); city.stop(); play(0.2); local left = 0 for _, c in pairs(cars) do if c.active == 1 and c ~= own then left = left + 1 end end; check('all put away, cars still on the road: ' .. left, left == 0 and idle())
print(BAD and 'RESULT: FAILURES' or 'RESULT: all ok') return end
if os.getenv('PART') == 'teleport' then -- the player is put somewhere else in the middle of a chase with the helicopter: nobody may know where
  local heli = require('/lua/ge/extensions/policecommand/helicopter')
  local function put(n, v) own:place(vec3(positions[n].x + 2.5, positions[n].y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); own.path, own.pathI, own.want = order, tonumber(n:sub(2)) + 1, v end
  put('n3', 0); own.ghost = true; ext.options({heat = true, startHeat = 8}); go('Chase me'); select(3, ext.getChase()).noArrest = true; frames(1); own.want = 24
  local t = frames(120, function() local a = heli.state() return a and a.sees end); check('the helicopter is there and sees him after ' .. math.floor(t or 999) .. ' s', t ~= nil); frames(5)
  local a, ox, oy, best, far = heli.state(), own.x, own.y, nil, 0; local hx, hy = a.x, a.y
  for n, p in pairs(positions) do local d = math.sqrt((p.x - ox) ^ 2 + (p.y - oy) ^ 2) if tostring(n):match('^n%d+$') and tonumber(n:sub(2)) < #order - 3 and (d > far) then best, far = n, d end end
  put(best, 0); own.v = 0; frames(1); local c = ext.getChase(); a = heli.state()
  check(string.format('put %.0f m away: they have lost him at once', far), far > 300 and c.lost and not c.airSees and not a.sees); check(string.format('the helicopter has moved %.0f m in that second', math.sqrt((a.x - hx) ^ 2 + (a.y - hy) ^ 2)), (a.x - hx) ^ 2 + (a.y - hy) ^ 2 < 90 ^ 2)
  local near, air, back = 1e9, 0, nil
  back = frames(20, function() c = ext.getChase(); a = heli.state(); if a then air = math.max(air, math.sqrt((a.x - ox) ^ 2 + (a.y - oy) ^ 2)) end
    for _, u in ipairs(c.units) do if u.x and not u.out and not u.gone then near = math.min(near, math.sqrt((u.x - own.x) ^ 2 + (u.y - own.y) ^ 2)) end end return not c.lost end)
  check(string.format('20 s later: still lost, nearest police car came to %.0f m, the helicopter stayed within %.0f m of the old place', near, air), back == nil and near > 100 and air < 420)
  frames(150, idle); local _, m = ext.getState(); print('  in the end: ' .. tostring(m)); if not idle() then ext.stop() end check('all cleaned up', count() == 1)
print(BAD and 'RESULT: FAILURES' or 'RESULT: all ok') return end
if os.getenv('PART') == 'heat' then -- PART=heat: the heat system, for real, with a suspect that misbehaves
  local function radio(t) for _, e in ipairs(select(3, ext.getChase()).events) do if e.text:find(t, 1, true) then return true end end return false end
  local function out(m) local n = 0 for k, v in pairs(MODELS) do if k:find(m, 1, true) then n = n + v end end return n end
  local function put(n, v) own:place(vec3(positions[n].x + 2.5, positions[n].y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); own.path, own.pathI, own.want = order, tonumber(n:sub(2)) + 1, v end
  print('-- low heat'); put('n3', 0); ext.options({heat = true, startHeat = 1}); go('Chase me'); frames(0.1)
  check('two police cars at first', count() == 3); own.want = 16; own.ghost = true; frames(20); check('no push, no PIT at this level', not radio('PIT') and not radio('Bump'))
  ext.offence(20, 'test'); frames(110); check('heat went up by itself', select(1, ext.getChase()).heat.level >= 2 and radio('Heat is up')); local n = 0 for _, u in ipairs(select(1, ext.getChase()).units) do if not u.out then n = n + 1 end end; check('more cars now: ' .. n, n >= 3); ext.stop()
  print('-- high heat'); MODELS = {}; put('n3', 24); ext.options({startHeat = 9}); go('Chase me'); local most = 0
  frames(75, function() local n = 0 for _, u in ipairs(select(1, ext.getChase()).units) do if not u.out then n = n + 1 end end; most = math.max(most, n) end)
  local l = {} for k, v in pairs(MODELS) do l[#l + 1] = k .. ' x' .. v end table.sort(l); print('  cars: ' .. table.concat(l, ', ')); for _, e in ipairs(select(3, ext.getChase()).events) do print(string.format('  %5.1f %s', e.time, e.text)) end
  check('more than five police cars (' .. most .. ')', most > 5 and most <= 14); luck('a roadblock, spikes or a waiting interceptor', radio('roadblock') or radio('spikes') or radio('ready to intercept')); local kinds, k = {}, 0 for _, c in ipairs(select(2, ext.getChase()).sent) do if not kinds[c.car] then kinds[c.car] = true k = k + 1 end end check('several kinds of cars: ' .. k, k >= 3); check('never too many cars made (' .. maxCars .. ')', maxCars <= 21)
  frames(1 / 60); PICTURE = {}; frames(1 / 60); do local f = io.open('dev_tests/picture.txt', 'w') f:write(table.concat(PICTURE, '\n')) f:close() PICTURE = nil end
  print('-- out of sight'); BLIND = true; own.want = 60; frames(80, function() if os.getenv('WHY') and (WHYT or 0) < os.clock() then WHYT = os.clock() + 0.15; local c = ext.getChase(); local near = 1e9; for _, u in ipairs(c.units) do if not u.out then near = math.min(near, math.sqrt((u.x - own.x) ^ 2 + (u.y - own.y) ^ 2)) end end; print(string.format('unseen %.1f nearest %.0f speed %.0f heat %d air %s', c.unseen or -1, near, own.v * 3.6, c.heat.level, tostring((c.air or {}).sees))) end return radio('Lost sight') end); check('they lose it and search', radio('Lost sight')); own.want = 60; frames(45, function() return radio('caller') end); check('fast on the road: somebody calls', radio('caller')); own.want = 12; -- calm: no more calls
  local low, chain = 999, 0; frames(40, function() local c = ext.getChase(); chain = c.lost and chain + 1 or 0; if chain == 1 then low = c.heat.points end; return chain > 960 end); check('heat cools down once it is out of sight', select(1, ext.getChase()).heat.points < low - 8); local s = 0 for _, u in ipairs(select(1, ext.getChase()).units) do if u.solo and u.solo.job == 'search' then s = s + 1 end end; check('cars are searching: ' .. s, s >= 2)
  do local u for _, c in ipairs(select(1, ext.getChase()).units) do if not u and not c.out then u = c end end own.x, own.y = u.x + u.dx * 60, u.y + u.dy * 60 end -- it drives into the arms of one of them
  BLIND = false; own.want = 4; local took = 0
  local function nearest() local b, w = 1e9, '' for _, u in ipairs(select(1, ext.getChase()).units) do if u.x then local d = math.sqrt((u.x - own.x) ^ 2 + (u.y - own.y) ^ 2) w = w .. string.format(' %s:%.0fm %.0fm/s%s', u.name, d, u.speed or 0, u.out and ' out' or '') if d < b then b = d end end end return b, w end
  if TRACE then for _ = 1, 12 do frames(5); print('   ', nearest(), select(2, nearest()), radio('back on it')) end end
  frames(35, function() took = took + 1 return radio('back on it') end); check('found again', radio('back on it')); BLIND = true; own.want = 60; frames(150, idle); local _, m = ext.getState(); check('gets away in the end: ' .. m, idle() and m:find('got away')); check('recorded heat', #saved[2].tries[1].heatLog > 50 and saved[2].tries[1].heatNews); check('all cleaned up', count() == 1)
  luck('they wait with the engine up (' .. (STARTS[1] or 0) .. ') and go (' .. (STARTS[2] or 0) .. ')', (STARTS[1] or 0) > 50 and (STARTS[2] or 0) > 20)
  check('no strip left lying where it was made', not LYING); luck('strips: none left lying where they were made, ' .. (STRIPS_SET or 0) .. ' times put on the road', not LYING and (STRIPS_SET or 0) > 0); check('cars tuned ' .. (TUNES or 0) .. ' times', (TUNES or 0) > 6)
  do local g = saved[2].tries[1].gadgets; check(string.format('gadgets: EMP %d, grappler %d; engine cut %d times, %d pulls, %d net calls', g.emp.used, g.grappler.used, EMPS or 0, PULLS or 0, NETS or 0), g.emp.used + g.grappler.used > 0) end
  do local l = {} for k, n in pairs(HUD and HUD.states or {}) do l[#l + 1] = k .. ' ' .. n end table.sort(l); check('display: ' .. tostring(HUD and HUD.PoliceChaseHud) .. ' messages, ' .. tostring(HUD and HUD.PoliceChaseRoads) .. ' street maps; ' .. table.concat(l, ', '), HUD and HUD.PoliceChaseHud > 300 and (HUD.PoliceChaseRoads or 0) > 0 and HUD.last.on == false) end
do local l = {} for k, n in pairs(FX or {}) do l[#l + 1] = k .. ' ' .. n end table.sort(l); check('warning sounds: ' .. table.concat(l, ', '), #l >= 2); check('warnings and words on the display: ' .. (WARNED or 0) .. ', ' .. (SAID or 0), (WARNED or 0) > 20 and (SAID or 0) > 0) end
luck('light on the spike strips: ' .. (DECALS or 0) .. ' frames, up to ' .. (DECALS_MOST or 0) .. ' pictures, ' .. (LAMPS_MADE or 0) .. ' lamps, none left', (DECALS or 0) > 30 and (LAMPS_MADE or 0) >= 2 and next(LAMPS) == nil)
do -- the display between two chases
  print('-- the display stays on'); local n = HUD.PoliceChaseHud; frames(6); check('off: nothing is sent between two chases', HUD.PoliceChaseHud == n and HUD.last.on == false)
  ext.showDisplay(true); frames(2); check('on: ' .. HUD.PoliceChaseHud - n .. ' messages in 2 s, ' .. tostring(HUD.last.st), HUD.PoliceChaseHud - n > 20 and HUD.last.on and HUD.last.st == 'idle' and HUD.last.heat == nil and not (HUD.last.warn and HUD.last.warn[1]))
  ext.showDisplay(false); frames(0.2); check('and off again', HUD.last.on == false) ext.showDisplay(true) end
do -- a job calls the police while the player drives (Beam for Speed)
  print('-- called while driving'); BLIND = false; ext.stop(); put('n3', 24); check('cars can be made ready beforehand', ext.prepare()); go(); check('and nothing runs yet', idle() and count() == 1); frames(10)
  local before = own.v; ext.options({startHeat = 5}); ext.startOnPlayer(); go(); check('the player drives on', own.v > before - 2 and own.v > 15); frames(0.1)
  local far, near, off = 0, 1e9, 0; for _, u in ipairs(select(1, ext.getChase()).units) do local c = cars[u.id]; local d = math.sqrt((c.x - own.x) ^ 2 + (c.y - own.y) ^ 2); far, near = math.max(far, d), math.min(near, d); if math.abs(c.x - own.x) > 9 and math.abs(c.y - own.y) > 9 then off = off + 1 end end
  check(string.format('they come from behind, %.0f to %.0f m away', near, far), near > 30 and far < 130); frames(12)
  local d, b = 1e9 for _, u in ipairs(select(1, ext.getChase()).units) do if u.x and not u.out then d = math.min(d, math.sqrt((u.x - own.x) ^ 2 + (u.y - own.y) ^ 2)) end end; check(string.format('and are on it 12 s later: %.0f m', d), d < 40); ext.stop() end
print(BAD and 'RESULT: FAILURES' or 'RESULT: all ok') return
end
print('-- refuses to start with traffic on'); traffic = 'on'; go('Quick test'); frames(0.1); check('stayed idle', idle() and count() == 1); traffic = 'off'
print('-- quick test'); go('Quick test'); frames(0.05); check('4 cars added, own car hidden, camera on suspect', count() == 5 and own.active == 0 and playerId ~= own.id)
frames(120, idle); local r = ext.getResults()
check('one try, passed', idle() and #r == 1 and r[1].pass); check('cars removed, own car back', count() == 1 and own.active == 1 and playerId == own.id)
check('results saved with trace', saved and saved[1]:find('boxtest_') and #saved[2].tries[1].trace > 50)
print('-- two speeds, two tries, cars reused'); ext.startAuto({50, 80}, 2); go(); frames(500, idle); check('four tries passed', #r == 4 and r[1].pass and r[4].pass and maxCars == 5 and r[1].contacts == 0)
do local n = 0 for _ in pairs(TEXTS) do n = n + 1 end check('no names above the police cars (' .. n .. ')', n == 0) end ext.options({labels = true})
do -- the switch in the police window is the road view of Beam for Speed: the old one showed nothing without a chase
  local was, on_ = beamforspeed_main, false
  local road = {isOn = function() return on_ end}
  beamforspeed_main = setmetatable({roadView = road, toggleRoadView = function() on_ = not on_ end}, {__index = was})
  press = 'Show the roads and where everybody'; frames(0.1); local first = on_
  press = 'Show the roads and where everybody'; frames(0.1)
  check('the switch in the police window turns the road view on and off', first and not on_)
  beamforspeed_main = was
end
print('-- stop halfway'); ext.startAuto({80}, 1); go(); frames(10); press = 'Stop'; frames(0.1); check('stopped run was saved', saved[2].tries[1].reason == 'stopped by you' and #saved[2].tries[1].trace > 20); check('all cleaned up', idle() and count() == 1 and own.active == 1 and playerId == own.id)
print('-- a police car is deleted by the user'); ext.startAuto({80}, 1); go(); frames(5); for id, c in pairs(cars) do if id ~= own.id and id ~= playerId then c:delete() break end end frames(0.1); check('all cleaned up', idle() and count() == 1 and own.active == 1)
print('-- box me in, then squeeze'); own:place(vec3(positions.n3.x + 2.5, positions.n3.y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); go('Chase me'); frames(0.05); own.manual = 15; frames(25); local _, m = ext.getState(); check('running, still in own car', not idle() and playerId == own.id and count() == 4); own.manual = 0; frames(25); check('several plays used and announced', (RADIO or 0) >= 2); ext.stop(); check('own car kept', count() == 1); check('your drive was saved', saved[2].tries[1].mode == 'player' and #saved[2].tries[1].radio >= 2 and #saved[2].tries[1].trace > 100)
local n = 0; for t in pairs(TEXTS) do n = n + 1; assert(not t:find('off by')) end; check('labels say many different things (' .. n .. ')', n > 6)
print('-- police cars get wrecked and replaced')
own:place(vec3(positions.n12.x + 2.5, positions.n12.y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); go('Chase me'); frames(4); own.manual = 14; own.ghost = true; local known, victims = {}, {}
for id, c in pairs(cars) do known[id] = true; if id ~= own.id and c.active == 1 then victims[#victims + 1] = c end end
table.sort(victims, function(a, b) return a.id < b.id end)
check('reserve car is hidden', #victims == 3 and count() == 4 and hidden() >= 3); victims[1].flipped = true; frames(4.5); check('wrecked car is switched off and left there', victims[1].disabled and cars[victims[1].id] and not victims[1].target)
check('fresh car not sent at once', count() == 4); frames(8); local out, driving = 0, 0; for _, c in pairs(cars) do if c.disabled then out = out + 1 elseif c.target then driving = driving + 1 end end
check('the reserve took its place, no new car needed', count() == 5 and out == 1 and driving == 3)
victims[2].jam = 0; frames(6); check('wriggling on the spot: still trying', not victims[2].disabled); own.manual = 14
local gone = frames(60, function() return victims[2].disabled or victims[2].active == 0 end); check(string.format('wriggling, never standing still: given up on or taken away after %.0f s', 6 + (gone or 99)), gone ~= nil and gone > 7) -- it had been standing for 14 s before: 28 s in all
victims[2].jam = nil; frames(12); for i = 1, 8 do driving = 0; for _, c in pairs(cars) do if c.target then driving = driving + 1 end end if driving == 3 then break end frames(0.5) end check('second one replaced as well (' .. count() .. ' cars)', driving == 3 and count() <= 7)
frames(20); local fresh; for id, c in pairs(cars) do if c.target and c ~= victims[3] then c.flipped = true end end; victims[3].flipped = true; frames(5); check('all three out at once: chase waits for new ones', not idle()); for _, c in pairs(cars) do c.flipped = nil end; frames(30); driving = 0; for _, c in pairs(cars) do if c.target then driving = driving + 1 end end
check('new cars on the way again, never more than 7 cars (' .. driving .. ' driving, ' .. count() .. ' cars)', driving >= 1 and count() <= 7)
for id, c in pairs(cars) do if c.disabled then c:delete() break end end; frames(1); check('removing a wreck by hand does not end the chase', not idle())
ext.stop(); own.manual = 0; check('recorded who was wrecked and who joined', #saved[2].tries[1].out >= 4 and #saved[2].tries[1].joined >= 3); check('all cleaned up', count() == 1)
print('-- knocked out, and what the radio says about standing')
own:place(vec3(positions.n12.x + 2.5, positions.n12.y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); go('Chase me'); frames(4); own.manual, own.ghost = 14, true; frames(6)
do
  local chase, _, team = ext.getChase(); team.noArrest = true
  local function said(t) local n = 0 for _, e in ipairs(team.events) do if e.text:find(t, 1, true) then n = n + 1 end end return n end
  local u = chase.units[1]
  ext.jolt(u.id, 8); check('8 g: shaken, drives on', not u.out); ext.jolt(u.id, 12); check('12 g from a wall or a colleague: drives on', not u.out); ext.jolt(u.id, 20); check('20 g from a wall: out', u.out and said('the crew is out') == 1)
  local v = chase.units[2]; TOUCHED = {own.id, v.id}; frames(1 / 60); TOUCHED = nil; ext.jolt(v.id, 12); check('12 g from the suspect: out, a new one is asked for', v.out and v.text == 'Knocked out' and said('took a hit of 12 g, the crew is out. Requesting') == 1)
  ext.jolt(v.id, 30); check('only once', said('the crew is out') == 2); ext.jolt(999, 30)
  frames(15); own.manual = 14; frames(4); local before, st = said('Suspect has stopped'), said('stuck'); own.manual = 0; frames(3.5); own.manual = 14; frames(4)
  check('a short stop: nobody talks about it', said('Suspect has stopped') == before and said('stuck') == st)
  own.manual = 0; frames(9); check('a long stop: it has stopped, said once, not stuck', said('Suspect has stopped') == before + 1 and said('stuck') == st)
  own.manual = 14; frames(4); check('and off again', said('Suspect is moving again') >= 1)
  own.manual = 0; own.revs = 1; frames(10); check('full throttle and going nowhere: stuck, not stopped', said('Suspect is stuck') == 1 and said('Suspect has stopped') == before + 1)
  own.revs, own.manual = nil, 14; frames(4); check('got free', said('got free') == 1); ext.stop(); own.manual, own.ghost = 0, nil
  check('starts: ' .. (STARTS[1] or 0) .. ' x engine up, ' .. (STARTS[2] or 0) .. ' x go', true)
end
print('-- the suspect stops: arrested without a touch')
own:place(vec3(positions.n3.x + 2.5, positions.n3.y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); own.v = 0; own.manual = 0; TEXTS = {}; go('Chase me'); frames(20)
local function drawn(t) for k in pairs(TEXTS) do if k:find(t, 1, true) then return true end end return false end
check('nobody is arrested for sitting in a parked car', not drawn('In custody') and not drawn('Arrest'))
own.manual = 14; frames(12); own.manual = 0; local took = frames(40, function() return drawn('In custody') end); check(string.format('stopped: arrested %.0f s later', took or 99), took ~= nil and drawn('Arrest'))
local near = 0; for id, c in pairs(cars) do if c ~= own and c.active == 1 then local d = math.sqrt((c.x - own.x) ^ 2 + (c.y - own.y) ^ 2); if d < 25 then near = near + 1 end end end; luck('police cars stand round it (' .. near .. ')', near >= 2)
own.ghost = true; own.manual = 14; frames(3); check('drives off after the arrest: still arrested', idle() or not drawn('Arrest: 0')); local over = frames(12, idle); check(string.format('and the chase is over for good (%.0f s later)', over or 99), over ~= nil and idle()); frames(3); check('it does not start again', idle()); if not idle() then ext.stop() end own.manual, own.ghost = 0, nil
print('-- watch an AI driver'); own:place(vec3(positions.n3.x + 2.5, positions.n3.y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); go('Watch them'); frames(0.05); check('own car hidden, camera on suspect', own.active == 0 and playerId ~= own.id and count() == 5)
frames(14); PICTURE = {}; frames(1 / 60); do local f = io.open('dev_tests/picture.txt', 'w') f:write(table.concat(PICTURE, '\n')) f:close() PICTURE = nil end
frames(200, idle); check('chase ended and cleaned up', idle() and count() == 1 and own.active == 1 and playerId == own.id); print('  ' .. saved[2].tries[1].reason)
do local t = 0 for k in pairs(TEXTS) do if k:find('your') == nil then t = t + 1 end end check('AI suspect is called "it", not "you"', t > 0) end
print('-- the thinking windows and the radio voices')
do
  local function seen(t) for k in pairs(WORDS) do if k:find(t, 1, true) then return true end end end
  for _, t in ipairs({'Box it in', 'If they had to pick', 'Weighed up', 'Patience with the box', 'Going nowhere', 'Fresh car in', 'Arrest', 'You:', 'Suspect:', 'next turn right', 'No road to follow', 'The game\'s AI is driving', 'Slowest spot', 'Boxes escaped', 'ago: '}) do check('window says "' .. t .. '"', seen(t)) end
  check('drawings made (' .. SHAPES .. ' shapes, ' .. (DOTS or 0) .. ' route dots, ' .. (TOOLTIPS or 0) .. ' tooltips), clipping closed', SHAPES > 1000 and (DOTS or 0) > 100 and (TOOLTIPS or 0) > 10 and CLIP == 0)
  print('  longest text: ' .. WIDEST .. ' ' .. WIDEST_TEXT)
  local heard, n = {}, 0 for _, c in ipairs(CLIPS) do heard[c] = (heard[c] or 0) + 1 end local l = {} for c, k in pairs(heard) do n = n + 1 l[#l + 1] = c .. ' x' .. k end table.sort(l) print('  clips: ' .. table.concat(l, ', '))
  check('voices heard: ' .. n .. ' different clips', n >= 12 and (heard.cmd_pursuit_1 or heard.cmd_pursuit_2) and not (heard.a1_pursuit_1 or heard.a1_pursuit_2) and (heard.cmd_arrest_1 or heard.cmd_arrest_2))
  own:place(vec3(positions.n3.x + 2.5, positions.n3.y, 0), quatFromDir(vec3(0, 1, 0), vec3(0, 0, 1))); local before = #CLIPS; press = 'Play a voice clip'; frames(0.1); check('test button plays a clip', #CLIPS == before + 1)
end
print('-- paused in the middle of a chase'); ext.startAuto({80}, 1); go(); frames(8); saved = nil
for _ = 1, 20 do ext.onUpdate(1 / 60, 0) end check('a short stop does not save', saved == nil)
for _ = 1, 40 do ext.onUpdate(1 / 60, 0) end
check('a pause saves the recording so far', saved and saved[2].tries[1].reason == 'still going on' and #saved[2].tries[1].trace > 20 and #saved[2].tries[1].jobLog > 2)
do local first = saved for _ = 1, 200 do ext.onUpdate(1 / 60, 0) end check('only once per pause', saved == first) end
frames(1); check('the chase goes on', not idle()); ext.stop(); check('in the end there is one recording, not two', #saved[2].tries == 1 and saved[2].tries[1].reason == 'stopped by you')
print('-- map closes mid test'); ext.startAuto({80}, 1); go(); frames(3); saved = nil; ext.onClientEndMission(); check('the map closes: recording saved', saved and saved[2].tries[1].reason == 'the map was closed'); cars = {}; level = nil; frames(0.1); check('no errors after map close', idle())
do local l = {} for k, n in pairs(HUD and HUD.states or {}) do l[#l + 1] = k .. ' ' .. n end table.sort(l); check('display: ' .. tostring(HUD and HUD.PoliceChaseHud) .. ' messages, ' .. tostring(HUD and HUD.PoliceChaseRoads) .. ' street maps; ' .. table.concat(l, ', '), HUD and HUD.PoliceChaseHud > 300 and (HUD.PoliceChaseRoads or 0) > 0 and HUD.last.on == false) end
print(BAD and 'RESULT: FAILURES' or 'RESULT: all ok')
