-- The dispatcher: how many police cars are out, which ones, where fresh ones join, and roadblocks, spike strips, funnels and
-- cars from side roads. How much it sends depends on the heat (lib/heat.lua).
-- Everything the game has to do is handed in as G, so this can be tested outside BeamNG.
--
-- Making a new car freezes the game for most of a second, bringing back a hidden one does not. So all cars are made before the
-- chase (garage -> the game spawns them -> stock) and during a chase only hidden cars and far-away wrecks are used.
--
-- S, the running chase: units, wrecks, replacements (lists), suspect, tracker, team, heat (or nil: fixed team), level,
--    lost, patrol (the search, see lib/search.lua), need (see fleet.weight), maxCars, replace, net, graph, positions, habits (optional, see lib/habits.lua)
-- G: place(id, x, y, z, dx, dy) = show it there, repaired;  hide(id);  remove(id);  command(id, text)
--    route(x, y, z, dx, dy, length) -> {nodes, points, length, radius, oneWay};  seen(x, y, z);  side() -> 1 = drives on the right;
--    radius(x, y, z) -> half the width of the road there
-- G, optional: clear(ax, ay, az, bx, by, bz) -> can somebody in a car at a see a car at b;  memory() -> GB of free memory;  maySpawn() -> true when a freeze does no harm;  spawn(data, x, y, z, dx, dy) -> id,
--    length, width (only used then);  edges(x, y, z, dx, dy, half) -> left, right: true = beside the road is a wall or a steep
--    slope, false = open and flat, nil = not known;  recall() -> true when a patrol car of the traffic is in the garage again;  log(text)

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local tactics = require('/lua/ge/extensions/policecommand/lib/tactics')
local backup = require('/lua/ge/extensions/policecommand/lib/backup')
local support = require('/lua/ge/extensions/policecommand/lib/support')
local fleet = require('/lua/ge/extensions/policecommand/lib/fleet')
local heats = require('/lua/ge/extensions/policecommand/lib/heat')
local roadnet = require('/lua/ge/extensions/policecommand/lib/roadnet')
local roadline = require('/lua/ge/extensions/policecommand/lib/roadline')
local roadblock = require('/lua/ge/extensions/policecommand/lib/roadblock')
local funnel = require('/lua/ge/extensions/policecommand/lib/funnel')
local habits = require('/lua/ge/extensions/policecommand/lib/habits')
local officers = require('/lua/ge/extensions/policecommand/lib/officers')
local rammer = require('/lua/ge/extensions/policecommand/lib/rammer')

local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max

M.MOST = 10                    -- police cars awake at the same time at most, wrecks and all: with more even a fast computer drops to 30 frames per second
M.SEATS = 14                   -- police cars in the chase at most, whatever the settings say. The radio has voices for the first eight
local SPARE = 5                -- cars in the garage on top of the ones that chase
local ENOUGH, FEW = 3, 6       -- of these spare cars so many are made whatever the memory says: without them a chase runs dry. FEW: for so
                               -- many chasers at most, more seats must never cost memory that is not there
local CAR_GB, KEEP_GB = 0.35, 2 -- memory one car takes, and what has to stay free
local CITY = 17                -- cars in the garage of the city, patrol cars and all, when there is memory for them: all seats and three more
local CITY_GB, CITY_KEEP = 0.3, 1.1 -- measured there: 0.3 GB a car, also for a second one of the same model. The traffic takes another 0.4 GB on top
local PAUSE, PAUSE_SLOW = 5, 9  -- s between two cars that join, once enough of them chase; the second when the computer cannot keep up
local HOPELESS, HOPELESS_TIME = 350, 12 -- m and s: this car will not catch up any more
local WALK = 4                 -- s until somebody has dragged away a strip that nobody holds
local WANTED = {long = 1, short = 2} -- strips in the garage
local OTHER_SIDE = 0.15       -- how often a strip starts from the lanes of the oncoming traffic
local WAITING = {ram = true, lead = true, side = true, intercept = true, post = true, gate = true, rolling = true}
local ALONE, ALONE_TIME = 130, 4 -- m and s: nobody is anywhere near it
local STRIPS_FROM = 5          -- the heat at which strips come by the clock
local AHEAD = 2                -- fresh cars waiting up the road at a time
local STRIPS = {
  short = {model = 'spikestrip', config = 'flex4', length = support.SHORT},
  long  = {model = 'spikestrip', config = 'flex8', length = support.LONG},
}

-- Everything back to how a car of the traffic has it: see release() in vehicle/extensions/policecommand/driver.lua
M.RELEASE = 'if policecommand_driver then (policecommand_driver.release or policecommand_driver.off)() end'

local Dispatch = {}
Dispatch.__index = Dispatch

function M.new(S, G, random)
  return setmetatable({S = S, G = G, random = random or math.random, hidden = {}, lent = {}, missing = {}, strips = {}, sites = {}, sent = {},
    number = 0, timer = 0, supportIn = 12, swapIn = 0, spikesIn = 30, danger = {}, dangerPool = {}}, Dispatch)
end

local function inA(u) return ' in ' .. (u.vehicle:find('^[aeiou]') and 'an ' or 'a ') .. u.vehicle end
local function gap(a, b) return sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) end

---------------------------------------------------------------------------------------------------
-- Seats and names
---------------------------------------------------------------------------------------------------

local TEAMS = {'Alpha', 'Bravo', 'Charlie', 'Delta'}
function M.nameOf(seat) return TEAMS[math.min(4, math.ceil(seat / 4))] .. ' ' .. seat - 4 * (math.min(4, math.ceil(seat / 4)) - 1) end

function M.seatOf(name)
  local team, n = tostring(name):match('(%a+) (%d+)$')
  n = tonumber(n)
  for i, t in ipairs(TEAMS) do if n and t == team then return n + 4 * (i - 1) end end
  return n
end

-- A unit of this kind with this vehicle. The seat gives it its name and team; without one it is read from the name.
function M.newUnit(id, name, kind, length, width, seat, random)
  seat = seat or M.seatOf(name) or 1
  local u, k = tactics.newUnit(id, M.nameOf(seat), length, width), fleet.KINDS[kind]
  u.seat, u.team, u.lead = seat, seat <= 4 and 1 or 2, false
  u.car, u.vehicle, u.power = kind, k.name, k.power
  u.contact, u.offroader = k.contact or false, (k.offroad or 0) >= 0.4
  u.noBar = not k.bar or nil -- see Team:strikeKind
  u.officer = officers.new(seat, random)
  return u
end

function Dispatch:leaders() -- the lowest seat in use leads
  local found = {}
  for _, u in ipairs(self.S.units) do
    local first = not u.out and u.team and not found[u.team]
    u.lead = first or false
    if first then found[u.team] = true end
  end
end

function Dispatch:seat(slot)
  local units = self.S.units
  -- its wreck may have been sent somewhere else in the meantime and its seat given away: whoever sits there would be on the road for good, unknown to everybody
  if slot and not (units[slot] and not units[slot].out) then return slot end
  for i, u in ipairs(units) do if u.gone then return i end end
  if #units < M.SEATS then return #units + 1 end
end

function Dispatch:free(x, y)
  for _, c in ipairs(self.S.civilians or {}) do if (c.x - x) ^ 2 + (c.y - y) ^ 2 < 12 * 12 then return false end end -- somebody who just drives here
  for _, list in ipairs({self.S.units, self.S.wrecks, self.strips}) do
    for _, u in ipairs(list) do if not u.gone and u.x and (u.x - x) ^ 2 + (u.y - y) ^ 2 < 15 * 15 then return false end end
  end
  return true
end

function Dispatch:counts()
  local on, have = 0, {}
  for _, u in ipairs(self.S.units) do
    if not u.out then
      on = on + 1
      have[u.car or ''] = (have[u.car or ''] or 0) + 1
    end
  end
  return on, have
end

-- Cars that cost computing time: those that chase and the wrecks they left behind
function Dispatch:awake()
  local n = 0
  for _, list in ipairs({self.S.units, self.S.wrecks}) do for _, u in ipairs(list) do if not u.gone then n = n + 1 end end end
  return n
end

---------------------------------------------------------------------------------------------------
-- The garage
---------------------------------------------------------------------------------------------------

function M.data(kind) return STRIPS[kind] or fleet.KINDS[kind] end

