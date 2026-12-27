-- What belongs to Beam for Speed but not to the car: the driver's powers (powers.lua) and the civilian traffic (traffic.lua).
-- main.lua only calls start, stop, update, fields, use and next, so everything about who tells whom stays in this file.

local M = {}

local powers = require('/lua/ge/extensions/beamforspeed/powers')
local life = require('/lua/ge/extensions/beamforspeed/life')
local traffic                -- loaded at the start of the mode; without it everything else still works
local faults = {}
local me = {}                -- the player's car, the same table every time
local cops, S = {}, {me = me, chase = false, keep = {}}
local wait = 0
local pressed = 0            -- how often the driver went on to the next power

M.trafficOn, M.copies = true, true -- copies: the many cars further away, without physics (see traffic.lua)

local function safely(what, fn, ...)
  local ok, r = pcall(fn, ...)
  if ok then return r end
  if not faults[what] then
    faults[what] = true
    log('W', 'beamforspeed_extras', what .. ' failed: ' .. tostring(r))
  end
end

local function police() return policecommand_boxTest end

local services
local function startTraffic()
  life.copies = M.copies
  safely('The start of the city', life.start, services, traffic)
end

-- o: say(text, tone)
function M.start(o)
  faults, me.id, wait = {}, nil, 0
  safely('The powers', powers.start, o)
  local ok, t = pcall(require, '/lua/ge/extensions/beamforspeed/traffic')
  traffic = ok and type(t) == 'table' and t or nil
  if not ok then log('W', 'beamforspeed_extras', 'no traffic: ' .. tostring(t)) end
  services = o
  if traffic and M.trafficOn then startTraffic() end
end

function M.stop()
  safely('The powers', powers.stop)
  if police() and police().civilians then police().civilians(nil) end
  safely('The end of the city', life.stop)
  me.id = nil
end

-- the roads of the map came later than the start of the mode
function M.again()
  if not traffic or not M.trafficOn or life.isLoading() then return end -- while it loads it waits for the roads by itself
  safely('The end of the city', life.stop)
  startTraffic()
end

function M.setTraffic(yes)
  if (yes and true or false) == M.trafficOn then return end
  M.trafficOn = yes and true or false
  if not traffic then return end
  if M.trafficOn then startTraffic() else safely('The end of the city', life.stop) end
end

function M.setCopies(yes)
  if (yes and true or false) == M.copies then return end
  M.copies = yes and true or false
  if traffic and M.trafficOn then safely('The end of the city', life.stop) startTraffic() end
end

-- the police want to put something here: unseen civilians go. Called by policecommand/boxTest.lua
function M.makeRoom(x, y, radius) if traffic and M.trafficOn then return safely('Making room', traffic.clear, x, y, radius) end return true end

local function readCar(id)
  local o = id and map.objects[id]
  if not o then me.id = nil return end
  if me.id ~= id then
    local veh = getObjectByID(id)
    me.id, me.length, me.width = id, veh and veh:getInitialLength() or 4.6, veh and veh:getInitialWidth() or 1.9
  end
  me.x, me.y, me.z, me.dx, me.dy = o.pos.x, o.pos.y, o.pos.z, o.dirVec.x, o.dirVec.y
  local flat = math.sqrt(me.dx * me.dx + me.dy * me.dy)
  if flat > 0.01 then me.dx, me.dy = me.dx / flat, me.dy / flat end
  me.speed = math.sqrt(o.vel.x ^ 2 + o.vel.y ^ 2)
  return me
end

local function readPolice()
  local p, n = police(), 0
  for id in pairs(S.keep) do S.keep[id] = nil end
  if p and p.getUnits then
    for _, u in ipairs(p.getUnits()) do
      if u.id and u.x and not u.gone then
        S.keep[u.id] = true
        n = n + 1
        local c = cops[n] or {}
        cops[n] = c
        c.out = u.out or false
        c.id, c.x, c.y, c.z, c.dx, c.dy, c.speed, c.siren = u.id, u.x, u.y, u.z, u.dx or 0, u.dy or 1, u.speed or 0, not u.dark and not u.out
      end
    end
  end
  for i = #cops, n + 1, -1 do cops[i] = nil end
  S.chase = p and p.getState and p.getState() == 'run' or false
  if me.id then S.keep[me.id] = true end
  local heat = S.chase and p.getChase and p.getChase().heat
  S.heat = heat and heat.level and heat.level / 2 or nil -- 1 to 10 here, 1 to 5 there
