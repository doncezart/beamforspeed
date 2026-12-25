-- Random events on the road: somebody pulled over, a breakdown, an accident, a bank convoy to rob ... The rules are in lib/event*.lua,
-- this file only connects them with the game. life.lua starts it, feeds it with W every frame and gives it the services in o.

local M = {}

local core = require('/lua/ge/extensions/beamforspeed/lib/eventcore')
local small = require('/lua/ge/extensions/beamforspeed/lib/eventkinds')
local robbery = require('/lua/ge/extensions/beamforspeed/lib/eventrobbery')
local routes = require('/lua/ge/extensions/beamforspeed/lib/raceRoute')
local cash                         -- cashview.lua: the circle behind the truck and the bags of money. false: could not be loaded

local STEP = 0.1                   -- s between two steps of the rules
local city                         -- the running events, nil while the mode is off
local density = 1
local stock = {}                   -- the full vehicles, made on the loading screen: what -> id
local faults = {}
local touched, wait, quickWait = {}, 0, 0
local budget = 12               -- small lines for the log: so many at once, then one every six seconds
local out = {}                     -- for the display, the same table every time
local hint = {}

local function safely(what, fn, ...)
  if not fn then return end
  local ok, a, b, c, d, e, f, g, h, i = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h, i end
  if not faults[what] then
    faults[what] = true
    log('W', 'beamforspeed_events', what .. ' failed: ' .. tostring(a))
  end
end

local function send(id, text)
  local veh = id and getObjectByID(id)
  if veh then veh:queueLuaCommand(text) end
end

local function where(id)
  local o = id and map.objects[id]
  if not o then return end
  local d, speed = o.dirVec, math.sqrt(o.vel.x ^ 2 + o.vel.y ^ 2)
  if not d then return o.pos.x, o.pos.y, o.pos.z, speed end
  local flat = math.max(0.01, math.sqrt(d.x * d.x + d.y * d.y))
  return o.pos.x, o.pos.y, o.pos.z, speed, d.x / flat, d.y / flat, o.vel.x, o.vel.y, o.dirVecUp and o.dirVecUp.z or 1
end

-- the same for somebody who is driven from here, into the table t
local function pose(id, t)
  local x, y, z, _, dx, dy, vx, vy, up = where(id)
  if not x or not dx then return end
  if not t.length then
    local veh = getObjectByID(id)
    t.length, t.width = veh and veh.getInitialLength and veh:getInitialLength() or 5, veh and veh.getInitialWidth and veh:getInitialWidth() or 2
  end
  t.id, t.x, t.y, t.z, t.dx, t.dy, t.vx, t.vy, t.up, t.speed = id, x, y, z, dx, dy, vx, vy, up, vx * dx + vy * dy
  return t
end

-- minor: one of the many small things in a chase, only so many of them
local function note(text, minor)
  if minor and not M.chatty then
    if budget < 1 then return end
    budget = budget - 1
  end
  log('I', 'beamforspeed', text)
end

local function roads() -- the road network for somebody who flees. nil: none, then the traffic drives him
  local gp = map.getGraphpath and map.getGraphpath()
  if not gp or not gp.graph or not next(gp.graph) then return end
  local rules = map.getRoadRules and map.getRoadRules() or {}
  return routes.new(gp.graph, gp.positions, gp.radius, rules.rightHandDrive and -1 or 1)
end
local spot
local function closest(x, y, z)
  spot = spot or vec3()
  spot:set(x, y, z or 0)
  return map.findClosestRoad(spot)
end

local function damage(id)
  local o = id and map.objects[id]
  return o and o.damage or nil
end