-- What still has to be made before a chase that starts at this heat, the most important first: a list of {kind, data}.
-- Hand every finished car to stock(). Cars that are already there count.
-- S.patrols: how many ordinary patrol cars to have as well. They drive about in the traffic (see lend), and because of them the rest
-- of the garage is always the same: nothing may be made while the player drives.
function Dispatch:garage(level, maxCars)
  local S, G = self.S, self.G
  local have, cars = {}, 0
  local function count(c)
    have[c.car] = (have[c.car] or 0) + 1
    if not STRIPS[c.car] then cars = cars + 1 end
  end
  for _, c in ipairs(self.hidden) do count(c) end
  for _, c in pairs(self.lent) do count(c) end
  for _, u in ipairs(S.units) do if not u.gone then count(u) end end
  for _, w in ipairs(S.wrecks) do count(w) end
  for _, s in ipairs(self.strips) do have[s.kind] = (have[s.kind] or 0) + 1 end

  local city = (S.patrols or 0) > 0
  local size = city and max(CITY, maxCars + SPARE) or maxCars + SPARE
  local free = G.memory and G.memory()
  local list, new = {}, 0
  local room = free and max(0, math.floor((free - KEEP_GB - (S.reserve or 0)) / CAR_GB)) or 99
  if city and free then room = max(room, math.floor((free - CITY_KEEP) / CITY_GB)) end
  local least = max(0, min(maxCars, FEW) + ENOUGH - cars) -- the heat goes up during a chase, and nothing new is made then
  room = max(room, least)
  local wanted, patrols = {}, S.patrols or 0
  for i = 1, patrols do wanted[i] = fleet.PATROL[(i - 1) % #fleet.PATROL + 1] end
  if city then
    -- chosen once: whoever asks again gets the same list, and only what is not there yet is made
    if not self.crew or #self.crew < size - patrols then self.crew = fleet.crew(size - patrols, S.ratio, self.missing, self.random) end
    for i = 1, size - patrols do wanted[#wanted + 1] = self.crew[i] end
  else for _, kind in ipairs(fleet.garage(heats.tier(level), size - patrols, self.missing)) do wanted[#wanted + 1] = kind end end
  self.crewText = city and table.concat(self.crew, ', ', 1, max(0, min(size, cars + room) - patrols)) or nil -- for the log
  for i, kind in ipairs(wanted) do
    if self.missing[kind] then kind = kind == 'ram' and not self.missing.heavy and 'heavy' or not self.missing.interceptor and not fleet.KINDS[kind].weak and 'interceptor' or 'cruiser' end
    if i == 4 then -- the strips are small; they come before the spare cars
      for _, strip in ipairs({'long', 'short'}) do
        for _ = (have[strip] or 0) + 1, self.missing[strip] and 0 or WANTED[strip] do list[#list + 1] = {kind = strip, data = STRIPS[strip]} end
      end
    end
    if (have[kind] or 0) > 0 then have[kind] = have[kind] - 1
    elseif self.missing[kind] then -- this game does not have it
    elseif new < room then new = new + 1; list[#list + 1] = {kind = kind, data = fleet.KINDS[kind]} end
  end
  self.stocked = {free = free, cars = cars, new = new, size = size} -- for the log
  -- left over from a chase at another heat: some may stay, the rest makes room
  local extra = cars + new - size - 2
  for i = #self.hidden, 1, -1 do
    if extra <= 0 then break end
    local c = self.hidden[i]
    if not STRIPS[c.car] and (have[c.car] or 0) > 0 then
      have[c.car], extra = have[c.car] - 1, extra - 1
      table.remove(self.hidden, i)
      G.remove(c.id)
    end
  end
  return list
end

-- puts a car (or strip) in the garage: hidden, ready to appear anywhere
function Dispatch:stock(id, kind, length, width)
  self.G.hide(id)
  self.hidden[#self.hidden + 1] = {id = id, car = kind, length = length, width = width}
end

-- Cars on the road that are not in a chase: they belong to the traffic, or are on their way home. entry: see stock()
function Dispatch:lend(kinds) -- takes them out of the garage and hands them over. kinds: {[kind] = how many}
  local list = {}
  for i = #self.hidden, 1, -1 do
    local c = self.hidden[i]
    if (kinds[c.car] or 0) > 0 then
      kinds[c.car] = kinds[c.car] - 1
      table.remove(self.hidden, i)
      self.lent[c.id], list[#list + 1] = c, c
    end
  end
  return list
end

function Dispatch:takeBack(id) -- it is in the garage again
  local c = self.lent[id]
  if not c then return false end
  self.lent[id] = nil
  self:stock(id, c.car, c.length, c.width)
  return true
end

-- the chase is over: everything goes back to the garage
-- keep(u, wreck): true when somebody else looks after this car from now on, it stays where it is
function Dispatch:reset(keep)
  local S = self.S
  for _, list in ipairs({S.units, S.wrecks}) do
    for _, u in ipairs(list) do
      if not u.gone then
        local wreck = u.out and true or false
        u.gone, u.out = true, true -- a wreck can be in both lists
        if wreck and u.sound then wreck = false end -- it only stood in the crowd round the suspect, there is nothing wrong with it (see M.release in boxTest.lua)
        self.G.command(u.id, wreck and 'if policecommand_driver then policecommand_driver.disable() end' or M.RELEASE)
        self.lent[u.id] = {id = u.id, car = u.car, length = u.length, width = u.width}
        if not (keep and u.x and not u.joining and keep(u, wreck)) then self:takeBack(u.id) end
      end
    end
    for i = #list, 1, -1 do list[i] = nil end
  end
  for i = #self.strips, 1, -1 do self:pickUpStrip(i) end
  for i = #S.replacements, 1, -1 do S.replacements[i] = nil end
  if S.team and S.team.wrecks then S.team.wrecks = {} end
  self.sites, self.sent, self.number, self.timer, self.supportIn, self.swapIn = {}, {}, 0, 0, 12, 0
  self.spikesIn = 30 -- no strip right at the start
  self.sideIn, self.ramIn, self.idleFor, self.minute = 25, nil, 0, nil
  self.check, self.spikesAhead, self.over = nil, nil, nil
end

function Dispatch:forget(id) -- somebody deleted this car
  if self.lent[id] then self.lent[id] = nil return true end
  for i, c in ipairs(self.hidden) do if c.id == id then table.remove(self.hidden, i) return true end end
  for i, c in ipairs(self.strips) do if c.id == id then self:takeStrip(i) return true end end
end

-- a wreck nobody will miss: far away and out of sight. In front of the player it stays, also when it is only small any more
local IN_VIEW = 700 -- m
function Dispatch:canRecall(w, far)
  return w.out and not w.gone and w.x and gap(w, self.S.suspect) > far and not self.G.seen(w.x, w.y, w.z, IN_VIEW)
end

function Dispatch:dropWreck(w)
  local S = self.S
  w.gone = true
  for i, other in ipairs(S.wrecks) do if other == w then table.remove(S.wrecks, i) break end end
  for i, other in ipairs(S.team.wrecks or {}) do if other == w then table.remove(S.team.wrecks, i) break end end
end

-- how many of each kind could be sent right now. used: some of them that are already spoken for
function Dispatch:available(used)
  local S, have = self.S, {}
  for _, c in ipairs(self.hidden) do have[c.car] = (have[c.car] or 0) + 1 end
  if S.suspect and S.suspect.x then
    for _, list in ipairs({S.units, S.wrecks}) do
      for _, w in ipairs(list) do if self:canRecall(w, 120) then have[w.car] = (have[w.car] or 0) + 1 end end
    end
  end
  for kind, n in pairs(used or {}) do have[kind] = (have[kind] or 0) - n end
  return have
end

function Dispatch:mayMake() return self.G.maySpawn and self.G.spawn and self.G.maySpawn() or false end

-- The last car that can come out of a side road stays in the garage for that, as long as there is another one to send
function Dispatch:keepOne(stock, blocked, level)
  local able, others, last = 0, 0, nil
  for id, k in pairs(fleet.KINDS) do
    local n = blocked[id] and 0 or max(0, stock[id] or 0)
    if k.side and level >= k.heat[1] then able, last = able + n, n > 0 and id or last elseif not k.only then others = others + (k.slow and 0 or n) end
  end
  if able == 1 and others > 0 then blocked[last], stock[last] = true, 0 end
end

-- When it is serious the ordinary patrol cars stay out of the chase while there is a better car, or will be one in a moment: a wreck that
-- comes back repaired. They may still stand in a roadblock. Returns true when it is worth waiting.
local WAIT_BETTER = 12 -- s at most, and only while enough others chase
function Dispatch:noWeak(stock, blocked, on)
  local S, level = self.S, self.S.heat.level
  if level <= fleet.WEAK_UNTIL then return false end
  local better, weak = false, false
  for id, k in pairs(fleet.KINDS) do
    if (stock[id] or 0) > 0 and not blocked[id] then
      if k.weak then weak = true elseif not k.slow and not k.only then better = true end
    end
  end
  if better then
    self.waitBetter = nil
    for id in pairs(fleet.KINDS) do if fleet.weak(id, level) then stock[id], blocked[id] = 0, true end end
    return false
  end
  if not weak or on < (heats.PLAN[level].least or 0) then return false end
  local soon = false
  for _, list in ipairs({S.wrecks, S.units}) do for _, w in ipairs(list) do soon = soon or w.out and not w.gone and not fleet.weak(w.car, level) end end
  if not soon then return false end
  self.waitBetter = self.waitBetter or S.team.time or 0
  return (S.team.time or 0) - self.waitBetter < WAIT_BETTER
end

-- Which car to send. nil = nothing there that could do it.
function Dispatch:choose(role, used)
  local S = self.S
  local stock = self:available(used)
  local blocked = {}
  if S.heat and S.heat.level >= rammer.LEVEL and self.ramIn then stock.ram = 0 end -- it has something better to do
  if not self.hidden[1] and (self:mayMake() or not self.sent[1]) then blocked = self.missing -- nothing made yet: what would be good?
  else for id in pairs(fleet.KINDS) do blocked[id] = (stock[id] or 0) <= 0 or nil end end
  S.need.role = role
  local level = S.heat and S.heat.tier or 3
  if S.heat and role ~= 'side' then self:keepOne(stock, blocked, level) end
  if not S.heat and role ~= 'side' and not blocked.interceptor then return 'interceptor' end
  S.need.ratio = S.suspect and S.suspect.ratio or S.ratio
  local on, have = self:counts()
  if S.heat and role ~= 'block' and role ~= 'side' and self:noWeak(stock, blocked, on) then return end
  for id in pairs(fleet.KINDS) do
    if not blocked[id] and fleet.weight(id, level, S.need, have) > 0 then return fleet.choose(level, S.need, have, blocked, self.random) end
  end
  return fleet.nearest(level, S.need, stock)
end

-- fetches a car of this kind: id, length, width, or nil
function Dispatch:vehicle(kind, x, y, z, dx, dy)
  local S, G = self.S, self.G
  local found
  for i, c in ipairs(self.hidden) do if c.car == kind then found = table.remove(self.hidden, i) break end end
  if not found and S.suspect and S.suspect.x then
    for _, list in ipairs({S.wrecks, S.units}) do
      for _, w in ipairs(list) do if not found and w.car == kind and self:canRecall(w, 120) then found = w end end
    end
    if found then self:dropWreck(found) end
  end
  if found then
    G.place(found.id, x, y, z, dx, dy)
    return found.id, found.length, found.width
  end
  if self:mayMake() then
    local id, length, width = G.spawn(M.data(kind), x, y, z, dx, dy)
    if not id then self.missing[kind] = true end
    return id, length, width
  end
end

---------------------------------------------------------------------------------------------------
-- Cars in and out of the chase
---------------------------------------------------------------------------------------------------

-- puts a car of this kind on the road as a new unit. Returns the unit, or nil
-- A car that is already on the road joins from where it is. entry: {id, car, length, width, x, y, z, dx, dy, speed}
function Dispatch:adopt(slot, entry)
  slot = self:seat(slot)
  if not slot or not entry then return end
  local known = self.lent[entry.id] or entry
  self.lent[entry.id] = nil
  local u = self:enter(slot, known.car, entry.id, known.length, known.width, entry.x, entry.y, entry.z, entry.dx, entry.dy)
  u.joining, u.speed, u.adopted = nil, entry.speed or 0, true
  return u, slot
end

function Dispatch:join(slot, kind, x, y, z, dx, dy)
  slot = self:seat(slot)
  if not slot or not kind then return end
  local id, length, width = self:vehicle(kind, x, y, z, dx, dy)
  if not id then return end
  return self:enter(slot, kind, id, length, width, x, y, z, dx, dy), slot
end

-- one line in the log for every kind that cannot get the power it should have against this suspect, see fleet.tune
function Dispatch:limited(kind)
  local S, tier = self.S, self.S.heat and self.S.heat.tier
  if not self.G.log or not tier or tier < 2 or not S.suspect or not S.suspect.ratio then return end
  self.told = self.told or {}
  if (self.told[kind] or 0) >= tier then return end
  self.told[kind] = tier
  local got, want = fleet.strength(kind, tier, S.suspect.ratio, S.tough)
  self.G.log(string.format('Power: %s has %.0f hp per tonne in this chase%s, the suspect %.0f', fleet.KINDS[kind].name, got, got < want * 0.95 and string.format(', wanted %.0f', want) or '', S.suspect.ratio))
end

function Dispatch:enter(slot, kind, id, length, width, x, y, z, dx, dy)
  local S = self.S
  local old = S.units[slot]
  if old and old.out and not old.gone then -- the wreck stays, its seat and name go to the new car
    old.name = old.name .. ' (wreck)'
    S.wrecks[#S.wrecks + 1] = old
  end
  self.number = self.number + 1
  local u = M.newUnit(id, nil, kind, length, width, slot, self.random)
  u.x, u.y, u.z, u.dx, u.dy, u.joining, u.text = x, y, z, dx, dy, 0.7, 'Joining the chase'
  S.units[slot] = u
  self:leaders()
  self.sent[#self.sent + 1] = {unit = u.name, car = kind, slot = slot, x = x, y = y}
  self:limited(kind)
  return u
end

-- out of the chase without a wreck: the car is hidden and can come back somewhere else
-- slot: somebody else gets its seat. Only needed without heat, with heat the desk fills up by itself (see update)
function Dispatch:leave(u, slot)
  u.out, u.gone, u.doing, u.solo, u.slot, u.goalS, u.goalX, u.cars, u.path = true, true, nil, nil, nil, nil, nil, nil, nil
  self.G.command(u.id, M.RELEASE)
  self:stock(u.id, u.car, u.length, u.width)
  self:leaders()
  if slot and self.S.replace and not self.S.heat then self.S.replacements[#self.S.replacements + 1] = {slot = slot, wait = 6} end
end

-- The road from the suspect on, or back the way it came. One-way roads only give the legal direction: then the answer is nil,
-- because a car put there would face the wrong way.
function Dispatch:road(way, length)
  local sus, tracker = self.S.suspect, self.S.tracker
  local dx, dy = tracker.dx * way, tracker.dy * way
  local road = self.G.route(sus.x, sus.y, sus.z, dx, dy, length)
  if not road or not road.points[2] then return end
  local _, ex, ey = roadline.at(road.points, 1)
  if ex and ex * dx + ey * dy > 0 then return road end
end

local JOBS = {ram = true, intercept = true, post = true, gate = true, side = true, lead = true, block = true} -- these wait for the suspect

-- a car that is of no use where it is, for a job somewhere else: one that fell behind, or the last one of a pack that is too
-- big anyway. Nobody sees it go.
function Dispatch:spare()
  local S = self.S
  local best, far, pack = nil, 0, 0
  for _, u in ipairs(S.units) do if not u.out and not (u.solo and JOBS[u.solo.job]) then pack = pack + 1 end end
  local crowded = S.heat and (pack > min(heats.PLAN[S.heat.level].size, S.maxCars) or (S.fewer or S.decoy) and self:counts() > self:most())
  local near = S.fewer and crowded and 62 or crowded and 90 or 999
  for _, u in ipairs(S.units) do
    if not u.out and not u.joining and u.x and not (u.solo and JOBS[u.solo.job]) then
      local away = gap(u, S.suspect)
      local enough = min((u.behindFor or 0) > 5 and 220 or 999, near)
      if away < enough then away = 0 end
      if away > far and not self.G.seen(u.x, u.y, u.z) then best, far = u, away end
    end
  end
  if best then self:leave(best) return true end
end

-- Would a car that appears here, standing still and heading dx, dy, be in front of a police car that comes up behind it?
-- patient: also keep out of the way of those that are still further off
function Dispatch:inTheWay(x, y, dx, dy, patient)
  for _, u in ipairs(self.S.units) do
    if not u.out and u.x then
      local rx, ry = x - u.x, y - u.y
      local dist, speed = sqrt(rx * rx + ry * ry), u.speed or 0
      if rx * dx + ry * dy > -10 and dist < max(35, speed * (patient and 7 or 3)) and (speed < 3 or rx * u.dx + ry * u.dy > 0.3 * dist) then return true end
    end
  end
  return false
end

-- The team is about to box the suspect in and has nobody in front of it (boxin.lua): one car from ahead, whatever it takes
function Dispatch:frontCar(on)
  local S = self.S
  local plan = S.team.boxIn
  if not plan or plan.done or not plan.call or S.lost or S.suspect.speed < 9 then return end
  for _, r in ipairs(S.replacements) do if r.box then return end end
  for _, u in ipairs(S.units) do if not u.out and u.solo and u.solo.job == 'lead' then return end end
  local full = on >= S.maxCars or self:awake() + #S.replacements >= self:most() -- wrecks take up room as well
  if full or not next(self:available()) then -- everybody is busy: the one furthest back is of no use to a box
    local best, far = nil, 60
    for _, u in ipairs(S.units) do
      if not u.out and not u.joining and u.x and u ~= plan.beside and u ~= plan.rear and not (u.solo and JOBS[u.solo.job]) then
        local away = gap(u, S.suspect)
        if away > far and not self.G.seen(u.x, u.y, u.z) then best, far = u, away end
      end
    end
    if best then self:leave(best) elseif full then return end
  end
  table.insert(S.replacements, {wait = 0.1, ahead = true, box = plan})
end

-- It got away from all of them at once, after a roadblock for example: somebody comes from ahead right now, not when the last one has given up
function Dispatch:leftBehind(on)
  local S = self.S
  local nearest, last, far = 1e9, nil, 0
  for _, u in ipairs(S.units) do
    if not u.out and u.solo and WAITING[u.solo.job] then self.alone = 0 return end -- somebody is waiting for it already
    if not u.out and u.x then
      local away = gap(u, S.suspect)
      nearest = min(nearest, away)
      if not u.joining and away > far and not (u.solo and JOBS[u.solo.job]) and not self.G.seen(u.x, u.y, u.z) then last, far = u, away end
    end
  end
  self.alone = nearest > ALONE and S.team.fled and not S.lost and S.suspect.speed > 14 and (self.alone or 0) + 1 or 0
  if self.alone < ALONE_TIME then return end
  for _, r in ipairs(S.replacements) do if r.ahead then return end end
  if self:awake() >= min(S.maxCars, self:most()) or not next(self:available()) then
    if not last then return end
    self:leave(last)
  end
  self.alone = -8 -- time for it to work
  table.insert(S.replacements, {wait = 0.1, ahead = true})
end

-- A fresh car: ahead of the suspect if that is asked for or just luckier, else behind it
function Dispatch:fresh(r)
  local S, G = self.S, self.G
  local sus, tracker, team = S.suspect, S.tracker, S.team
  local lane, free, seen = G.side(), function(...) return self:free(...) end, G.seen
  local low = S.patrols and (S.heat and S.heat.tier or 3) == 1
  if low and G.patrol and not r.box then -- the nearest patrol car out of the traffic comes over
    local u = self:adopt(r.slot, G.patrol(sus))
    if u then
      u.joining = 0.01 -- started like the others, in the next frame
      team:say(u.name .. ' is joining the chase' .. (S.heat and inA(u) or ''), 'joining', u)
      return true
    end
    if self:counts() > 0 then return false end -- one patrol car is enough for a traffic stop, nobody appears out of nowhere
  end
  local waiting = 0
  for _, u in ipairs(S.units) do if not u.out and u.solo and u.solo.job == 'lead' then waiting = waiting + 1 end end
  local ahead = not S.lost and sus.speed > 6 and waiting < AHEAD and (r.ahead or team.wantAhead or self.random() < 0.4)
  local kind = ahead and self:choose('ahead')
  if kind then
    local road = self:road(1, 900)
    if road then
      local x, y, z, dx, dy = support.ahead(road.points, sus.x, sus.y, sus.speed, road.oneWay and 0 or road.radius * 0.5 * lane, free, seen)
      local onward = x and G.route(x, y, z, dx, dy, 1200)
      if onward and onward.length >= 250 then
        local _, ex, ey = roadline.at(onward.points, 1)
        local u = ex * dx + ey * dy > 0.5 and self:join(r.slot, kind, x, y, z, dx, dy)
        if u then
          u.solo = {job = 'lead', line = roadnet.newLine(onward.points), time = 0}
          u.start = max(7, r.box and min(24, sus.speed * 0.5) or 0) -- for a box it has to be up to speed when the suspect gets there
          team:say(u.name .. ' is waiting up ahead' .. (S.heat and inA(u) or ''), 'ahead', u)
          return true
        end
      end
    end
  end
  if r.box then return S.team.boxIn ~= r.box or not r.box.call end -- only in front is any use. Not wanted any more = done
  kind = self:choose()
  if not kind then return false end
  local behind = self:road(-1, 380)
  r.tried = (r.tried or 0) + 1 -- once a second. A few seconds more cost less than a pile-up of the whole pack
  local anywhere = free
  free = function(x, y, z, dx, dy) return anywhere(x, y, z) and not self:inTheWay(x, y, dx, dy, r.tried < 8) end
  local x, y, z, dx, dy
  if behind then x, y, z, dx, dy = backup.spot(behind.points, sus.x, sus.y, behind.oneWay and 0 or behind.radius * 0.5 * lane, free, seen) end
  if not x then -- no road behind it: follow the suspect's own tracks
    local trail = tracker:cameFrom()
    if trail[2] then x, y, z, dx, dy = backup.spot(trail, sus.x, sus.y, 0, free, seen) end
  end
  local u = x and self:join(r.slot, kind, x, y, z, dx, dy)
  if not u then return false end
  -- it comes at speed, unless there is a bend right there
  u.start = 12
  if behind then
    local at = roadline.progress(behind.points, x, y)
    if support.straight(behind.points, at, -1, 60, 9999) >= 60 then u.start = max(12, min(27, sus.speed * 0.85)) end
  end
  team:say(u.name .. ' is joining the chase' .. (S.heat and inA(u) or ''), 'joining', u)
  return true
end

---------------------------------------------------------------------------------------------------
-- Roadblocks, spike strips, funnels, side roads
---------------------------------------------------------------------------------------------------

function Dispatch:strip(kind, x, y, z, dx, dy, site, unit)
  local id = self:vehicle(kind, x, y, z, dx, dy)
  if not id then return end
  local s = {id = id, kind = kind, length = STRIPS[kind].length, x = x, y = y, z = z, dx = dx, dy = dy, time = 0, site = site, unit = unit}
  self.strips[#self.strips + 1] = s
  site.strips[#site.strips + 1] = s
  return s
end

function Dispatch:takeStrip(i) -- off the lists
  local s = table.remove(self.strips, i)
  for k, other in ipairs(s.site.strips) do if other == s then table.remove(s.site.strips, k) break end end
  return s
end

function Dispatch:pickUpStrip(i)
  local s = self:takeStrip(i)
  self:stock(s.id, s.kind, s.length)
end

-- the road from a place on, as {x, y, z} points with the place itself first
local function onward(points, x, y, z, length)
  local at, total = roadline.progress(points, x, y)
  local list = {{x, y, z}}
  for d = 10, length, 10 do
    if at + d > total then break end
    local p = roadline.at(points, at + d)
    list[#list + 1] = {p.x, p.y, p.z}
  end
  return list
end

-- how many cars may be involved at the same time, whatever they do
function Dispatch:most()
  local S = self.S
  local plan = S.heat and heats.PLAN[S.heat.level]
  local total = plan and plan.total or 99
  if S.decoy then total = max(2, math.ceil(total / 2)) end -- half of them follow somebody else
  if S.fewer then total = min(total, S.fewer) end -- the computer cannot keep up: see beamforspeed/lib/pace.lua
  return min(total, S.maxCars + (plan and plan.total and 4 or 2), M.MOST)
end

-- At speed they fall behind quickly: then others have to come at once. Round a slow suspect that only makes a crowd
function Dispatch:rushed() return not self.S.fewer and self.S.suspect and (self.S.suspect.speed or 0) > 18 or false end

-- So many chase in any case, also when wrecks take up the rest
function Dispatch:floor()
  local plan = self.S.heat and heats.PLAN[self.S.heat.level]
  return min(plan and plan.least or 0, self.S.fewer and 3 or 9)
end

-- how many of them work up the road and do not chase, and how many stand ready in the garage
local SPECIAL = {post = true, gate = true, side = true, ram = true}
function Dispatch:special()
  local n = 0
  for _, u in ipairs(self.S.units) do if not u.out and u.solo and SPECIAL[u.solo.job] then n = n + 1 end end
  return n
end
function Dispatch:ready()
  local n = 0
  for _, c in ipairs(self.hidden) do if not STRIPS[c.car] and c.car ~= 'ram' then n = n + 1 end end
  return n
end

-- May another car join the pack? Once enough of them chase, the last ones in the garage are for what waits up the road. When nothing
-- could be set up there for a while, only one is kept.
function Dispatch:keepsBack(pack)
  local S = self.S
  local plan = S.heat and heats.PLAN[S.heat.level]
  if not plan or not plan.support then return false end
  -- few seats because of the computer: without one or two kept free there would never be a roadblock or a strip
  if S.fewer and pack >= self:floor() and self:awake() + #S.replacements >= self:most() - max(0, (S.fewer >= 8 and 2 or 1) - self:special()) then return true end
  if pack < plan.least then return false end
  return self:ready() <= max(0, min(plan.hold, (self.idleFor or 0) > 25 and 1 or 9) - self:special())
end

-- how many seats are left for cars that are not part of the pack
function Dispatch:room()
  return self:most() - self:awake() - #self.S.replacements
end

-- Cars and strips at a place on the road. spot: see support.block. Returns the site and the names, or nil
-- shut: from edge to edge, see support.across
function Dispatch:build(spot, points, most, shut)
  local S, G = self.S, self.G
  local offset = S.tracker.roadOffset
  local lane = offset and abs(offset) > 0.6 and (offset > 0 and 1 or -1) or G.side() -- the side it drives on, not the side it should
  local kinds, sizes, used = {}, {}, {}
  for i = 1, most do
    local kind = self:choose('block', used)
    if not kind then break end
    used[kind] = (used[kind] or 0) + 1
    kinds[i], sizes[i] = kind, {fleet.KINDS[kind].length or 4.9, fleet.KINDS[kind].width or (fleet.KINDS[kind].slow and 2.3 or 1.95)}
    for _, c in ipairs(self.hidden) do if c.car == kind and c.length then sizes[i] = {c.length, c.width or 1.95} break end end
  end
  if not kinds[1] then return end
  local places = shut and support.across(sizes, spot.radius, spot.left, spot.right)
  if shut and not places then return end
  local lunges = not shut and support.lunge(sizes[1], spot.radius, lane, spot.left, spot.right)
  if lunges and self.random() < (S.heat and heats.PLAN[S.heat.level].lunge or 0) then places = {lunges}
  elseif not shut then places = support.layout(sizes, spot.radius, lane, spot.left, spot.right) end
  local site = {x = spot.x, y = spot.y, z = spot.z, dx = spot.dx, dy = spot.dy, radius = spot.radius, left = spot.left, right = spot.right,
    kind = places[1].close and 'anticipating' or 'static', cars = {}, strips = {}, line = onward(points, spot.x, spot.y, spot.z, 90), lane = lane, shut = shut}
  local x, y, z, dx, dy = spot.x, spot.y, spot.z, spot.dx, spot.dy
  local names = {}
  for i, p in ipairs(places) do
    local c, s = math.cos(p.angle), math.sin(p.angle) * p.nose
    local u = self:join(nil, kinds[i], x + dy * p.aside + dx * p.along, y - dx * p.aside + dy * p.along, z, dx * c + dy * s, dy * c - dx * s)
    if u then
      u.solo = {job = 'post', time = 0, site = site, home = p.aside, rest = p.rest, close = p.close, px = u.x, py = u.y, nx = u.dx, ny = u.dy}
      u.text = shut and 'Closing the road' or 'Roadblock'
      site.cars[#site.cars + 1], names[#names + 1] = u, u.name
    end
  end
  if not names[1] then return end
  self.sites[#self.sites + 1] = site
  return site, names
end

-- The road ahead with its junctions, or nil. exits: roads it can take there instead of going straight on
function Dispatch:ahead()
  local S = self.S
  local road = self:road(1, 760)
  if not road then return end
  local junctions, d = {}, 0
  for i, n in ipairs(S.graph and road.nodes or {}) do
    if i > 1 then d = d + sqrt((road.points[i][1] - road.points[i - 1][1]) ^ 2 + (road.points[i][2] - road.points[i - 1][2]) ^ 2) end
    local links, exits = 0, 0
    for other, edge in pairs(S.graph[n] or {}) do
      links = links + 1
      local a, b = S.positions[n], S.positions[other]
      if other ~= road.nodes[i - 1] and other ~= road.nodes[i + 1] and (edge.drivability or 1) >= 0.25 and a and b then
        local on = 0
        for _ in pairs(S.graph[other] or {}) do on = on + 1 end
        if on > 1 or gap(a, b) > 60 then exits = exits + 1 end -- not just a driveway
      end
    end
    if links > 2 then junctions[#junctions + 1] = {at = d, exits = exits} end
  end
  return road, junctions
end

-- One spike strip at a place where it can be avoided. Returns false when there is no such place: then there is none.
function Dispatch:spikes()
  local S, G = self.S, self.G
  local sus, team = S.suspect, S.team
  if self.strips[1] or (self.spikesIn or 0) > 0 then return false, 'one is out' end
  local have = self:available()
  if (have.short or 0) + (have.long or 0) < 1 then return false, 'no strip in the garage' end
  if self:room() < 1 and not self:spare() then return false, 'all seats taken' end
  local kind = self:choose('block')
  local road, junctions = self:ahead()
  if not kind then return false, 'no car for it' end
  if not road then return false, 'no road ahead' end
  local spot = support.spikes(road.points, sus.x, sus.y, sus.speed, {free = function(...) return self:free(...) end, seen = G.seen, junctions = junctions, have = have,
    radius = function(...) return G.radius(...) or road.radius end})
  if not spot then return false, 'no place on this road where it could be avoided' end
  local lane = G.side() * (self.random() < OTHER_SIDE and -1 or 1) -- the lanes of its own direction, with a surprise now and then
  local k = fleet.KINDS[kind]
  local lies = support.strip(spot.radius, lane, have, spot.why, {k.length or 4.9, k.width or (k.slow and 2.3 or 1.95)})
  local x, y, z, dx, dy = spot.x, spot.y, spot.z, spot.dx, spot.dy
  local site = {x = x, y = y, z = z, dx = dx, dy = dy, radius = spot.radius, spikes = true, why = spot.why, open = {at = lies.openAt, width = lies.openWidth}, cars = {}, strips = {},
    line = onward(road.points, x, y, z, 90), lane = lane}
  local p = lies.car
  local c, s = math.cos(p.angle), math.sin(p.angle) * p.nose
  local u = self:join(nil, kind, x + dy * p.aside + dx * p.along, y - dx * p.aside + dy * p.along, z, dx * c + dy * s, dy * c - dx * s)
  if not u then return false end
  u.solo = {job = 'post', time = 0, spikes = true, site = site, home = p.aside, px = u.x, py = u.y, nx = u.dx, ny = u.dy}
  u.text = 'Holding the spike strip'
  site.cars[1] = u
  self.sites[#self.sites + 1], self.spiked = site, (self.spiked or 0) + 1
  for _, s in ipairs(lies.pieces) do self:strip(s.kind, x + dy * s.aside + dx * s.along, y - dx * s.aside + dy * s.along, z, dx, dy, site, u) end
  if not site.strips[1] then site.spikes, site.open = false, nil return true end
  team:say(string.format('%s has a spike strip %s%.0f m ahead, on the %s side', u.name, spot.why == 'junction' and 'behind the junction, ' or '', spot.d, lane > 0 and 'right' or 'left'), 'spikes_set', u)
  return true
end

-- The road straight on is closed right behind a junction, from edge to edge: it has to take another one. Never in a race, its road is
-- the only one there
local SHUT_FROM, SHUT = 5, 0.45 -- from this heat on, share of the roadblocks
function Dispatch:closedRoad()
  local S, G = self.S, self.G
  local sus = S.suspect
  if not S.graph or S.racing then return false end
  local road = self:road(1, 760)
  if not road or not road.nodes then return false end
  local spot = support.shut(S.graph, S.positions, road, sus.x, sus.y, sus.speed, {free = function(...) return self:free(...) end, seen = G.seen, edges = G.edges, clear = G.clear,
    ring = function(a, b) local e = (S.graph[a] or {})[b] return e and e.oneWay and funnel.ring(S.graph, S.positions, a, b) end,
    radius = function(...) return G.radius(...) or road.radius end})
  if not spot then return false end
  local need = support.cars(spot.radius)
  local pack = self:counts() - self:special()
  local seats = self:most() - (self:awake() - pack) - self:floor() -- those that have to chase in any case keep theirs
  while self:room() < min(need, seats) and self:spare() do end
  seats = min(need, seats, self:room())
  if seats < 2 then return false end
  local site, names = self:build(spot, road.points, seats, true)
  if not site then return false end
  S.team:say(string.format('%s close the road %.0f m ahead, behind the junction', table.concat(names, ', ', 1, #names - 1) .. (names[2] and ' and ' or '') .. names[#names], spot.d), 'roadblock_set', site.cars[1])
  self.shut = (self.shut or 0) + 1
  return true
end

function Dispatch:roadblock()
  local S, G = self.S, self.G
  local sus, team = S.suspect, S.team
  if S.heat.level >= SHUT_FROM and self.random() < SHUT and self:closedRoad() then return true end
  local room = self:room()
  if room < 1 and self:spare() then room = 1 end
  if room < 1 or not self:choose('block') and not (self:spare() and self:choose('block')) then return false end
  local road, junctions = self:ahead()
  if not road then return false end
  local free = function(...) return self:free(...) end
  if S.heat.level >= 7 and S.graph and room >= 2 and self.random() < 0.35 then
    local done = self:funnel(road, room, free)
    if done then return true end
  end
  local at = {}
  for i, j in ipairs(junctions) do at[i] = j.at end
  local spot = support.block(road.points, sus.x, sus.y, sus.speed, {free = free, seen = G.seen, edges = G.edges, junctions = at, clear = G.clear, bridge = S.heat.level >= heats.BRIDGES,
    radius = function(...) return G.radius(...) or road.radius end})
  if not spot then return false end
  -- on a long straight the suspect sees it a kilometre away: wait a moment, there may be a bend or a hill further on
  if spot.poor then self.poor = (self.poor or 0) + 1; if self.poor < 6 then return false end end
  self.poor = 0
  local most = min(room, S.heat.level >= 6 and spot.radius > 3 and 2 or 1)
  local site, names = self:build(spot, road.points, most)
  if not site then return false end
  team:say(table.concat(names, ' and ') .. string.format(' set up a roadblock %.0f m ahead', spot.d), 'roadblock_set', site.cars[1])
  return true
end

-- Side roads shut by parked cars, so that it stays on course for the roadblock
function Dispatch:funnel(road, room, free)
  local S, G = self.S, self.G
  local sus, team = S.suspect, S.team
  local used, gates = {}, 0
  for _ = 1, min(3, room) do
    local kind = self:choose('block', used)
    if kind then used[kind], gates = (used[kind] or 0) + 1, gates + 1 end
  end
  gates = min(2, gates - 1) -- one of them goes to the roadblock
  if gates < 1 then return false end
  local plan = funnel.plan(S.graph, S.positions, road.nodes, sus.x, sus.y, sus.speed, {free = free, seen = G.seen, cars = gates})
  if not plan or not plan.trap or not plan.gates[1] then return false end
  local t = plan.trap
  local radius = G.radius(t.x, t.y, t.z) or road.radius
  local spot = {x = t.x, y = t.y, z = t.z, dx = t.dx, dy = t.dy, d = t.d, radius = radius}
  if G.edges then spot.left, spot.right = G.edges(t.x, t.y, t.z, t.dx, t.dy, radius) end
  local trap, names = self:build(spot, road.points, 1)
  if not trap then return false end
  local closed = {}
  for i = 1, min(gates, #plan.gates) do
    local g = plan.gates[i]
    -- the junction: the point of the main road nearest to the gate
    local at = roadline.progress(road.points, g.x, g.y)
    local j = roadline.at(road.points, at)
    local rx, ry = g.x - j.x, g.y - j.y
    local len = sqrt(rx * rx + ry * ry)
    local u = len > 1 and self:join(nil, self:choose('block'), g.x, g.y, g.z, g.dx, g.dy)
    if u then
      local site = {x = g.x, y = g.y, z = g.z, dx = -rx / len, dy = -ry / len, radius = G.radius(g.x, g.y, g.z) or 3, gate = true, trap = trap,
        cars = {u}, strips = {}, line = onward(road.points, j.x, j.y, j.z, 60)}
      table.insert(site.line, 1, {g.x, g.y, g.z})
      u.solo = {job = 'gate', time = 0, site = site, home = 0}
      u.text = 'Closing off the side road'
      self.sites[#self.sites + 1], closed[#closed + 1] = site, u.name
    end
  end
  team:say((closed[1] and table.concat(closed, ' and ') .. (closed[2] and ' close the side roads, ' or ' closes the side road, ') or '')
    .. names[1] .. string.format(' blocks the road %.0f m ahead', t.d), closed[1] and 'funnel_start' or 'roadblock_set', trap.cars[1])
  return true
end

-- A fast car at an angle across one lane that comes after the suspect as soon as that is close: see roadblock.lua. Sometimes two of them,
-- one on each side and one behind the other, so that there is always a way through.
local TWO, STAGGER = 0.35, 24 -- how often two from heat 4 on, m from one to the other
function Dispatch:chaser()
  local S, G = self.S, self.G
  local sus = S.suspect
  if self:room() < 1 and not self:spare() then return false end
  local road, junctions = self:ahead()
  local kind = road and self:choose('chaser')
  if not kind then return false end
  local at = {}
  for i, j in ipairs(junctions) do at[i] = j.at end
  local width = function(...) return G.radius(...) or road.radius end
  local spot = support.block(road.points, sus.x, sus.y, sus.speed, {free = function(...) return self:free(...) end, seen = G.seen, edges = G.edges, junctions = at, clear = G.clear, bridge = true, radius = width})
  if not spot then return false end
  local onto = G.route(spot.x, spot.y, spot.z, spot.dx, spot.dy, 1200) -- it needs road to come up to speed
  if not onto or onto.length < 250 then return false end
  local _, ex, ey = roadline.at(onto.points, 1)
  if not ex or ex * spot.dx + ey * spot.dy < 0.5 then return false end
  local offset = S.tracker.roadOffset
  local side = offset and abs(offset) > 0.6 and (offset > 0 and 1 or -1) or G.side() -- the lane the suspect drives in
  local names = {}
  for i = 1, S.heat and S.heat.level >= 4 and self.random() < TWO and self:room() >= 2 and 2 or 1 do
    if i == 2 then
      kind = self:choose('chaser')
      local from = roadline.progress(road.points, spot.x, spot.y)
      local p, dx, dy = roadline.at(road.points, from + STAGGER)
      if not kind or not self:free(p.x, p.y, p.z) or G.seen(p.x, p.y, p.z) then break end
      local radius, left, right = width(p.x, p.y, p.z), nil, nil
      if G.edges then left, right = G.edges(p.x, p.y, p.z, dx, dy, radius) end
      spot, side = {x = p.x, y = p.y, z = p.z, dx = dx, dy = dy, d = spot.d + STAGGER, radius = radius, left = left, right = right}, -side
    end
    local k = fleet.KINDS[kind]
    local place = support.chaser({k.length or 4.8, k.width or 1.95}, spot.radius, side, spot.left, spot.right)
    if not place then break end
    local x, y, dx, dy = spot.x, spot.y, spot.dx, spot.dy
    local c, s = math.cos(place.angle), math.sin(place.angle) * place.nose
    local u = self:join(nil, kind, x + dy * place.aside, y - dx * place.aside, spot.z, dx * c + dy * s, dy * c - dx * s)
    if not u then break end
    local site = {x = x, y = y, z = spot.z, dx = dx, dy = dy, radius = spot.radius, left = spot.left, right = spot.right, kind = 'chaser', cars = {u}, strips = {},
      line = onward(road.points, x, y, spot.z, 90), run = roadnet.newLine(onward(onto.points, x, y, spot.z, 1100)), lane = side}
    u.solo = {job = 'post', time = 0, site = site, home = place.aside, px = u.x, py = u.y, nx = u.dx, ny = u.dy}
    u.text = 'Interceptor waiting'
    self.sites[#self.sites + 1], names[#names + 1] = site, u.name
  end
  if not names[1] then return false end
  S.team:say(table.concat(names, ' and ') .. string.format(names[2] and ' are waiting up ahead, %.0f m, ready to intercept' or ' is waiting up ahead, %.0f m, ready to intercept', spot.d), 'ahead', self.sites[#self.sites].cars[1])
  return true
end

-- A car in a side road, out of sight, that comes out when the suspect gets there: in front of it, or into its side. See soloCommand
local SIDE = {nil, nil, 70, 58, 48, 42, 36, 31, 27, 24} -- s between two of them, by heat
function Dispatch:sideRoad()
  local S, G = self.S, self.G
  local sus = S.suspect
  if not S.graph then return false, 'no map' end
  for _, u in ipairs(S.units) do if not u.out and u.solo and u.solo.job == 'side' then return false, 'one is there' end end -- one at a time
  if self:room() < 1 and not self:spare() then return false, 'all seats taken' end
  local kind = self:choose('side')
  local road = kind and self:road(1, max(700, sus.speed * 14))
  if not kind then return false, 'no car for it' end
  if not road or not road.nodes then return false, 'no road ahead' end
  local spot = support.sideStart(S.graph, S.positions, road, sus.x, sus.y, sus.speed, function(...) return self:free(...) end, G.seen, self.random)
  local s = spot and spot.points[1]
  local u = s and self:join(nil, kind, s[1], s[2], s[3], spot.dx, spot.dy)
  if not u then return false, 'no side road with a hidden place' end
  local level, k = S.heat and S.heat.level or 5, fleet.KINDS[kind]
  -- never faster into its side than both cars survive: 60 km/h, a bit more when it is really wanted
  u.solo = {job = 'side', time = 0, junction = spot, line = roadnet.newLine(spot.points), main = road.points, ram = self.random() < (level >= 5 and 0.6 or 0.35), most = min(k.most or 99, 16.5 + 1.5 * max(0, level - 6)), pull = k.pull}
  u.text = 'Waiting in the side road'
  self.sideIn = (SIDE[level] or 60) * (0.8 + 0.5 * self.random())
  return true
end

-- The heavy unit that comes head-on, one or two side by side: see rammer.lua
local RAM_TWO, RAM_FIRST = 0.35, 20 -- how often there are two, s at the top heat before the first
function Dispatch:rammer()
  local S, G = self.S, self.G
  local sus = S.suspect
  if self.strips[1] then return false, 'a strip is out' end
  for _, site in ipairs(self.sites) do if not site.passed and not site.gate then return false, 'a roadblock is on the way' end end
  for _, u in ipairs(S.units) do if not u.out and u.solo and (u.solo.job == 'ram' or u.solo.job == 'side') then return false, 'somebody else is on the way' end end
  local stock, kinds = self:available(), {}
  for _, kind in ipairs(fleet.HEADON) do
    for _ = 1, stock[kind] or 0 do if #kinds < 2 then kinds[#kinds + 1] = kind end end
  end
  if not kinds[1] then return false, 'no heavy car in the garage' end
  if self:room() < 1 and not self:spare() then return false, 'all seats taken' end
  local road = self:road(1, 760)
  if not road then return false, 'no road ahead' end
  local back = self:road(-1, 480)
  local trail = not back and S.tracker:cameFrom() or nil
  local plan, why = rammer.plan(road.points, back and back.points or trail and trail[2] and trail or nil, sus.x, sus.y, S.tracker.roadOffset or G.side() * road.radius * 0.5,
    {free = function(...) return self:free(...) end, seen = G.seen, radius = function(...) return G.radius(...) or road.radius end, two = kinds[2] and self:room() >= 2 and self.random() < RAM_TWO})
  if not plan then return false, why end
  local first, n = nil, 0
  for i, s in ipairs(plan.starts) do
    local u = self:join(nil, kinds[i], s.x, s.y, s.z, s.dx, s.dy)
    if u then
      u.solo, u.ram, u.kind, u.start, u.text = rammer.job(plan, i), true, 'ram', rammer.START, 'Coming straight at you!' -- ram: for the display and for Rammer.holds
      first, n = first or u, n + 1
    end
  end
  if not first then return false, 'it could not be put there' end
  if kinds[1] ~= 'ram' and not self.toldRam then
    self.toldRam = true
    if G.log then G.log('There is no heavy ram unit in the garage, a ' .. fleet.KINDS[kinds[1]].name .. ' comes head-on instead') end
  end
  S.team:say(first.name .. (n > 1 and ' and a second heavy unit are' or ' is') .. string.format(' coming in head-on, %.0f m ahead of it. All units, keep clear', plan.d), 'ram_run', first)
  self.rams = (self.rams or 0) + 1
  return true
end

---------------------------------------------------------------------------------------------------
-- What lies and stands on the road
---------------------------------------------------------------------------------------------------

-- is somebody there who can pull this strip in right now?
local function held(s)
  local u = s.unit
  return u and u.solo and u.solo.site == s.site and not roadblock.displaced(u)
end

-- seconds until a car drives over this strip; 99 = it does not
local function over(s, u, speed)
  local rx, ry = s.x - u.x, s.y - u.y
  local dist = rx * u.dx + ry * u.dy
  if dist <= -1 or speed < 2 then return 99 end
  local crossX, crossY = u.x + u.dx * dist - s.x, u.y + u.dy * dist - s.y
  if abs(crossX * s.dy - crossY * s.dx) > s.length * 0.5 + 1.3 or dist > 60 then return 99 end
  return max(0, dist - (u.length or 4.8) * 0.5) / speed
end

function Dispatch:updateSites(dt)
  local S, G = self.S, self.G
  local sus = S.suspect
  self.lookIn = (self.lookIn or 0) - dt
  local look = self.lookIn <= 0
  if look then self.lookIn = 1 end
  for i = #self.sites, 1, -1 do
    local site = self.sites[i]
    if look and not site.gate then -- does its road still lead here?
      site.onRoute = nil
      if (site.away or 0) > 40 then
        local road = self:road(1, site.away * 1.5 + 80)
        if road then
          local at = roadline.progress(road.points, site.x, site.y)
          local p = roadline.at(road.points, at)
          site.onRoute = (p.x - site.x) ^ 2 + (p.y - site.y) ^ 2 < 15 * 15
        end
      end
    end
    roadblock.watch(site, sus, site.onRoute, dt)
    local busy = #site.strips > 0
    for _, u in ipairs(site.cars) do if not u.gone and u.solo and u.solo.site == site then busy = true end end
    if not busy or site.time > 120 then
      site.done = true
      table.remove(self.sites, i)
    end
  end
end

function Dispatch:updateStrips(dt)
  local S = self.S
  local sus, team = S.suspect, S.team
  self.spikesAhead = nil
  local flat = (sus.tele or {}).flat or 0
  for i = #self.strips, 1, -1 do
    local s = self.strips[i]
    local site = s.site
    s.time = s.time + dt
    local rx, ry = s.x - sus.x, s.y - sus.y
    local along, away = rx * s.dx + ry * s.dy, sqrt(rx * rx + ry * ry) -- along: metres to go
    local _, half = roadblock.half(site, sus)
    if along > half + 0.5 then s.waiting, site.flat = true, flat end
    if along > -4 and along < 150 and away < 170 and not s.passed then self.spikesAhead = min(self.spikesAhead or 999, along) end
    if s.waiting and not s.passed and along < -half - 0.4 and away < 60 then -- all of it is over the strip, or round it
      s.passed = true
      if not site.checked and abs(rx * s.dy - ry * s.dx) < site.radius + 12 then
        site.checked = true
        self.check = {time = 1.2, flat = site.flat or flat, unit = s.unit}
      end
    end
    local able = held(s)
    s.lostFor = S.lost and (s.lostFor or 0) + dt or 0
    local pull = s.passed or site.turned or site.passed or site.stopped or away > 700 or s.lostFor > 12 or s.time > 75 and (site.eta or 99) > 8
    if not pull and able then -- own cars that would get there before the suspect
      local its = min(over(s, sus, sus.speed), site.eta or 99)
      for _, u in ipairs(S.units) do
        if not u.out and u.x and not (u.solo and u.solo.site == site) then
          local t = over(s, u, u.speed or 0)
          if t < 1 and t < its then pull = true break end
        end
      end
    end
    if pull and not able then
      s.walk = (s.walk or WALK) - dt
      pull = s.walk <= 0
    end
    if pull then
      self:pickUpStrip(i)
      if #site.strips == 0 then
        team:say(able and s.unit.name .. ' has the strip in, road is clear' or 'The strip is off the road', 'strip_clear', s.unit)
      end
    end
  end
  local c = self.check
  if c then
    c.time = c.time - dt
    if flat > c.flat and c.time < 0.9 or c.time <= 0 then
      self.check = nil
      if flat > c.flat then team:say('Spikes worked, it has ' .. flat .. (flat == 1 and ' flat tyre' or ' flat tyres'), 'spikes_hit', c.unit)
      else
        team:say('It got round the spikes', 'spikes_missed', c.unit)
        if S.heat then heats.add(S.heat, 4, 'dodged the spikes') end
        if S.log then S.log[#S.log + 1] = {what = 'spikes'} end
      end
    end
  end
end

-- Everything on the road that a car should not drive into, for env.hazards (see dev_tests/INTERFACES.md). The list and its
-- entries are used again at the next call.
function Dispatch:hazards()
  local list, pool, n = self.danger, self.dangerPool, 0
  local function add(kind, x, y, z, site, half, seat)
    n = n + 1
    local h = pool[n] or {}
    pool[n], list[n] = h, h
    h.kind, h.x, h.y, h.z, h.dx, h.dy, h.half, h.seat, h.gap, h.width = kind, x, y, z, site.dx, site.dy, half, seat, nil, nil
    h.lane, h.laneWidth, h.opens, h.shut = nil, nil, nil, site.shut
    if site.gate then h.dx, h.dy = -site.dx, -site.dy end -- the suspect would come from the junction
    return h
  end
  for _, s in ipairs(self.strips) do
    local h = add('strip', s.x, s.y, s.z, s.site, s.length * 0.5, s.unit and s.unit.seat)
    local open = s.site.open
    if open then
      local _, lat = roadblock.at(s.site, s.x, s.y)
      h.gap, h.width = open.at - lat, open.width
    end
  end
  for _, site in ipairs(self.sites) do
    local middle, width = roadblock.passage(site)
    local lane, laneWidth, opens = roadblock.lane(site)
    for _, u in ipairs(site.cars) do
      if not u.gone and u.x and (u.out or u.solo and u.solo.site == site) then
        local along, lat = roadblock.at(site, u.x, u.y)
        if abs(along) < 12 then
          local h = add('car', u.x, u.y, u.z or site.z, site, roadblock.half(site, u), u.seat)
          if site.open then h.gap, h.width = site.open.at - lat, site.open.width
          elseif #site.strips == 0 and width >= 2.4 then h.gap, h.width = (middle - lat) * (site.gate and -1 or 1), width end
          if lane then h.lane, h.laneWidth, h.opens = lane - lat, laneWidth, opens end -- for the police: how it will be
        end
      end
    end
  end
  for i = #list, n + 1, -1 do list[i] = nil end
  return list
end

---------------------------------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------------------------------

-- Cars that are of no use where they are. Slow to judge: a car that is on its way is worth more than a new one.
-- Called once a second.
function Dispatch:review(want, on)
  local S, G = self.S, self.G
  local sus = S.suspect
  local stock
  local quick = self:rushed()
  local hot = S.heat and S.heat.level >= 7 -- they change over quickly then: only who is near is any use
  local hopeless = hot and min(HOPELESS, 210) or HOPELESS
  self.swapIn = self.swapIn - 1
  for _, u in ipairs(S.units) do if not u.out and u.solo and JOBS[u.solo.job] then on = on - 1 end end
  self.crowded = on > want and (self.crowded or 0) + 1 or 0
  local worst, worstAway, why = nil, 0, nil
  for _, u in ipairs(S.units) do
    if not u.out and not u.joining and u.s then
      local away = gap(u, sus)
      local waiting = u.solo and JOBS[u.solo.job]
      local closing = u.awayBefore and u.awayBefore - away > 1
      u.awayBefore = away
      local behind = not waiting and not S.lost and away > hopeless and u.speed < sus.speed and not closing
      u.behindFor = behind and (u.behindFor or 0) + 1 or 0
      if self.swapIn <= 0 and not waiting and away > (S.heat and fleet.weak(u.car, S.heat.level) and 90 or 130) and away > worstAway and not G.seen(u.x, u.y, u.z) then
        local reason
        if u.behindFor > (hot and (quick and 5 or 8) or HOPELESS_TIME) then reason = 'far'
        elseif self.crowded > 15 and away > 200 and not closing then reason = 'spare'
        elseif S.heat and (fleet.weak(u.car, S.heat.level) or fleet.outdated(u.car, S.heat.tier)) then
          stock = stock or self:available()
          for id in pairs(stock) do -- only for something better
            if fleet.KINDS[id] and stock[id] > 0 and not fleet.weak(id, S.heat.level) and fleet.weight(id, S.heat.tier, {}) > 0 then reason = 'old' break end
          end
        end
        if reason then worst, worstAway, why = u, away, reason end
      end
    end
  end
  if not worst then return end
  self.swapIn = why == 'old' and (S.heat.level > fleet.WEAK_UNTIL and 6 or 20) or hot and quick and 3 or 8
  self:leave(worst)
  if why == 'spare' then self.crowded = 0 return end
  S.replacements[#S.replacements + 1] = {wait = 0.5, ahead = why == 'far'}
  if why == 'far' then S.team:say(worst.name .. ' fell too far back. Dispatch, get somebody ahead of it', 'fell_back', worst) end
end

-- Nobody sees the suspect: patrol cars turn up on the roads round it, one per second. Most of them are the ones that were left
-- far behind and are of no use there. on: police cars that are out. Called once a second.
function Dispatch:search(on)
  local S, G = self.S, self.G
  local sus, patrol = S.suspect, S.patrol
  local want = min(patrol:cars(), S.maxCars + 2, M.SEATS)
  if not S.replace then want = min(want, on) end
  self.crowded = 0
  local function farthest()
    local best, far = nil, patrol.FAR
    for _, u in ipairs(S.units) do
      if not u.out and not u.joining and u.x then
        local away = gap(u, sus)
        if away > far and not G.seen(u.x, u.y, u.z) then best, far = u, away end
      end
    end
    return best
  end
  local far = farthest()
  while far and on > want do
    self:leave(far)
    on, far = on - 1, farthest()
  end
  if on >= want and not far then return end
  local free = function(x, y, z, dx, dy) return self:free(x, y, z) and not self:inTheWay(x, y, dx, dy) end
  local x, y, z, dx, dy = patrol:spot(sus, S.units, free, G.seen, G.side())
  if not x then return end
  local stock = false
  for _, c in ipairs(self.hidden) do stock = stock or not STRIPS[c.car] end
  if far and (on >= want or not stock) then self:leave(far) end -- it comes back over there
  local slot = self:seat()
  if not slot then for i, u in ipairs(S.units) do if u.out then slot = i break end end end
  local u = slot and self:join(slot, self:choose(), x, y, z, dx, dy)
  if not u then return end
  u.start, u.text = 11, 'Searching for you'
  if not patrol.told then
    patrol.told = true
    S.team:say('Units in the area, search for the vehicle', 'search_units')
  end
end

-- The patrol cars in the traffic belong to the garage. When it gets serious and there is hardly a car left, those nobody sees come back
function Dispatch:recall(level, plan)
  local G = self.G
  if not G.recall or not next(self.lent) or level < 3 then return end
  self.recallIn = (self.recallIn or 0) - 1
  if self.recallIn > 0 or self:ready() > (level >= 5 and plan.hold + 1 or 0) then return end
  self.recallIn = 2
  if G.recall() then self.recalled = (self.recalled or 0) + 1 else self.recallIn = 6 end
end

-- Once a minute: what the police had, and why something did not come. self.minutes: the same as numbers
local NEAR = 180 -- m
function Dispatch:report(on, pack, special)
  local S, m = self.S, self.minute
  if not m then m = {time = 0, on = 0, near = 0, pack = 0, special = 0, ready = 0, seated = 0, most = 0} self.minute = m self.was = {self.spiked or 0, self.sides or 0, self.rams or 0} end
  local near, wrecked = 0, #S.wrecks
  for _, u in ipairs(S.units) do
    if u.out and not u.gone then wrecked = wrecked + 1
    elseif not u.out and u.x and not (u.solo and SPECIAL[u.solo.job]) and gap(u, S.suspect) < NEAR then near = near + 1 end
  end
  m.time, m.on, m.near, m.pack, m.special, m.ready, m.most = m.time + 1, m.on + on, m.near + near, m.pack + pack, m.special + special, m.ready + self:ready(), max(m.most, on)
  if m.time < 60 then return end
  local n, lent, why, was = m.time, 0, self.why or {}, self.was
  for _ in pairs(self.lent) do lent = lent + 1 end
  local line = {heat = S.heat.level, on = m.on / n, near = m.near / n, pack = m.pack / n, special = m.special / n, ready = m.ready / n, most = m.most, wrecked = wrecked, lent = lent, coming = #S.replacements,
    strips = (self.spiked or 0) - was[1], sides = (self.sides or 0) - was[2], rams = (self.rams or 0) - was[3]}
  self.minutes = self.minutes or {}
  if #self.minutes < 60 then self.minutes[#self.minutes + 1] = line end
  if self.G.log then
    local function count(k, what, no) return string.format('%d %s%s', k, what, k == 0 and ' (' .. tostring(no or 'not due yet') .. ')' or '') end
    self.G.log(string.format('Police at heat %d, last minute: %.1f cars involved (most %d), %.1f chase, %.1f of them close, %.1f up the road, %.1f ready in the garage; now %d wrecks, %d with the traffic, %d on their way. %s, %s, %s',
      line.heat, line.on, line.most, line.pack, line.near, line.special, line.ready, wrecked, lent, line.coming, count(line.strips, 'spike strips', why.strip), count(line.sides, 'from side roads', why.side), count(line.rams, 'head-on', why.ram)))
  end
  self.minute = nil
end

-- caught: nobody else is sent, all jobs end
function Dispatch:finish()
  local S = self.S
  for i = #self.strips, 1, -1 do self:pickUpStrip(i) end
  for i = #S.replacements, 1, -1 do S.replacements[i] = nil end
  for _, site in ipairs(self.sites) do site.done = true end
  self.sites, self.check, self.spikesAhead = {}, nil, nil
  for _, u in ipairs(S.units) do if u.solo and JOBS[u.solo.job] then u.solo, u.path = nil, nil end end
end

function Dispatch:update(dt)
  local S = self.S
  if S.team.caught then
    if not self.over or S.replacements[1] then self:finish() end
    self.over = true
    return
  end
  self.over = false
  self:updateSites(dt)
  self:updateStrips(dt)
  local searching = S.lost and S.patrol and S.patrol.active
  if searching then for i = #S.replacements, 1, -1 do S.replacements[i] = nil end end -- they would know where it is; patrol cars come instead
  for i = #S.replacements, 1, -1 do
    local r = S.replacements[i]
    r.wait = r.wait - dt
    if r.wait <= 0 then
      local chasing = self:counts() - (S.heat and self:special() or 0)
      if S.heat and not r.box and not r.ahead and chasing >= self:floor() and (self.joinIn or 0) > 0 then r.wait = 0.5 break end -- not all at once
      if S.heat and not r.box and chasing >= self:floor() and self:awake() >= self:most() then table.remove(S.replacements, i) break end -- the next one comes when there is room
      local special = not r.box and not r.ahead and S.heat and not S.lost and self:special()
      if special and self:keepsBack(self:counts() - special) then table.remove(S.replacements, i) -- he goes on with those that are there
      elseif self:fresh(r) then table.remove(S.replacements, i) self.joinIn = S.fewer and PAUSE_SLOW or self:rushed() and 0 or PAUSE else r.wait = 1 end
      break
    end
  end
  self.timer = self.timer - dt
  if self.timer > 0 then return end
  self.timer = 1
  self.spikesIn = max(0, (self.spikesIn or 0) - 1)
  self.joinIn = max(0, (self.joinIn or 0) - 1)
  self:leaders()
  for _, u in ipairs(S.units) do -- the one that came head-on is gone as soon as nobody sees it
    if not u.out and not u.joining and u.solo and u.solo.job == 'ram' and u.solo.leave and gap(u, S.suspect) > 70 and not self.G.seen(u.x, u.y, u.z, IN_VIEW) then self:leave(u) end
  end
  -- a wreck out of range only costs computing time: repaired, it is a car in hand. Also the ones nobody has replaced yet
  local cleared
  local far = S.heat and self:awake() >= self:most() and 80 or 170 -- they take up room that others need
  for _, list in ipairs({S.wrecks, S.units}) do
    for i = #list, 1, -1 do
      local w = list[i]
      if not cleared and self:canRecall(w, far) then
        cleared = true
        self:dropWreck(w)
        self:stock(w.id, w.car, w.length, w.width)
        self.cleared = (self.cleared or 0) + 1
      end
    end
  end
  local on = self:counts()
  if not S.heat then return self:review(99, on) end
  if searching then return self:search(on) end
  self:frontCar(on)
  self:leftBehind(on)
  local plan = heats.PLAN[S.heat.level]
  local want = min(plan.size, S.maxCars)
  local special = self:special()
  local pack = on - special
  self:recall(S.heat.level, plan)
  if (S.fewer or S.decoy) and on > self:most() then self:spare() end
  -- a wreck that is being replaced keeps its place, so only count what is really missing
  if S.replace and pack + #S.replacements < want and (self:awake() + #S.replacements < self:most() and (self.joinIn or 0) <= 0 or pack + #S.replacements < self:floor()) and not S.lost and S.team.fled and not self:keepsBack(pack + #S.replacements) then
    S.replacements[#S.replacements + 1] = {wait = S.team.wantAhead and 1 or 3}
  end
  self:review(want, on)
  self.idleFor = special > 0 and 0 or (self.idleFor or 0) + 1
  local why = self.why
  if not why then why = {} self.why = why end
  self:report(on, pack, special)
  if not plan.support or S.lost or not S.team.fled or S.suspect.speed < 9 or not S.tracker.onRoad then
    local no = not plan.support and 'not at this heat' or S.lost and 'they do not know where it is' or S.suspect.speed < 9 and 'it is too slow' or 'it is off the road'
    why.strip, why.side, why.ram = no, no, no
    return
  end
  local ramming = false
  for _, u in ipairs(S.units) do ramming = ramming or not u.out and u.solo and u.solo.job == 'ram' and not u.solo.passed end
  if ramming then return end -- one thing at a time on its way
  if plan.ram then
    self.ramIn = (self.ramIn or RAM_FIRST) - 1
    if self.ramIn <= 0 then
      local ok, no = self:rammer()
      why.ram = no
      if ok then self.ramIn = plan.ram * (1 + 0.6 * self.random()) return end
      if self.ramIn < -35 then self.ramIn = 25 end -- there is no place for it here: the others go on
    end
  else self.ramIn, why.ram = nil, 'not at this heat' end
  local clear = self.ramIn and self.ramIn < 6 -- the road is kept free for it
  self.sideIn = (self.sideIn or 25) - 1 -- these come by themselves, whatever else is set up
  if self.sideIn <= 0 then -- best when the suspect has just got away a bit: then nobody of ours is in the way
    local close
    for _, u in ipairs(S.units) do if not u.out and not u.solo and u.s and u.s > -16 and u.s < 60 then close = true end end
    self.sideWait = close and (self.sideWait or 0) + 1 or 99
    if self.sideWait > 8 then
      local ok, no = false, 'the road is kept free for the ram unit'
      if not clear then ok, no = self:sideRoad() end
      why.side = no
      if ok then self.sideWait = 0 self.sides = (self.sides or 0) + 1 else self.sideIn = 2 end
    end
  end
  if clear then return end
  if (plan.spikes or 0) > 0 and self.spikesIn <= 0 and not self.strips[1] and S.heat.level >= STRIPS_FROM then -- these as well: they must not wait for their turn between the roadblocks
    local ok, no = self:spikes()
    why.strip = no
    if ok then
      self.spikesIn = (plan.rest or 120) * (0.9 + 0.25 * self.random())
      self.supportIn = max(self.supportIn, 8)
      return
    end
  end
  self.supportIn = min(self.supportIn, plan.support) - (S.team.wantAhead and 2.5 or 1)
  if self.supportIn > 0 then return end
  local what = support.pick(plan, self.random)
  local done
  if what == 'spikes' then
    done = self:spikes()
    if done then self.spikesIn = (plan.rest or 120) * (0.9 + 0.25 * self.random()) end
  elseif what == 'side' then done = self:sideRoad()
  elseif what == 'chaser' then done = self:chaser() end
  if not done and what ~= 'side' then done = self:roadblock() end
  self.supportIn = done and plan.support * (0.8 + 0.5 * self.random()) or 3
end

return M