end

-- id: the player's car. bonus: true while the driving earns something
-- extra: {ground = share of the wheels on the ground, nitro, busy = nil or 'job' or 'shop'}
function M.update(dtReal, dtSim, id, bonus, extra)
  me.walking = id == nil -- on foot the city goes on around the walker
  if not readCar(id or getPlayerVehicle(0) and getPlayerVehicle(0):getID()) then return end
  readPolice()
  S.cops, S.clouds, S.oil = cops, powers.clouds(), powers.oil()
  if traffic and M.trafficOn then
    safely('The city', life.update, dtReal, dtSim, S, me, extra)
    life.jammer(powers.jammed())
  end
  local others = traffic and M.trafficOn and traffic.cars and safely('The list of cars', traffic.cars) or nil
  if police() and police().civilians then police().civilians(others) end -- so that they steer round them
  safely('The powers', powers.update, dtReal, dtSim, me, bonus, others)
end

-- puts what the display needs into its message
function M.fields(hud)
  safely('The city on the display', life.fields, hud)
  hud.powers, hud.powersN = safely('The powers on the display', powers.fields), pressed
  if wait <= 0 then -- as the player has set it, looked up now and then
    wait = 30
    local keyOf = core_input_bindings and core_input_bindings.getControlForAction
    hud.powersKey = keyOf and keyOf('beamforspeed_power') or 'y'
    hud.powersNextKey = keyOf and keyOf('beamforspeed_nextPower') or 'u'
  end
  wait = wait - 1
end

-- another colour: true when they were looking for the old one
function M.newLook() return life.newLook and life.newLook() or false end

-- the police come: heat 1 to 10, why = for the log
function M.wanted(heat, why)
  if M.trafficOn and traffic then return life.wanted(heat, why) end
  local p = police()
  return p and p.startOnPlayer and p.startOnPlayer({heat = heat, why = why})
end
-- the heat of the player's car (0 to 10, see lib/carbook.lua): patrols recognise it, and more of them come his way
function M.known(level) life.known(level) if traffic then traffic.hot = level end end
function M.newCar() me.id = nil life.newCar() end -- the same object is another car now
function M.spot(o_) return traffic and M.trafficOn and safely('A place on the road', traffic.spot, o_) or nil end
function M.jam(s) powers.jam(s) end
function M.ticket(money) return life.ticket(money) end
function M.over(how, money) return life.over(how, money) end
function M.count(what) life.count(what) end
function M.reset(id) life.reset(id) end
function M.closePage() return life.closePage() end
function M.claim() if traffic and M.trafficOn then return life.claim() end end -- what settling the last crash costs, and how far away the other one is
function M.settle() return life.settle() end
function M.raceKey() return life.raceKey() end -- the action key: true when it asked a racer for a race
function M.raceHold(down) return life.raceHold(down) end
function M.raceKind() return life.raceKind() end
function M.cards(dt) if M.trafficOn and traffic then life.cards(dt) end end
function M.challenge(c) if not M.trafficOn or not traffic then return false, 'Not without traffic' end return life.challenge(c) end
function M.raceRoad() return life.raceRoad() end
function M.outcome() return life.outcome() end -- once after every race: {id = of the rival or nil, how}
function M.places(far) return life.places(far) end
function M.racer(x, y) return traffic and M.trafficOn and safely('The nearest racer', traffic.nearest, 'racer', x, y, 2500) or nil end
function M.track(id) return life.track(id) end
function M.strength(power, weight) life.strength(power, weight) end
function M.use()
  if not me.id or me.walking then return end
  local done = safely('A power', powers.use, me)
  if done then life.count('power') end
  return done
end
function M.next()
  pressed = pressed + 1 -- the display shows an alert when this goes up
  safely('The next power', powers.next)
end
function M.cars() -- for the police, who steer round them: the real ones and all within 200 m
  return traffic and M.trafficOn and (traffic.near and traffic.near() or traffic.cars and traffic.cars()) or nil
end
function M.trafficInfo() return traffic and traffic.info and safely('The traffic numbers', traffic.info) or nil end

return M