-- every call to somebody else's file goes through here: a fault over there must not stop the events
local function guarded(o)
  local g = {random = o.random or math.random, mph = o.mph}
  for _, name in ipairs({'say', 'earn', 'guide', 'crime', 'wanted', 'ear'}) do
    g[name] = function(...) return safely(name, o[name], ...) end
  end
  g.busy = function(...) if not o.busy then return true end return safely('busy', o.busy, ...) end
  g.traffic = {}
  for _, name in ipairs({'park', 'take', 'giveBack', 'goTo', 'free', 'vanish', 'spot', 'tell', 'where', 'hidden', 'sendAway'}) do
    -- looked up at the call: the traffic may be loaded again. the last three are extras it need not have
    if o.traffic[name] or name ~= 'where' and name ~= 'hidden' and name ~= 'sendAway' then
      g.traffic[name] = function(...) return safely('traffic.' .. name, o.traffic[name], ...) end
    end
  end
  g.send = function(id, text) return safely('A command to a car', send, id, text) end
  g.where = function(id) return safely('Where a car is', where, id) end
  g.damage = function(id) return safely('The damage of a car', damage, id) end
  g.pose = function(id, t) return safely('Where the driver is', pose, id, t) end
  g.log = note
  g.net, g.closest = safely('Reading the roads', roads), closest
  if cash then
    g.cash = {}
    for _, name in ipairs({'place', 'zone', 'bag', 'off'}) do g.cash[name] = function(...) return safely('The money, ' .. name, cash[name], ...) end end
  end
  return g
end

-- o: the services of the contract. o.density: 0 none, 1 normal, 2 many. o.mph: miles in the texts
function M.start(o)
  M.stop()
  faults, wait = {}, 0
  if not o or not o.traffic then return false end
  if o.density then density = o.density end
  if cash == nil then
    local ok, m = pcall(require, '/lua/ge/extensions/beamforspeed/cashview')
    cash = ok and type(m) == 'table' and m or false
    if not ok then log('W', 'beamforspeed_events', 'without the view of the money: ' .. tostring(m)) end
  end
  if cash and rawget(_G, 'createObject') then safely('The shapes of the money', cash.prepare) end
  local kinds = {}
  for _, list in ipairs({small.LIST, robbery.LIST}) do for _, k in ipairs(list) do kinds[#kinds + 1] = k end end
  city = core.new(guarded(o), kinds)
  city.density, city.stock = density, stock
  budget, quickWait = 12, 0
  if rawget(_G, 'beamforspeed_events') == nil then rawset(_G, 'beamforspeed_events', M) M.global = true end -- the car that flees reports to it
  return true
end

function M.stop()
  if not city then return end
  safely('The end of the events', city.stop, city)
  if cash then safely('The money goes', cash.remove) end
  city = nil
  if M.global then rawset(_G, 'beamforspeed_events', nil) M.global = nil end
  for id in pairs(touched) do touched[id] = nil end
end

function M.update(W, dt)
  if not city or not W or dt <= 0 then return end
  if W.touching then for _, id in ipairs(W.touching) do touched[id] = true end end
  budget = math.min(12, budget + dt / 6)
  if cash then safely('The money', cash.update, W.me, dt) end
  quickWait = quickWait + dt
  if quickWait >= 0.05 then
    safely('Driving somebody', city.quick, city, W, math.min(quickWait, 0.2))
    quickWait = 0
  end
  wait = wait + dt
  if wait < STEP then return end
  local step = math.min(wait, 0.5)
  wait = 0
  safely('The events', city.update, city, W, step, touched)
  for id in pairs(touched) do touched[id] = nil end
end

-- puts what the display needs into its message
function M.fields(hud)
  hud.event, hud.target, hud.passed = nil, nil, nil
  if not city then return end
  local v, p = city.view, city.prompt
  hud.target = not v.on and city.sign or nil -- the card of a money transport right in front of the player
  local now = city.engaged
  out.info = v.on and now and now.rule.info and now.rule.info[now.phase] or nil -- what this is about, for as long as it goes on
  if v.on then
    out.partName = v.partName
    out.title, out.text, out.left, out.part, out.tone, out.x, out.y = v.title, v.text, v.left, v.part, v.tone, v.x, v.y
    hud.event = out
  elseif city.outro.left > 0 then -- how it ended stays for a while
    local o = city.outro
    out.partName = nil
    out.title, out.text, out.left, out.part, out.tone, out.x, out.y = o.title, o.text, nil, nil, o.tone, nil, nil
    hud.event = out
  end
  -- he has driven on: the words about it go. Nobody has to take part in anything
  local since = not v.on and city.told and city.time - city.told.toldAt or 0
  hud.passed = since > 1.2 and since < 2.5 or nil
  if not v.on and p.on and p.text and not hud.prompt then -- somebody else's chance is not painted over
    hint.text, hint.key = p.text, p.key
    hud.prompt = hint
  end
end

-- For the circle: what the player is after now, or the chance right in front of him. Nothing is shown from far away
local marks, mark = {}, {kind = 'event'}
function M.marks()
  marks[1] = nil
  if not city or not city.me then return marks end
  local v, p, me = city.view, city.prompt, city.me
  if v.on and v.x and (v.x - me.x) ^ 2 + (v.y - me.y) ^ 2 > 100 then
    mark.x, mark.y, mark.z, mark.name = v.x, v.y, me.z, v.title
    marks[1] = mark
  elseif p.on then
    mark.x, mark.y, mark.z, mark.name = p.x, p.y, p.z, p.name
    marks[1] = mark
  end
  return marks
end

-- The full vehicles the events would like to have. Without them everything else still works.
-- The van is the lightest tow truck of the game: 4700 beams, against 5300 for the pickup, 7600 and 9700 for the semis
function M.needs()
  return {
    {model = 'md_series', config = 'vehicles/md_series/md_70_armored_bank.pc', what = 'bank'},
    {model = 'van', config = 'vehicles/van/h45_rollback.pc', what = 'tow'},
    -- the escort of the biggest transport: the same 4x4 the police have, so the game has most of it in memory already. spare: GB that have to be
    -- free on top of the usual. Without the second one a patrol car drives in front, without the first there is no such transport
    {model = 'starlander', config = 'vehicles/starlander/wagon_hardtop_armor_police.pc', what = 'armor', spare = 0.5},
    {model = 'starlander', config = 'vehicles/starlander/wagon_hardtop_armor_police.pc', what = 'armor2', spare = 1.5},
  }
end

-- id: the vehicle that was made for it, hidden. nil: somebody else needs it now, or it is gone
function M.stock(what, id) stock[what] = id end

-- true while a vehicle of the stock stands somewhere for an event: nobody else may use it then
function M.uses(what) return city ~= nil and stock[what] ~= nil and city:uses(what) end

-- busted, or stopped and fined: call it before the chase counts as over
function M.onBusted() if city then safely('Busted', city.busted, city) end end

function M.isRunning() return city ~= nil and city.engaged ~= nil end

-- Real cars that belong to an event right now: nobody else may move or remove them
function M.owns(id)
  if not city then return false end
  for _, list in ipairs({city.events, city.left}) do
    for _, e in ipairs(list) do for _, a in ipairs(e.actors) do if a.held and a.id == id then return true end end end
  end
  return false
end

-- Cars the player is asked to stop or push: hitting them is no offence
function M.mayHit(id)
  if not city or not id then return false end
  for _, e in ipairs(city.events) do -- the bank truck and its guards: that is a robbery, not an accident. The police come for it when it is time
    if e.kind == 'stolen' and e.car and e.car.id == id then return true end -- whoever stole a car calls nobody, also when the first touch is how it begins
    if e.rule.robbery then for _, a in ipairs(e.actors) do if a.id == id then return true end end end
  end
  local e = city.engaged
  if not e then return false end
  local a = (e.kind == 'manhunt' and e.runner) or ((e.kind == 'drunk' or e.kind == 'lane') and e.car)
  return a and a.id == id or false
end

-- What the car of somebody who flees says about itself: grip of the ground, broken wheels, + 10 for a dead engine
function M.onGetaway(id, grip, broken)
  local e = city and city.engaged
  if not e then return end
  for _, a in ipairs(e.actors) do if a.id == id then a.grip, a.broken = grip, broken end end
end

-- 0 none, 1 normal, 2 many
function M.setDensity(n) density = math.max(0, math.min(2, tonumber(n) or 1)) if city then city.density = density end end

-- For the test window
function M.force(kind) return city and safely('Forcing an event', city.force, city, kind) or false end
function M.kinds()
  local list = {}
  for _, l in ipairs({small.LIST, robbery.LIST}) do for _, k in ipairs(l) do list[#list + 1] = {id = k.id, title = k.title} end end
  return list
end
function M.info()
  if not city then return end
  local list = {}
  for _, e in ipairs(city.events) do list[#list + 1] = {kind = e.kind, phase = e.phase, dist = e.dist, time = e.time, x = e.x, y = e.y} end
  return {events = list, left = #city.left, count = city.count, next = city.wait, last = city.last}
end

return M
