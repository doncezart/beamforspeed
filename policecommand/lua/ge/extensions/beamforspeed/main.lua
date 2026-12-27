-- Beam for Speed: the main game mode. You drive, the police of policecommand_boxTest hunt you, and between two chases there is a life with
-- nitrous, fuel, garages, other people's cars and money. It is switched on and off by start() and stop(); while it is off nothing here runs.
-- The rules are in lib/, everything that asks the map or other cars is in world.lua, the push and the tank are in the car (vehicle beamforspeed/car.lua).
-- Console: beamforspeed_main.start()

local M = {}

local nitrous = require('/lua/ge/extensions/beamforspeed/lib/nitrous')
local fuel = require('/lua/ge/extensions/beamforspeed/lib/fuel')
local garage = require('/lua/ge/extensions/beamforspeed/lib/garage')
local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')
local places = require('/lua/ge/extensions/beamforspeed/lib/places')
local chasewatch = require('/lua/ge/extensions/beamforspeed/lib/chasewatch')
local jobs = require('/lua/ge/extensions/beamforspeed/lib/jobs')
local world = require('/lua/ge/extensions/beamforspeed/world')
local glow = require('/lua/ge/extensions/beamforspeed/glow')
local extras = require('/lua/ge/extensions/beamforspeed/extras') -- the driver's powers and the civilian traffic
local phone = require('/lua/ge/extensions/beamforspeed/phone')
local rulebook = require('/lua/ge/extensions/beamforspeed/rulebook') -- career or freeplay, arcade or realistic
local screens = require('/lua/ge/extensions/beamforspeed/lib/screens')
local slim = require('/lua/ge/extensions/beamforspeed/lib/slim')

local logTag = 'beamforspeed_main'
local SAVE = 'settings/beamforspeed/save.json'
local TICK, SEND, RENEW = 0.2, 0.05, 0.25 -- s between two looks around, two messages to the display, two words to the car
local TAP = 0.25                          -- s: a shorter press is a tap
local PUMP_START, PUMP_LOOP = 0.22, 2.0   -- s: the click of the nozzle until the pump runs, and one piece of its sound
local HOLD = {settle = 0.7, repair = 0.6, spray = 0.6, job = 0.6, tuning = 0.6, cars = 0.6} -- s to hold the key
local PICK, WAY = 4, 0.25                 -- s the picker of places stays open after a tap, and until the road there is worked out
local STILL = 1.2                         -- m/s counts as stopped
local BLACK, CLEAR = 0.6, 1.4             -- s after driving in: the work is done behind a black screen, and the picture comes back

local im = ui_imgui
local windowOpen, minutesPtr, trafficPtr = im.BoolPtr(false), im.IntPtr(fuel.MINUTES), im.BoolPtr(true)

local on = false
local purse, savedAt                      -- see lib/wallet.lua
local saveFile = SAVE
local list = {}                           -- pumps and garages of this map
local bar, watch                          -- lib/nitrous.lua, lib/chasewatch.lua
local me = {id = nil, full = 1, mj = 0, share = 0, speed = 0, side = 0, ground = 1, top = 60, electric = false, emp = false, heard = 0, x = 0, y = 0, z = 0}
local how = {}                            -- for nitrous.update, one table for ever
local offer                               -- what the key does right now: {kind, place, id, text, price}
local key = {down = false, time = 0, done = false}
local visit                               -- while a garage works on the car
local tickIn, sendIn, renewIn, roadIn, pourIn, poured = 0, 0, 0, 0, 0, 0
local color, nextColor                    -- numbers in garage.COLORS: what it has, what is chosen (nil = surprise)
local guide, way                          -- which kind of place the arrows on the road lead to, and the place itself
local route, pickFor, wayIn = {n = 0, now = {}, next = {}}, 0 -- the picker: see nextGuide. wayIn: s until the road there is worked out
local job                                 -- the running job, see lib/jobs.lua
local offers, points = {}, {}             -- jobs to be had, and where on the roads they can be
local goalList, now = {}, {}              -- the goal for drawing, and what lib/jobs.lua is told: tables kept for ever
local offerIn, misses = 0, 0              -- s until we look for the next offer, and how often that found nothing
local pump = {litres = 0, cost = 0, on = false, loopIn = 0} -- what has been bought at this pump so far
local pumpRefuel                          -- the game's own function for its pumps, while ours is in its place
local tuning                              -- the tuning garage (tuning.lua), when its file is there
local shop = false                        -- it is open
local NONE = {}
local hud = {on = true, arrows = {}, noteId = 0, nitro = {}, fuel = {}, marks = {}}
local alert = {n = 0}                     -- short words in the middle of the screen
local car                                 -- what the car says about itself: {lamps, tyres, bad}, nil until it has spoken
local worn = {}                           -- how bad each kind of damage is, for the display
local rows, menu = {}, {}                 -- the menu of the repair garage
local pick, tapped                        -- the chosen row, and whether the player chose it
local markPool = {}
local MARKS, FAR = 8, 1500                -- how many places the display shows around the picture, and from how many m
local warned                              -- what the last alert about the fuel said
local arrowPool = {{}, {}}
local jobLine = {}                        -- what the display says about the job
local seen = false                        -- the display says that it is there
M.camera = {push = 0}                     -- read by core/cameraModes/beamforspeed.lua

---------------------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------------------

-- One message to the player. The first words are shown big, the rest small under them.
-- tone: 'danger', 'bad', 'good' or 'info'. more: {kind = 'event', title} for the display, handed on as it is
local function tell(text, tone, more)
  text = rulebook.words(text)
  hud.note, hud.noteId = text, hud.noteId + 1 -- for a display that does not know alerts yet
  local cut, rest = text:find(more and more.kind == 'event' and '%. ' or '[%.:] ')
  alert.n, alert.tone = alert.n + 1, tone or 'info'
  alert.text, alert.sub = (cut and text:sub(1, cut - 1) or text):upper(), cut and text:sub(rest + 1) or nil
  alert.kind, alert.title = more and more.kind or nil, more and more.title or nil
  hud.alert = alert
  if not seen then ui_message(text, 5, 'beamforspeed') end
end

local function command(id, text)
  local veh = id and getObjectByID(id)
  if veh then veh:queueLuaCommand(text) end
end

local function sound(event) pcall(Engine.Audio.playOnce, 'AudioGui', event) end

-- One of our own sounds, right in the driver's ear. On the channel of the radio voices: files on the channel of the menus are next to
-- silent beside an engine
local heard = 0 -- the highest level of this chase the player has heard about
local function ear(name)
  local file = '/art/sound/beamforspeed/' .. name .. '.ogg'
  if not FS:fileExists(file) then return end -- a copy of the mod without this sound stays silent
  local ok, id = pcall(function() return Engine.Audio.intercomPlayPacenote({filename = file}) end)
  if not ok or not id then pcall(Engine.Audio.playOnce, 'AudioGui', file, {volume = 1}) end
  return ok and id or nil -- to stop it early: hush
end
local function hush(id) if type(id) == 'number' then pcall(function() Engine.Audio.intercomStopPacenote(id) end) end end

local function safely(what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    if not M.failed then M.failed = {} end
    if not M.failed[what] then log('E', logTag, what .. ' failed: ' .. tostring(err)) end -- once, not in every frame
    M.failed[what] = tostring(err)
  end
  return ok
end

-- Asks the tuning garage, when it is there and knows the question. Whatever goes wrong in it stays in it
local function ask(fn, ...)
  local f = tuning and tuning[fn]
  if not f then return end
  local ok, answer = pcall(f, ...)
  if ok then return answer end
  safely('The tuning garage, ' .. fn, error, answer, 0)
end

local function save()
  if not purse then return end
  if purse.free then purse.dirty, savedAt = false, 0 return end -- freeplay keeps nothing
  if me.id then
    purse.car = world.describe(me.id) or purse.car
    safely('The tank of the car', M.keepTank)
  end
  purse.settings.minutes, purse.settings.color = minutesPtr[0], nextColor
  if jsonWriteFile(saveFile, wallet.data(purse), true, nil, true) then purse.dirty = false end
  savedAt = 0
end

local owned, crew, rivals = require('/lua/ge/extensions/beamforspeed/owned'), require('/lua/ge/extensions/beamforspeed/crewwork'), require('/lua/ge/extensions/beamforspeed/rivalwork')
local deck                                -- the page with the cards (deck.lua)

M.keepTank = function() owned.tank(me.refill or me.full) end

local function careerRuns() return career_career and career_career.isActive() or false end
local function police() return policecommand_boxTest end

---------------------------------------------------------------------------------------------------
-- The car
---------------------------------------------------------------------------------------------------

local function hire(id) -- our helper goes into the car the player sits in
  command(id, string.format('extensions.load("beamforspeed_car") beamforspeed_car.start(%d)', minutesPtr[0]) .. (me.refill and string.format(' beamforspeed_car.fill(%.5f,true)', me.refill) or ''))
end
local function dismiss(id) command(id, 'if beamforspeed_car then beamforspeed_car.stop() extensions.unload("beamforspeed_car") end') end

local function changeCar(id)
  if me.id then dismiss(me.id) end
  me.id, me.full, me.mj, me.share, me.speed, me.heard, me.emp = id, 1, 0, 0, 0, 0, false
  me.lastX, color, bar.on, bar.asked, car, tapped, me.refill = nil, nil, false, false, nil, false, nil
  safely('The flames', glow.ends, NONE)
  safely('The flames', glow.off)
  if id then
    hire(id)
    safely('The own cars', function()
      local _, full = owned.entered(id)
      if full then me.refill = full end -- out of the save: the game fills every new car
    end)
  end
end

-- The game has built the car anew, with other parts: it comes with a full tank and knows nothing of us. The fuel stays what it was, the
-- nitrous is in our own bar anyway, and the damage is what the new car says about itself. Called by the tuning garage, and by the game
local function carReloaded()
  if not on or not me.id then return end
  me.refill, me.heard, me.share, me.emp = me.refill or me.full, 0, 0, false
  me.lastX, car, tapped = nil, nil, false
  safely('The flames', glow.off)
  hire(me.id)
end

-- the car reports, about ten times per second
M.car = function(id, share, full, mj, electric, speed, side, ground, emp, top, revs, gas, brakes, gear)
  if not on or id ~= me.id then return end
  me.share, me.mj, me.electric, me.speed, me.side, me.ground, me.emp, me.top, me.heard = share, mj, electric, speed, side, ground, emp, top, 0
  me.revs = revs or 0
  me.gas, me.brakes, me.gear = gas or 0, brakes or 0, gear or 0 -- for the recorder
  if me.refill then -- a car that was built anew: its tank has to be as full as before
    if math.abs(full - me.refill) < 0.02 then me.refill = nil
    else return command(id, string.format('if beamforspeed_car then beamforspeed_car.fill(%.5f,true) end', me.refill)) end
  end
  if not me.filling then me.full = full end -- at the pump the report lags behind what is paid already
end

-- its lamps, tyres and damage, some times per second. bad: see lib/garage.lua
M.lamps = function(id, lamps, tyres, bad)
  if not on or id ~= me.id then return end
  local was = car and car.bad
  if was and not visit and not shop then
    if bad.gone > was.gone then tell('Wheel lost', 'danger')
    elseif bad.flat > was.flat then tell('Tyre burst', 'bad') extras.count('spiked') end
    if lamps.engine == 2 and car.lamps.engine < 2 then tell('Engine dead', 'danger') end
  end
  car = {lamps = lamps, tyres = tyres, bad = bad}
end

-- where its exhaust ends: {finish, start, finish, start, ...}, node numbers
M.exhausts = function(id, ends)
  if not on or id ~= me.id then return end
  safely('The flames', glow.ends, ends)
  if ends[1] and glow.prepare() == false then command(id, 'if beamforspeed_car then beamforspeed_car.puffs(true) end') end
end

-- the nitrous begins or ends, said the moment it happens
M.burn = function(id, yes, empty)
  if not on or id ~= me.id then return end
  me.share = yes and math.max(me.share, 0.3) or 0 -- the report comes a moment later
  safely('The flames', glow.burn, yes)
  if yes then ear('nitro_start') elseif empty then ear('nitro_end') end -- letting go of the key is silent
end

-- the car cannot mend this in place and has noted how the rest looked: the game sets it back to new, and the car bends the rest again
M.reset = function(id) if on and id == me.id then safely('The garage', world.repair, id) end end

local guess = {flat = 0, gone = 0, engine = 0, drive = 0, body = 0}
local function damage() -- by kind
  if car then return car.bad end
  local o = me.id and map.objects[me.id]
  guess.body = garage.body(o and o.damage) -- the car has not spoken yet: the one number the game knows
  return guess
end

local function currentCar()
  local veh = getPlayerVehicle(0)
  if not veh or veh:getJBeamFilename() == 'unicycle' then return nil, veh end
  return veh:getID(), veh
end

---------------------------------------------------------------------------------------------------
-- Jobs
---------------------------------------------------------------------------------------------------

local function chased() return watch.on and not watch.caught end

local function away(metres) -- the same units as on the display
  if settings and settings.getValue('uiUnitLength') == 'imperial' then return string.format('%.1f mi', metres / 1609.3) end
  return string.format('%.1f km', metres / 1000)
end

local function noPolice() -- why no chase can start now, or nil
  local test = police()
  if not test or not test.startOnPlayer then return 'The police are not there' end
  if gameplay_traffic and gameplay_traffic.getState() ~= 'off' then return 'Turn traffic off for this job' end
  if test.getState() ~= 'idle' then return 'The police are busy' end
end

local function showWay(p)
  local to = p and vec3(p.x, p.y, p.z) or nil
  local given = p and (p.via and p.via[1] or p.on and p.on[1])
  if given then -- the way is given: along these places
    to = {}
    for i, v in ipairs(p.via or {}) do to[i] = vec3(v[1], v[2], v[3]) end
    to[#to + 1] = vec3(p.x, p.y, p.z)
    for _, v in ipairs(p.on or {}) do to[#to + 1] = vec3(v[1], v[2], v[3]) end
  end
  -- along given places the game would put its white column on every one of them, and once the player is past one it slides along with his car: then without it.
  -- The race draws its own, at the next checkpoint (races.lua)
  if core_groundMarkers then core_groundMarkers.setPath(to, p and {clearPathOnReachingTarget = not given, async = true} or nil) end
end

-- a place on a given way that he has passed is no longer one he has to go to. Otherwise the game leads him back there as soon as he leaves the road
local function passed()
  local path = way and (way.via or way.on) and core_groundMarkers and core_groundMarkers.routePlanner and core_groundMarkers.routePlanner.path
  if path and path[3] and path[1].fixed then path[1].fixed = nil end
end

local function noWay() -- no directions
  guide, way, wayIn = nil, nil, nil
  safely('The directions', showWay, nil)
end

local function endJob(pay, text, tone) -- the only way out of a job, whatever happened. pay = nil: it failed
  if not job then return end
  job, hud.job, goalList[1] = nil, nil, nil
  wallet.job(purse, pay)
  if pay then ear('money') end
  if guide == 'job' then noWay() end
  for i = #offers, 1, -1 do offers[i] = nil end -- fresh ones, near where we are now
  offerIn, misses = 1, 0
  if gameplay_rawPois then gameplay_rawPois.clear() end
  if text then tell(text, tone or pay and 'good' or 'bad') end
  save()
end

local function takeJob(o)
  job = jobs.start(o, me.id, map.objects[me.id] and map.objects[me.id].damage or 0)
  for i = #offers, 1, -1 do offers[i] = nil end
  goalList[1], guide, way, wayIn, pickFor, hud.route = job.goal, 'job', job.goal, nil, 0, nil
  safely('The directions', showWay, job.goal)
  if gameplay_rawPois then gameplay_rawPois.clear() end
  tell(job.kind == 'getaway' and 'Pick them up' or job.kind == 'hot' and 'Deliver it. The police will hear about this' or 'Deliver it in one piece')
  -- the car stands here anyway: get the police cars ready now, so that nothing stutters when they come
  local test = police()
  if jobs.KINDS[job.kind].police and test and test.prepare then safely('Getting the police ready', test.prepare) end
end

local function findOffers(dt) -- one try at a time: a way across a big map is work
  offerIn = offerIn - dt
  if job or chased() or offerIn > 0 or not points[2] or purse.free then return end
  for i = #offers, 1, -1 do
    local o = offers[i]
    if (o.x - me.x) ^ 2 + (o.y - me.y) ^ 2 > jobs.FORGET ^ 2 then table.remove(offers, i) end
  end
  local missing
  for _, kind in ipairs(jobs.ORDER) do
    local have = not police() and jobs.KINDS[kind].police
    for _, o in ipairs(offers) do have = have or o.kind == kind end
    if not have then missing = missing or kind end
  end
  offerIn = 1
  if not missing then return end
  local o = jobs.offer(missing, points, offers, me.x, me.y, (world.onRoad(me.x, me.y, me.z)), math.random, world.roadLength)
  if o then
    offers[#offers + 1], misses, offerIn = o, 0, 0
    if gameplay_rawPois then gameplay_rawPois.clear() end
  else
    misses = misses + 1
    offerIn = misses < 20 and 0.2 or 3
  end
end

local function updateJob(dt, news, said) -- said: what the end of a chase has just told the player
  if not job then return end
  local s, o = now, me.id and map.objects[me.id]
  local test = police()
  s.x, s.y, s.z, s.speed, s.car, s.damage = me.x, me.y, me.z, me.id and me.speed or 0, o and me.id or nil, o and o.damage or 0
  if visit then s.damage = visit.damage end -- a repair may bend the rest of the car again, and that is no new damage
  s.chased, s.unseen, s.news = chased(), watch.unseen, news
  s.coming = not watch.on and test and test.getState and test.getState() ~= 'idle' or false
  s.road = false
  if jobs.KINDS[job.kind].police and not job.hunted then local _, yes = world.onRoad(me.x, me.y, me.z) s.road = yes end
  local what = jobs.update(job, s, dt)
  local before = said and said .. '. ' or ''
  if what == 'call' then safely('Calling the police', extras.wanted, 3, 'a call') -- they do not come for a parking ticket
  elseif what == 'aboard' then
    goalList[1] = nil
    noWay()
    tell('They are in. Drive', 'danger')
  elseif what == 'failed' then endJob(nil, before .. 'Job failed: ' .. job.why:lower())
  elseif what == 'done' then
    local pay, lost = jobs.finish(job)
    endJob(pay, before .. (lost > 0 and string.format('Job done: %s, %s less for the damage', wallet.text(pay), wallet.text(lost)) or 'Job done: ' .. wallet.text(pay)))
  end
end

---------------------------------------------------------------------------------------------------
-- What the key does here
---------------------------------------------------------------------------------------------------

local function fits(p) return p.any or (p.electric or false) == me.electric end

local function findOffer()
  local o = offer or {}
  o.kind, o.place, o.id, o.job, o.text, o.price, o.menu = nil, nil, nil, nil, nil, nil, nil
  offer = o
  if shop then return end
  local still = math.abs(me.speed) < STILL
  local due, away_ = nil, 0
  if me.id and extras.claim then due, away_ = extras.claim() end
  if due and away_ < 45 then -- he has hit somebody: that comes before everything else
    due = wallet.most(purse, due) -- the insurance pays what he has not got
    o.price = due
    if not still or away_ > 25 then o.text = 'Stop next to them to exchange insurance'
    else o.kind, o.text = 'settle', due > 0 and 'Hold {key} to exchange insurance, ' .. wallet.text(due) or 'Hold {key} to exchange insurance' end
    return
  end
  -- Words only for what the key does right here. That something is near stands on the circle, driving past it says nothing
  local place, dist, spot
  for _, p in ipairs(list) do
    local d, q = places.to(p, me.x, me.y) -- at a gas station every pump will do
    if math.abs(q.z - me.z) < 5 and d < (dist or 45) and (p.kind ~= 'fuel' or fits(p)) then place, dist, spot = p, d, q end
  end
  if me.id and place and dist < spot.reach then
    o.place = place
    if place.kind == 'fuel' then
      local price = fuel.price(me.full, me.mj, me.electric)
      if not still then return end
      if me.full > 0.99 then o.text = 'The tank is full'
      elseif not wallet.has(purse, 1) then o.text = 'No money for fuel'
      else o.kind, o.price, o.text = 'fuel', price, (me.electric and 'Hold {key} to charge, ' or 'Hold {key} to refuel, ') .. wallet.text(price) end
      return
    end
    garage.menu(rows, damage(), purse.free and math.huge or purse.money, tuning, tuning and place.kind == 'both', deck and owned.words() or nil)
    local all = rows[garage.ALL].price
    if place.kind == 'repair' or place.kind == 'both' and (all > 0 or tuning) then
      if not still then return end
      if all == 0 and not tuning then o.text = 'Nothing to repair'
      else
        if not tapped or not rows[pick] or not rows[pick].choice then pick, tapped = garage.first(rows), false end
        local row = rows[pick]
        o.menu, o.price, o.what = true, row.price, row.kind
        if row.kind == 'tuning' then
          local more = garage.next(rows, pick) ~= pick and '. Tap for the next' or ''
          if chased() then o.text = 'Tuning: lose the police first' .. more
          else o.kind, o.text = 'tuning', 'Hold {key} to tune the car' .. more end
        elseif row.kind == 'cars' then
          if chased() then o.text = 'Your cars: lose the police first. Tap for the next'
          else o.kind, o.text = 'cars', 'Hold {key} to see your cars. Tap for the next' end
        elseif row.can and row.kind == 'spray' then o.kind, o.text = 'spray', string.format('Hold {key} to respray, %s. Tap for the next', wallet.text(row.price))
        elseif row.can then o.kind, o.text = 'repair', string.format('Hold {key}: %s, %s. Tap for the next', row.name, wallet.text(row.price))
        else o.text = string.format('%s costs %s, you have %s. Tap for the next', row.name, wallet.text(row.price), wallet.text(math.floor(purse.money))) end
      end
      return
    end
    local name = nextColor and garage.COLORS[nextColor].name or 'surprise me'
    if not still then return end
    if not wallet.has(purse, garage.SPRAY) then o.text = string.format('A respray costs %s, you have %s', wallet.text(garage.SPRAY), wallet.text(math.floor(purse.money)))
    else
      o.kind, o.price, o.text = 'spray', garage.SPRAY, string.format('Hold {key} to respray, %s. Tap for the colour: %s', wallet.text(garage.SPRAY), name)
    end
    return
  end
  if job and me.id then
    if job.wait > 0 then o.text = 'Wait for them' return end
    if job.hint then o.text = job.hint return end
  end
  for _, j in ipairs(me.id and not job and offers or {}) do
    if (j.x - me.x) ^ 2 + (j.y - me.y) ^ 2 < jobs.REACH ^ 2 and math.abs(j.z - me.z) < 5 then
      local k = jobs.KINDS[j.kind]
      local about = string.format('%s: %s, %s, %s', k.name, wallet.text(j.pay), away(j.metres), k.risk)
      local no = chased() and 'Lose the police first' or k.police and noPolice() or nil
      if not still then return end
      if no then o.text = about .. '. ' .. no
      else o.kind, o.job, o.text = 'job', j, about .. '. Hold {key} to accept' end
      return
    end
  end
  if me.id and me.full <= 0.001 and still and me.mj > 0 then
    o.kind, o.price = 'can', wallet.most(purse, math.ceil(fuel.CAN_FEE + fuel.CAN * fuel.tankPrice(me.mj, me.electric)))
    o.text = 'Out of fuel. Hold {key} for a delivery, ' .. wallet.text(o.price)
    return
  end
  tapped = false
end

---------------------------------------------------------------------------------------------------
-- The picker: each tap in the open leads to the nearest place of the next kind. The display shows it in the same picture, with what the
-- next tap would bring. Working out the road there takes the game a moment, so that comes when the tapping has stopped
---------------------------------------------------------------------------------------------------

local GUIDES = {'fuel', 'repair', 'spray', 'job'}
local send

local function nearestOf(kind)
  if kind == 'job' then
    if job then return goalList[1] end
    return (places.nearest(offers, nil, me.x, me.y))
  end
  return (places.nearest(list, kind, me.x, me.y, kind == 'fuel' and me.id and fits or nil))
end

local function following(kind) -- the next kind this map has something of, and where. nil: off
  local at = 0
  for i, k in ipairs(GUIDES) do if k == kind then at = i end end
  for i = at + 1, #GUIDES do
    local place = nearestOf(GUIDES[i])
    if place then return GUIDES[i], place end
  end
end

local function describe(e, kind, place)
  e.kind, e.name, e.dist = kind or 'off', 'Off', nil
  if kind and place then e.name, e.dist = place.kind == 'event' and place.name or world.NAMES[place.kind] or 'Goal', math.floor((places.to(place, me.x, me.y))) end
end

local function showRoute() -- fills in what the display shows
  describe(route.now, guide, way)
  describe(route.next, following(guide))
  route.left = math.ceil(math.max(0, pickFor / PICK) * 100) / 100
  hud.route = route
end

local function nextGuide()
  guide, way = following(guide)
  route.n, pickFor, wayIn = route.n + 1, PICK, WAY
  showRoute()
  ear('directions')
  if not guide then noWay() end
  if not seen then ui_message(guide and 'Showing the way: ' .. route.now.name:lower() or 'Directions off', 3, 'beamforspeed') end
  sendIn = SEND
  send() -- now, not with the next regular message
end

local function updateRoute(dt)
  if guide == 'event' then passed() end
  if wayIn then
    wayIn = wayIn - dt
    if wayIn <= 0 then
      wayIn = nil
      safely('The directions', showWay, way)
    end
  end
  if pickFor > 0 then
    pickFor = pickFor - dt
    if pickFor <= 0 then hud.route = nil end
  end
end

local function tap()
  if offer and offer.menu then
    pick, tapped = garage.next(rows, pick), true
    findOffer()
    return
  end
  if offer and offer.kind == 'spray' then
    nextColor = (nextColor or 0) + 1
    if nextColor > #garage.COLORS then nextColor = nil end
    purse.dirty = true
    findOffer()
  elseif not offer or not offer.kind then
    if not extras.raceKey() then safely('The picker', nextGuide) end -- a racer beside him is asked first
  end
end

---------------------------------------------------------------------------------------------------
-- Doing it
---------------------------------------------------------------------------------------------------

local function pour(dt)
  local add, cost = fuel.pour(me.full, me.mj, me.electric, purse.free and math.huge or purse.money, dt)
  if add <= 0 then
    if me.full < 1 then pump.broke, key.done = true, true end -- the money is gone. What is in the tank stays there
    return false
  end
  local wasEmpty = me.full <= 0.001
  wallet.pay(purse, cost, 'spentFuel')
  pump.litres, pump.cost, pump.loopIn = pump.litres + fuel.litres(add, me.mj, me.electric), pump.cost + cost, pump.loopIn - dt
  if not pump.on then
    pump.on, pump.loopIn, sendIn = true, PUMP_START, 0
    ear('refuel_start')
  elseif pump.loopIn <= 0 then
    pump.loopIn = pump.loopIn + PUMP_LOOP
    pump.last, pump.sound = pump.sound, ear('refuel_loop') -- the end of one piece lies under the beginning of the next
  end
  me.full, poured, pourIn = math.min(1, me.full + add), poured + add, pourIn - dt
  me.dry = me.dry or wasEmpty
  me.filling = true
  if pourIn <= 0 or me.full >= 1 then
    command(me.id, string.format('if beamforspeed_car then beamforspeed_car.fill(%.5f) end', poured))
    pourIn, poured = 0.1, 0
  end
  if me.full >= 1 and not key.done then
    key.done = true
    sound('event:>UI>Career>Buy_01')
    tell('Tank full', 'good')
  end
  return not key.done
end

local function flush() -- the rest that is paid but not in the tank yet, and an engine that ran dry
  if poured > 0 then command(me.id, string.format('if beamforspeed_car then beamforspeed_car.fill(%.5f) end', poured)) end
  poured, pourIn, me.filling = 0, 0, false
  if pump.on then
    pump.on, sendIn = false, 0
    hush(pump.last) hush(pump.sound) -- the pump stops with the click, not when its piece is over
    pump.last, pump.sound = nil, nil
    ear('refuel_end')
    purse.dirty = true
  end
  if me.dry then command(me.id, 'if beamforspeed_car then beamforspeed_car.wake() end') me.dry = false end
end

local function driveIn(kind, place, price) -- place: where to for the mechanic
  if not wallet.pay(purse, price, kind == 'repair' and 'spentRepairs' or nil) then return end
  sound('event:>UI>Career>Buy_01')
  visit = {kind = kind, place = place, what = offer and offer.what, damage = map.objects[me.id] and map.objects[me.id].damage or 0, time = 0, id = me.id, chased = chased(), unseen = watch.unseen}
  command(me.id, 'controller.setFreeze(1)')
end

local function work()
  if visit.kind == 'swap' then
    local id = owned.swap(visit.car)
    if id then
      visit.id = id
      tell(visit.said or 'Your car is ready', 'good')
    else tell('This car cannot be made', 'bad') end
    return
  end
  if visit.kind == 'mechanic' then
    extras.makeRoom(visit.place.x, visit.place.y, 14)
    if world.tow(visit.id, visit.place) then tell('Good as new. The mechanic dropped you at the garage', 'good') end
    return
  end
  if visit.kind == 'repair' then
    if visit.what == 'all' then
      if world.repair(visit.id) then tell('Repaired. Like new', 'good') end
    else
      command(visit.id, string.format('if beamforspeed_car then beamforspeed_car.mend(%q) end', visit.what))
      tell('Repaired. ' .. garage.DONE[visit.what], 'good')
    end
    tapped = false
    return
  end
  color = garage.color(nextColor, color)
  world.paint(visit.id, garage.COLORS[color])
  local name = garage.COLORS[color].name
  local free, why = garage.shakesOff(visit.chased, visit.unseen, watch.caught)
  if free and police() and police().stop then
    police().stop('You got away!') -- the same words the chase ends with by itself
    tell('They have lost you. ' .. name, 'good')
  else tell(name .. (why and '. ' .. why or ''), why and 'bad' or 'good') end
  if extras.newLook and extras.newLook() then tell(name .. '. Nobody looks for this car now', 'good') end
  local cooler = owned.painted()
  if cooler and not why then tell(name .. '. ' .. cooler, 'good') end
end

local function updateVisit(dt)
  local before = visit.time
  visit.time = before + dt
  hud.fade = visit.time < BLACK and math.min(1, visit.time / (BLACK - 0.15)) or math.max(0, 1 - (visit.time - BLACK - 0.35) / (CLEAR - BLACK - 0.35))
  if before < BLACK and visit.time >= BLACK then safely('The garage', work) end
  if visit.time >= CLEAR then
    command(visit.id, 'controller.setFreeze(0)')
    hud.fade, visit = 0, nil
    save()
  end
end

-- The place of this car is taken by another one of his own, behind the black screen
local function swapCar(id, price, said)
  if visit or not me.id or price > 0 and not wallet.pay(purse, price, 'spentRepairs') then return false end
  visit = {kind = 'swap', car = id, said = said, time = 0, id = me.id, chased = chased(), unseen = watch.unseen}
  command(me.id, 'controller.setFreeze(1)')
  return true
end

local function settle(price)
  if not extras.settle() then return end
  wallet.pay(purse, price, 'spentRepairs')
  purse.dirty = true
  sound('event:>UI>Career>Buy_01')
  tell('Insurance exchanged. No police', 'good')
end

local function openShop(place)
  save()
  key.down, tapped = false, false
  ask('open', place)
  shop = ask('isOpen') and true or false
  if shop then
    nitrous.hold(bar, false)
    findOffer() -- nothing to offer in there
  else tell('The tuning garage is closed', 'bad') end
end

local function updateShop(dtReal)
  if not tuning then return end
  ask('update', dtReal)
  local open = ask('isOpen') and true or false
  if shop and not open then save() end -- what was bought there
  shop = open
end

local function updateKey(dt)
  hud.progress = 0
  if not key.down or key.done then return end
  key.time = key.time + dt
  local kind = offer and offer.kind
  if not kind then return end
  if kind == 'fuel' then
    if math.abs(me.speed) > STILL then key.done = true flush() -- he drives off: no more, and what is in it is paid for
    elseif key.time > TAP and not pour(dt) then flush() end
    hud.progress = me.full
    return
  end
  if kind == 'can' then
    hud.progress = math.min(1, key.time / fuel.CAN_TIME)
    if key.time >= fuel.CAN_TIME then
      key.done = true
      wallet.pay(purse, offer.price, 'spentFuel')
      poured, me.dry = fuel.CAN, true
      flush()
      tell('That gets you to the next pump')
    end
    return
  end
  if key.time < TAP then return end
  hud.progress = math.min(1, (key.time - TAP) / HOLD[kind])
  if hud.progress >= 1 then
    key.done = true
    if kind == 'settle' then settle(offer.price) elseif kind == 'job' then takeJob(offer.job) elseif kind == 'tuning' then openShop(offer.place) elseif kind == 'cars' then M.openCars() else driveIn(kind, offer.place, offer.price) end
  end
end

-- the action key: tap or hold
M.action = function(down)
  if not on then return end
  if phone.key(down) then return end
  if down then
    if visit or shop then return end
    if extras.closePage() then return end -- the result page first
    key.down, key.time, key.done = true, 0, false
    if (not offer or not offer.kind and not offer.menu) and extras.raceHold(true) then key.done = true return end
    if not offer or not offer.kind and not offer.menu then -- nothing to hold it for: so it is a tap, and we need not wait for the key to come up
      key.done = true
      tap()
    end
    return
  end
  extras.raceHold(false)
  if not key.down then return end -- letting go counts in the garage too, otherwise the key would stay down
  key.down = false
  flush()
  if not key.done and key.time < TAP then tap() end
end

M.phone = function() if on and (phone.isOpen() or not visit and not shop) then safely('The phone', phone.press) sendIn = 0 end end

-- the switches of the car (ESC, 4WD, differentials ...) and where it is with every picture, see cockpit.lua
M.cockpit = require('/lua/ge/extensions/beamforspeed/cockpit')
M.control = function() if on and not visit and not shop then safely('A switch', M.cockpit.use) end end
M.nextControl = function() if on and not visit and not shop then safely('The next switch', M.cockpit.next) sendIn = 0 end end

M.nitro = function(down) if on then nitrous.hold(bar, down) renewIn = 0 end end

-- the driver's own tricks, see powers.lua
M.power = function() if on and not visit and not shop then safely('A power', extras.use) end end
M.nextPower = function()
  if not on then return end
  if not extras.raceKind() then safely('A power', extras.next) end -- beside a racer it picks the kind of race
  sendIn = 0 -- the display shows it in this picture
end

---------------------------------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------------------------------

local function wrongSide() -- true on the lane of the others
  if me.speed < 15 then return false end
  local o = map.objects[me.id]
  local n1, n2, dist = map.findClosestRoad(o.pos)
  local graph = n1 and map.getGraphpath()
  local edge = graph and graph.graph[n1] and graph.graph[n1][n2]
  if not edge or dist > (graph.radius[n1] or 4) then return false end
  local a, b = graph.positions[n1], graph.positions[n2]
  if edge.oneWay and edge.inNode == n2 then a, b = b, a end
  local dx, dy = b.x - a.x, b.y - a.y
  local len = math.sqrt(dx * dx + dy * dy)
  if len < 1 then return false end
  local along = (o.dirVec.x * dx + o.dirVec.y * dy) / len
  if edge.oneWay then return along < -0.7 end
  if math.abs(along) < 0.7 or (graph.radius[n1] or 4) < 2.6 then return false end -- a narrow lane has no sides
  local right = ((me.x - a.x) * dy - (me.y - a.y) * dx) / len * (along > 0 and 1 or -1)
  return right * (map.getRoadRules().rightHandDrive and -1 or 1) < -0.8
end

local function nearMisses()
  local o = map.objects[me.id]
  if not o or me.speed < 14 then return end
  local dx, dy = o.dirVec.x, o.dirVec.y
  for id, other in pairs(map.objects) do
    if id ~= me.id then
      local rx, ry = other.pos.x - me.x, other.pos.y - me.y
      if rx * rx + ry * ry < 40 then
        local vx, vy = other.vel.x - o.vel.x, other.vel.y - o.vel.y
        nitrous.near(bar, id, rx * dx + ry * dy, rx * dy - ry * dx, math.sqrt(vx * vx + vy * vy), me.speed, o.objectCollisions[id] == 1)
      end
    end
  end
end

local function mark(i, kind, p, dist)
  local m = markPool[i] or {}
  markPool[i] = m
  m.kind, m.x, m.y, m.dist = kind, math.floor(p.x * 10) / 10, math.floor(p.y * 10) / 10, dist
  m.id, m.vx, m.vy, m.range, m.sees, m.h, m.fan, m.near = p.id, p.vx, p.vy, p.range, p.sees, p.h, p.fan, p.near
  m.r, m.inside = p.r, p.inside -- a hideout
  return i
end
local function nearer(a, b) return a.dist < b.dist end
local shown = {}
local function findMarks() -- the places around the car, nearest first
  local n = 0
  local function add(kind, p)
    local dist = math.sqrt((p.x - me.x) ^ 2 + (p.y - me.y) ^ 2)
    if dist < FAR or kind == 'goal' or kind == 'hideout' or p.always or p == way then
      n = mark(n + 1, kind, p, dist)
      markPool[n].asked = p == way or kind == 'hideout' or p.always or nil -- the player wants to go there: it always shows
    end
  end
  for _, p in ipairs(list) do if p.kind ~= 'fuel' or fits(p) then add(p.kind == 'both' and 'repair' or p.kind, p) end end
  if goalList[1] then add('goal', goalList[1]) end
  if not job then for _, o in ipairs(offers) do add('job', o) end end
  for _, p in ipairs(extras.places(crew.looksOut()) or {}) do add(p.kind, p) end -- races, events, patrol cars
  for _, p in ipairs(crew.places()) do add(p.kind, p) end
  for i = 1, math.max(n, #shown) do shown[i] = i <= n and markPool[i] or nil end
  table.sort(shown, nearer)
  for i = 1, MARKS do hud.marks[i] = shown[i] end
  local last = MARKS
  for i = MARKS + 1, n do -- and those that always show, however far they are
    if shown[i].asked or shown[i].kind == 'goal' then hud.marks[last], last = shown[i], last - 1 end
  end
end

local function look(dt) -- a few times per second
  if careerRuns() then return M.stop('The career has started, Beam for Speed is off.') end
  local id, veh = currentCar()
  me.walker = not id and veh and veh:getID() or nil
  if id ~= me.id then changeCar(id) end
  if veh then
    local x, y, z = veh:getPositionXYZ()
    if me.lastX and id then
      local d = math.sqrt((x - me.lastX) ^ 2 + (y - me.lastY) ^ 2)
      if d < 40 then purse.stats.distance = purse.stats.distance + d end -- more than that is a jump
    end
    me.x, me.y, me.z, me.lastX, me.lastY = x, y, z, x, y
  end
  if me.id then
    me.heard = me.heard + dt
    if me.heard > 2 then me.refill = me.refill or me.full hire(me.id) me.heard = 0 end -- the game has made the car anew
  end

  local test, news, said = police(), nil, nil
  if test and test.getState then
    local state, message = test.getState()
    local chase, _, team = test.getChase()
    local heat, time = watch.heat, watch.time
    news = chasewatch.update(watch, state, message, chase, team, me.id, dt)
    if news == 'started' then heard = watch.heat elseif watch.on and watch.heat > heard then heard = watch.heat if not watch.caught then ear('heat_up') end end
    if news == 'escaped' or news == 'busted' then
      local money = wallet.chase(purse, news, math.max(heat, watch.heat), math.max(time, watch.time))
      safely('The heat of the car', owned.over, news, math.max(heat, watch.heat))
      if news == 'busted' then
        local back, stays = crew.busted(-money)
        if back then
          money, purse.money = money + back, purse.money + back
          safely('The heat of the car', owned.forget, stays)
        end
      end
      said = news == 'escaped' and 'You got away: ' .. wallet.text(money, purse.free) or string.format('Busted: %s fine', wallet.text(-money))
      tell(said, news == 'escaped' and 'good' or 'danger')
      ear(news)
      safely('The result of the chase', extras.over, news, money)
      save()
    elseif news == 'fined' then
      local due, laws = extras.ticket(purse.free and math.huge or purse.money)
      local paid = wallet.ticket(purse, due)
      safely('The heat of the car', owned.over, news, 1)
      said = paid > 0 and 'Fine paid: ' .. wallet.text(paid) or 'Just a warning this time'
      tell(said .. (laws and laws[1] and '. ' .. laws[1] or ''), 'info')
      safely('The result of the chase', extras.over, news, -paid)
      save()
    elseif news == 'over' then safely('The result of the chase', extras.over, news, 0) end
  end
  safely('The heat of the car', owned.update, dt, chased(), watch.heat, watch.unseen)
  extras.known(owned.level())
  if test and test.showDisplay then safely('The display', test.showDisplay, true) end -- the police display stays on in this mode, also without a chase
  local low = me.id and fuel.warning(me.full) or nil
  if low ~= warned then
    warned = low
    if low then tell(low == 'empty' and 'Out of fuel' or 'Fuel ' .. low, low == 'low' and 'bad' or 'danger') end
  end
  updateJob(dt, news, said)
  findOffers(dt)
  if way and guide ~= 'job' and pickFor <= 0 and not way.via and places.to(way, me.x, me.y) < 12 then guide, way = nil, nil end -- we are there, and the game has taken its line away
  if not key.down or not offer or not offer.kind then findOffer()
  elseif math.abs(me.speed) > 3 or offer.kind == 'fuel' and math.abs(me.speed) > STILL then flush() findOffer() end
  findMarks()
  savedAt = savedAt + dt
  if purse.dirty and savedAt > 30 and not chased() and not shop then save() end
end

local function arrow(slot, kind)
  local place, dist = places.nearest(list, kind, me.x, me.y, kind == 'fuel' and fits or nil)
  local o = me.id and map.objects[me.id]
  if not place or not o then return end
  local a = arrowPool[slot]
  a.kind, a.dist = place.kind, math.floor(dist)
  a.angle = math.floor((math.atan2(place.x - me.x, place.y - me.y) - math.atan2(o.dirVec.x, o.dirVec.y)) * 100) / 100 -- + = to the right
  hud.arrows[slot] = a
end

local function freshen() -- marks that move: where they are now, not where they were at the last look around
  for i = 1, MARKS do
    local m = hud.marks[i]
    if m and m.id and m.vx then
      local x, y, vx, vy = extras.track(m.id)
      if x then m.x, m.y, m.vx, m.vy = math.floor(x * 100) / 100, math.floor(y * 100) / 100, math.floor(vx * 10) / 10, math.floor(vy * 10) / 10 end
    end
  end
  local f = core_camera and core_camera.getForward and core_camera.getForward()
  hud.look = f and math.floor(math.atan2(f.x, f.y) * 1000) / 1000 or nil -- the way the player looks, like the heading of the car on the map
end

-- The panel of the pump, in the same table as the gauge: only while he stands there
local function showPump()
  local f = hud.fuel
  local there = me.id and not visit and not shop and offer and offer.place and offer.place.kind == 'fuel' and (pump.on or math.abs(me.speed) < STILL)
  if not there then
    if f.title then f.title, f.part, f.litres, f.cost, f.price, f.key, f.on, f.full, f.broke = nil, nil, nil, nil, nil, nil, nil, nil, nil end
    if not offer or not offer.place or offer.place.kind ~= 'fuel' then pump.litres, pump.cost, pump.broke = 0, 0, nil end -- the next one starts at 0
    return
  end
  if not key.down and pump.broke then pump.broke = not wallet.has(purse, 1) end
  f.title, f.part, f.key = me.electric and 'Charging' or 'Gas station', math.floor(me.full * 1000) / 1000, tostring(hud.key or 't'):upper()
  f.litres, f.cost, f.price = math.floor(pump.litres * 10 + 0.5) / 10, math.floor(pump.cost * 100 + 0.5) / 100, me.electric and fuel.KWH or fuel.LITRE
  f.on, f.full, f.broke = pump.on, me.full > 0.99, me.full <= 0.99 and (pump.broke or not wallet.has(purse, 1)) or false
end

function send()
  safely('The marks on the map', freshen)
  local bad = damage()
  hud.money, hud.unit, hud.push = math.floor(purse.money), wallet.unit(), bar.on and me.share > 0
  hud.nitro.left, hud.nitro.on, hud.nitro.blocked, hud.nitro.word = math.floor(bar.left * 1000) / 1000, hud.push, me.emp, bar.word
  hud.fuel.left, hud.fuel.electric, hud.fuel.low = math.floor(me.full * 1000) / 1000, me.electric, fuel.warning(me.full) ~= nil
  showPump()
  hud.lamps, hud.tyres, hud.parts = car and car.lamps, car and car.tyres, me.id and worn or nil
  worn.tyres = math.min(1, (bad.flat * 0.5 + bad.gone) / math.max(1, bad.wheels or 4))
  worn.engine, worn.drive, worn.body = bad.engine, bad.drive, bad.body
  hud.menu = nil
  if offer and offer.menu and not visit then
    menu.title, menu.rows, menu.pick = tuning and 'GARAGE' or 'REPAIR', rows, pick
    hud.menu = menu
  end
  hud.word, hud.blocked, hud.walking = bar.word, me.emp, me.id == nil
  hud.full, hud.warn, hud.electric = math.floor(me.full * 1000) / 1000, fuel.warning(me.full), me.electric
  hud.prompt, hud.can = offer and offer.text, offer and offer.kind ~= nil or false
  hud.arrows[1], hud.arrows[2] = nil, nil
  if hud.warn or guide == 'fuel' then arrow(1, 'fuel') end
  if guide == 'spray' or guide == 'repair' then arrow(#hud.arrows + 1, guide)
  elseif bad.flat + bad.gone > 0 or bad.engine > 0.4 or bad.drive > 0.4 or bad.body > 0.4 then arrow(#hud.arrows + 1, 'repair') end
  hud.job = nil
  if job then
    local j, o, goal = jobLine, me.id and map.objects[me.id], goalList[1]
    j.kind, j.goal, j.left, j.dist, j.angle = jobs.KINDS[job.kind].name, goal and jobs.KINDS[job.kind].goal or 'Get away', math.ceil(goal and job.left or job.time), nil, nil
    if goal then j.dist = math.floor(math.sqrt((goal.x - me.x) ^ 2 + (goal.y - me.y) ^ 2)) end
    if goal and o then j.angle = math.floor((math.atan2(goal.x - me.x, goal.y - me.y) - math.atan2(o.dirVec.x, o.dirVec.y)) * 100) / 100 end
    if job.wait > 0 then hud.can, hud.progress = true, math.min(1, job.wait / jobs.WAIT) end
    hud.job = j
  end
  if hud.route then showRoute() end
  hud.guide = guide or false
  hud.v, hud.phone, hud.free, hud.mode, hud.rules = math.floor(math.abs(me.speed) * 10 + 0.5) / 10, phone.fields(), rulebook.free(), rulebook.mode, rulebook.rules
  if hud.phone then hud.phone.key, hud.phone.use = hud.phoneKey, hud.key end
  safely('The powers on the display', extras.fields, hud)
  safely('The switches on the display', M.cockpit.fields, hud)
  hud.car, hud.sight = owned.fields(), crew.looksOut()
  local words, part = crew.prompt()
  if words then hud.prompt, hud.can, hud.progress = words, true, part end
  hud.prompt = rulebook.words(hud.prompt)
  hud.clk = os.clock() -- the same clock the map gets, so that a late message does not shift the marks
  guihooks.trigger('BeamForSpeedHud', hud)
end

local extra = {} -- what the rest of the mode wants to know about the car
local function update(dtReal, dtSim)
  updateShop(dtReal)
  updateRoute(dtReal)
  if dtSim > 0 then
    tickIn, roadIn, renewIn = tickIn - dtSim, roadIn - dtSim, renewIn - dtSim
    if tickIn <= 0 then
      tickIn = TICK
      look(TICK)
      if not on then return end
    end
    if me.id and map.objects[me.id] then
      if roadIn <= 0 then roadIn, how.oncoming = 0.25, wrongSide() end
      nearMisses()
      how.speed, how.side, how.ground, how.share, how.blocked = me.speed, me.side, me.ground, me.share, me.emp or me.full <= 0 or visit ~= nil or shop
      local was = bar.on
      local go = nitrous.update(bar, how, dtSim)
      local note = nitrous.note(bar)
      if note and not visit and not shop then
        ear('nitro_' .. note)
        if note == 'full' then tell('Nitrous recharged', 'good') end -- the ding alone did not say what it was for
      end
      if go ~= was or renewIn <= 0 then
        renewIn = RENEW
        command(me.id, string.format('if beamforspeed_car then beamforspeed_car.nitrous(%s,%.3f) end', tostring(go), bar.left))
      end
    end
    if not shop then updateKey(dtSim) end
  end
  local want = bar.on and me.share or 0
  M.camera.push = M.camera.push + (want - M.camera.push) * math.min(1, dtReal * (want > M.camera.push and 7 or 4))
  if visit then updateVisit(dtReal) end
  safely('The switches', M.cockpit.update, dtReal, me.id)
  safely('The phone', phone.update, dtReal)
  safely('The crew', crew.update, dtSim)
  if deck then safely('The cards', deck.update, dtReal) end
  extra.revs = me.id and me.heard < 0.6 and me.revs or 0
  extra.ground, extra.nitro, extra.busy = me.ground, bar.on and me.share > 0, (shop or visit) and 'shop' or job and 'job' or nil
  safely('The powers and the traffic', extras.update, dtReal, dtSim, me.id, bar.word ~= nil, extra)
  local race = extras.outcome()
  if race then safely('The end of a race', rivals.outcome, race) end
  world.draw(list, me.x, me.y)
  world.draw(job and goalList or offers, me.x, me.y)
  sendIn = sendIn - dtReal
  if sendIn <= 0 then
    sendIn = SEND
    send()
  end
end

---------------------------------------------------------------------------------------------------
-- On and off
---------------------------------------------------------------------------------------------------

local function loadTuning()
  tuning = nil
  -- as an extension, not with require: only so the game tells it about the car being built, and its screen finds it
  if not rawget(_G, 'beamforspeed_tuning') and FS:fileExists('/lua/ge/extensions/beamforspeed/tuning.lua') then
    safely('Loading the tuning garage', function() extensions.load('beamforspeed_tuning') end)
  end
  local there = rawget(_G, 'beamforspeed_tuning')
  if type(there) == 'table' then tuning = there end
  if not rawget(_G, 'beamforspeed_deck') and FS:fileExists('/lua/ge/extensions/beamforspeed/deck.lua') then
    safely('Loading the cards', function() extensions.load('beamforspeed_deck') end)
  end
  deck = type(rawget(_G, 'beamforspeed_deck')) == 'table' and rawget(_G, 'beamforspeed_deck') or nil
  if deck then deck.setup(M.deckPages()) end
  ask('setup', {
    free = rulebook.free,
    money = function() return purse and purse.money or 0 end,
    pay = function(amount) return purse ~= nil and (purse.free or wallet.pay(purse, amount)) end, -- parts cost nothing in freeplay, as the page says
    say = tell,
    repair = function() return garage.price('all', damage()) end, -- a car built anew is a whole car, so the damage is paid first
    fuel = function() return me.refill or me.full end,
    owned = function() purse.tuning = purse.tuning or {} return purse.tuning end,
  })
end

-- Garages, jobs and the traffic all need the roads of the map. The game reads those last, so a start during loading comes too early
local function roadsKnown()
  local graph = map.getGraphpath()
  return graph and graph.graph and next(graph.graph) ~= nil or false
end
local noRoads = false

-- what the garage, the crew and the page with the cards need from here
local function heading() local c = me.id and map.objects[me.id] return c and c.dirVec.x or 0, c and c.dirVec.y or 1 end
M.ownWorks = function()
  local at, state = {}, {}
  return {
    purse = function() return purse end, say = tell, id = function() return me.id end, file = function() return saveFile end, fuel = function() return me.refill or me.full end,
    fresh = function(id, full) -- the car was changed for another one: nothing of the old one counts any more
      me.id = nil
      extras.newCar()
      changeCar(id)
      me.refill = full or 1
    end,
    pay = function(amount) return purse ~= nil and wallet.pay(purse, amount) end,
    watch = function() state.on, state.heat, state.unseen, state.caught = chased(), watch.heat, watch.unseen, watch.caught return state end,
    me = function() at.id, at.x, at.y, at.z, at.speed = me.id, me.x, me.y, me.z, me.speed at.dx, at.dy = heading() return at end,
    spot = function(low, high, behind)
      local dx, dy = heading()
      local d = (low + high) / 2 * (behind and -1 or 1)
      return extras.spot({near = {x = me.x + dx * d, y = me.y + dy * d}, max = (high - low) / 2 + 60, where = 'shoulder'})
    end,
    guide = function(x, y, z, name) M.leadTo(x, y, z, name) end, jam = extras.jam,
    mend = function()
      if me.id then world.repair(me.id) end
      bar.left, bar.rest = 1, 0
    end,
    nextCar = owned.nextCar, cars = owned.count, heat = owned.points, cool = owned.cool,
    swap = function(id)
      local hunted = chased()
      if not swapCar(id, 0, hunted and 'You are somebody else now' or 'The runner brought your car') then return false end
      if hunted and police() and police().stop then police().stop('You got away!') end
      return true
    end,
  }
end

M.deckPages = function()
  local function pay(amount) return purse ~= nil and wallet.pay(purse, amount) end
  local function cars(card, action)
    local answer, id = owned.act(card, action, pay)
    if answer == 'swap' then
      deck.close()
      return swapCar(id, wallet.most(purse, garage.price('all', damage())))
    elseif answer == 'bought' then ear('money') return 'cars'
    elseif answer == true then ear(action == 'sell' and 'money' or 'part') end
    return answer
  end
  return {money = function() return purse and purse.money or 0 end, free = rulebook.free, pages = {
    cars = {make = function() return owned.garagePage(garage.price('all', damage())) end, act = cars},
    shop = {make = owned.shopPage, act = cars, back = 'cars'},
    crew = {make = crew.page, act = crew.act},
    rivals = {make = rivals.page, act = function(card, action)
      local ok = rivals.act(card, action)
      if ok then deck.close() end
      return ok
    end},
  }}
end
M.openCars = function()
  key.down, tapped = false, false
  if not deck or rulebook.free() or not deck.open('cars') then tell('The garage is closed', 'bad') end
end
M.openCrew = function() if on and deck and not chased() and not visit and not shop then deck.open('crew') end end

M.openRivals = function() if on and deck and rivals.on() and not chased() and not visit and not shop then deck.open('rivals') end end
M.rivalWorks = function()
  return {purse = function() return purse end, say = tell, ear = ear, race = extras.challenge, room = owned.room,
    gain = function(p) owned.gain(p.car[1], p.car[2], p.worth, rivals.HOT) end,
    busy = function() return chased() and 'Lose the police first' or job and 'Finish your job first' or not me.id and 'You are not in a car' or nil end}
end

local function findPlaces()
  noRoads = true
  safely('Looking at the roads', function() noRoads = not roadsKnown() end)
  if not safely('Finding the garages', function() list = world.find() end) then list = {} end
  if not safely('Finding places for jobs', function() points = world.jobPoints() end) then points = {} end
  local kinds = {}
  for _, p in ipairs(list) do kinds[p.kind] = (kinds[p.kind] or 0) + 1 end
  log('I', logTag, string.format('Found on this map: %d gas stations, %d repair garages, %d respray garages, %d places for jobs%s', kinds.fuel or 0,
    (kinds.repair or 0) + (kinds.both or 0), kinds.spray or 0, #points, noRoads and '. The roads are not there yet, so this is done again' or ''))
  if gameplay_rawPois then gameplay_rawPois.clear() end
end

-- the map has its roads now
local function roadsCame()
  if not on or not noRoads or not roadsKnown() then return end
  findPlaces()
  guide, way, wayIn, pickFor, hud.route = nil, nil, nil, 0, nil
  safely('The traffic', extras.again)
end

-- directions to something that is going on (a race, an event): x, y, z, name. nil = no more. via: along these places, on: and how it goes on after that
local function eventWay(x, y, z, name, via, on)
  if not x then
    if guide == 'event' then noWay() end
    return
  end
  if guide == 'job' then return end
  guide, way, wayIn, pickFor, hud.route = 'event', {kind = 'event', x = x, y = y, z = z or me.z, name = name, via = via, on = on}, nil, 0, nil
  safely('The directions', showWay, way)
end

M.leadTo = eventWay -- for the crew

-- what the rows of the phone do, see phone.lua
M.PICKUP = 150 -- dollars the mechanic takes for the way, on top of the repair
M.phoneWorks = function()
  local function hasCar() return me.id ~= nil and map.objects[me.id] ~= nil end
  return {
    free = rulebook.free, rules = function() return rulebook.rules end, chased = chased, car = hasCar, say = tell,
    busy = function() return visit and 'The garage is at work' or nil end,
    ear = function(name) sound(name == 'phone_key' and 'event:>UI>Career>Checkbox' or 'event:>UI>Missions>Info_Open') end,
    mechanic = function()
      local place = places.nearest(list, 'repair', me.x, me.y)
      return math.floor(wallet.most(purse, M.PICKUP + garage.price('all', damage()))), place and (world.NAMES[place.kind] or 'Garage')
    end,
    call = function(price) -- fade out, the car stands at the garage and is whole, fade in
      local place = places.nearest(list, 'repair', me.x, me.y)
      if not place or not hasCar() or visit or chased() then return end
      driveIn('mechanic', place, price)
      if job then endJob(nil, 'The job is off. The mechanic took the car', 'info') end
    end,
    place = function(kind) local p, d = places.nearest(list, kind, me.x, me.y, kind == 'fuel' and hasCar() and fits or nil) return p and d or nil end,
    lead = function(kind)
      local p = places.nearest(list, kind, me.x, me.y, kind == 'fuel' and hasCar() and fits or nil)
      if not p or guide == 'job' then return end
      guide, way, pickFor, wayIn, hud.route = kind, p, 0, nil, nil
      showWay(p)
    end,
    racer = function()
      local c = extras.racer(me.x, me.y)
      if c then return c.x, c.y, c.z, math.sqrt((c.x - me.x) ^ 2 + (c.y - me.y) ^ 2) end
    end,
    guide = eventWay, guiding = function() return way and way.name end,
    wanted = function(heat) extras.wanted(heat, 'You asked for it') end,
    cars = function() -- the career side remembers the car for the next time
      if beamforspeed_career and beamforspeed_career.isRunning() and beamforspeed_career.changeCar then beamforspeed_career.changeCar() else core_vehicles.openSelectorUI() end
    end,
    crew = crew.rows, crewNote = crew.note, chooseCrew = function() M.openCrew() end,
    rivals = rivals.note, openRivals = function() M.openRivals() end,
    map = function() if freeroam_bigMapMode then freeroam_bigMapMode.toggleBigMap() end end,
  }
end

-- o.file: another save than the usual one, for the career. o.mode: 'career' or 'freeplay', o.rules: 'arcade' or 'realistic', see rulebook.lua
local function start(o)
  if on then return true end
  if not getCurrentLevelIdentifier() then ui_message('Load a map first.', 5, 'beamforspeed') return false end
  if careerRuns() then ui_message("Beam for Speed has its own career. Leave the game's career first.", 6, 'beamforspeed') return false end
  local file = type(o) == 'table' and o.file
  saveFile = type(file) == 'string' and file:find('^/?settings/beamforspeed/[%w_%-]+%.json$') and file or SAVE
  rulebook.start(o)
  purse = wallet.new(not rulebook.free() and jsonReadFile(saveFile) or nil)
  wallet.points = rulebook.free()
  if wallet.points then wallet.play(purse) end -- 0 points, every time
  minutesPtr[0], nextColor, savedAt = purse.settings.minutes or fuel.MINUTES, purse.settings.color, 0
  bar, watch, offer, visit, guide, way = nitrous.new(), chasewatch.new(), nil, nil, nil, nil
  pickFor, wayIn, hud.route, shop, me.refill = 0, nil, nil, false, nil
  car, tapped, warned, hud.alert, hud.menu = nil, false, nil, nil, nil
  key.down, tickIn, sendIn, renewIn, roadIn, poured, M.failed = false, 0, 0, 0, 0, 0, nil
  hud.fade, hud.note, hud.job, job, offers, goalList[1], offerIn, misses = 0, nil, nil, nil, {}, nil, 1, 0
  hud.key = core_input_bindings and core_input_bindings.getControlForAction('beamforspeed_action') or 't' -- as the player has set it
  on = true
  local works = M.ownWorks()
  safely('The own cars', owned.start, works)
  safely('The crew', crew.start, works)
  safely('The rivals', rivals.start, M.rivalWorks())
  safely('The powers and the traffic', extras.start, {say = tell, places = function() return list end, offence = owned.offence, ear = ear, guide = eventWay, key = function() return tostring(hud.key or 't'):upper() end,
    earn = function(amount) if purse then wallet.earn(purse, amount) end end,
    pay = function(amount) return purse ~= nil and wallet.pay(purse, amount) end,
    money = function() return purse and (purse.free and math.huge or purse.money) or 0 end, record = function() return purse and purse.record end,
    trick = function(amount) if purse then purse.stats.tricks = purse.stats.tricks + amount end end})
  hud.phoneKey = core_input_bindings and core_input_bindings.getControlForAction('beamforspeed_phone') or 'o'
  phone.start(M.phoneWorks())
  M.cockpit.start()
  findPlaces()
  loadTuning()
  -- the game's own button at its pumps fills up for free. In this mode it says how it goes here
  if freeroam_gasStations and freeroam_gasStations.refuelCar then
    pumpRefuel = freeroam_gasStations.refuelCar
    freeroam_gasStations.refuelCar = function() tell(rulebook.free() and 'Fuel costs points here. Stop at the pump and hold the action key' or 'Fuel costs money here. Stop at the pump and hold the action key') end
  end
  tell('Beam for Speed')
  return true
end

local function stop(text)
  if not on then return end
  if shop then ask('close') shop = false end
  if deck then safely('The cards', deck.close) end
  phone.stop()
  safely('The switches', M.cockpit.stop)
  rulebook.stop()
  safely('The powers and the traffic', extras.stop)
  flush()
  if job then endJob(nil) end -- leaving, or another map: the job is gone
  if visit then command(visit.id, 'controller.setFreeze(0)') visit = nil end
  safely('The own cars', owned.stop)
  safely('The crew', crew.stop)
  safely('The rivals', rivals.stop)
  save()
  on, wallet.points = false, false
  if me.id then dismiss(me.id) me.id = nil end
  safely('The flames', glow.remove)
  if police() and police().showDisplay then safely('The display', police().showDisplay, false) end
  if pumpRefuel then freeroam_gasStations.refuelCar, pumpRefuel = pumpRefuel, nil end
  if guide then noWay() end
  if gameplay_rawPois then gameplay_rawPois.clear() end
  list, offers, points, offer, purse, M.camera.push = {}, {}, {}, nil, nil, 0
  guihooks.trigger('BeamForSpeedHud', {on = false})
  if text then ui_message(text, 5, 'beamforspeed') end
end

local function drawWindow()
  im.SetNextWindowSize(im.ImVec2(360, 260), im.Cond_FirstUseEver)
  local look = require('/lua/ge/extensions/policecommand/lib/windowStyle')
  look.push()
  if im.Begin('Beam for Speed', windowOpen) then
    if not on then
      im.TextWrapped('Drive, get away from the police, earn money. It has its own save.')
      if im.Button('Start') then start() end
    else
      im.Text((purse.free and 'Points: ' or 'Money: ') .. wallet.text(math.floor(purse.money)))
      im.Text(string.format('Got away %d times, busted %d times, highest heat %d', purse.stats.escaped, purse.stats.busted, purse.stats.bestHeat))
      if im.SliderInt('Minutes with a full tank', minutesPtr, 10, 60) then
        purse.dirty = true
        if me.id then hire(me.id) end
      end
      im.Text(string.format('Jobs: %d done, %d failed, %s earned', purse.stats.jobs, purse.stats.jobsFailed, wallet.text(purse.stats.jobMoney)))
      if job then
        im.Text(string.format('Running: %s, up to %s', jobs.KINDS[job.kind].name, wallet.text(job.pay)))
        if im.Button('Give up the job') then endJob(nil, 'You gave up the job', 'info') end
      end
      trafficPtr[0] = extras.trafficOn and true or false
      if im.Checkbox('Civilian traffic', trafficPtr) then safely('The powers and the traffic', extras.setTraffic, trafficPtr[0]) end
      if extras.trafficOn then
        trafficPtr[0] = extras.copies and true or false
        if im.Checkbox('Many cars, also far away', trafficPtr) then safely('The powers and the traffic', extras.setCopies, trafficPtr[0]) end
        local t = extras.trafficInfo()
        if t then im.TextWrapped(t.text) end
      end
      if police() and not watch.on and im.Button('Start a police chase') then extras.wanted(3, 'asked for') end
      if police() and not watch.on and im.Button('Start a traffic stop') then extras.wanted(1, 'asked for') end
      if im.Button(M.roadView and M.roadView.isOn() and 'Hide what the AI thinks' or 'Show what the AI thinks') then M.toggleRoadView() end
      if im.Button('Leave Beam for Speed') then
        if beamforspeed_career and beamforspeed_career.isRunning() then beamforspeed_career.leave() else stop() end -- back to the title screen when it began there
      end
    end
  end
  im.End()
  look.pop()
end

-- the way on the small map
local smallmap = require('/lua/ge/extensions/beamforspeed/lib/smallmap')
M.smallWay = smallmap.new()
local function sendWay(points) guihooks.trigger('BeamForSpeedWay', {points = points}) end
local function drawWay(dt)
  local planner = core_groundMarkers and core_groundMarkers.routePlanner
  local road, s, stop = extras.raceRoad()
  smallmap.update(M.smallWay, dt, road, s, stop, planner and planner.path, vec3, sendWay)
end
M.onMinimapRouteOverride = function(routes) -- the game asks: what else is there to draw?
  local rest = on and smallmap.rest(M.smallWay)
  if rest and rest[2] then routes[#routes + 1] = rest end
end

M.onUpdate = function(dtReal, dtSim)
  if windowOpen[0] and getCurrentLevelIdentifier() then drawWindow() end
  if on then safely('Beam for Speed', update, dtReal, dtSim) if not visit and not shop then extras.cards(dtReal) end end
  if on then safely('The way on the small map', drawWay, dtReal)
  elseif M.smallWay.sent ~= '' then M.smallWay = smallmap.new() sendWay(false) end
  if M.roadView then safely('The road view', M.roadView.update, dtSim) end
end
-- right before the picture is drawn, after the physics: only here the car is where it will be seen
M.onPreRender = function(dtReal, dtSim)
  if on and me.id then safely('The place of the car', M.cockpit.pose, me.id) end
  if not on or M.failed and M.failed['Drawing the flames'] then return end
  if not safely('Drawing the flames', glow.update, me.id, me.share, dtReal, dtSim) then pcall(glow.off) end -- nothing may hang in the air
end
M.onGetRawPoiListForLevel = function(level, elements) if on then safely('The big map', world.onBigMap, list, elements) safely('The big map', world.jobsOnBigMap, offers, elements) end end
M.onVehicleDestroyed = function(id)
  if on and id == me.id then
    me.id = nil
    if job then safely('Ending the job', endJob, nil, 'Job failed: the car is gone') end
    if visit and visit.id == id then visit, hud.fade = nil, 0 end
    car = nil
    safely('The flames', glow.ends, NONE)
    safely('The flames', glow.off)
  end
end
-- the game makes a car: those nobody sits in get no dashboard drawn by a web page and none of the pieces that cannot be seen. What they touch of themselves is
-- looked at less closely too, as the game does it for its own traffic
local light = {}
M.onJbeamLoadingPhase2 = function(_, id, car, _, config)
  local order = type(config) == 'table' and config.additionalVehicleData
  light[id or 0] = type(order) == 'table' and order.beamforspeedNoScreen or nil
  if not light[id or 0] then return end
  safely('The dashboards', screens.strip, car, config)
  safely('The hidden pieces', function()
    local gone, dark, lamps = slim.strip(car, config)
    local name = tostring(car.model) .. ' ' .. tostring(config.partConfigFilename or '')
    if not light[name] then light[name] = true log('I', logTag, string.format('Made light: %s: %d pieces nobody sees are not loaded, %d of %d lamps', name, gone, dark or 0, lamps or 0)) end
  end)
end
M.onVehicleSpawned = function(id)
  if light[id] then
    light[id] = nil
    local veh = getObjectByID(id)
    if veh then veh:queueLuaCommand('obj:setSelfCollisionMode(2)') end
  end
  if on and id == me.id then carReloaded() end
end -- other parts were fitted: the car is new inside
M.onVehicleResetted = function(id)
  if not on or id ~= me.id then return end
  if bar then nitrous.hold(bar, false) bar.on, renewIn = false, 0 end -- a key that is still down has to be pressed again
  extras.reset(id)
end
M.onNavgraphReloaded = function() safely('The new roads', roadsCame) end
M.onClientEndMission = function() stop() end
M.onExtensionUnloaded = function() stop() end

M.start, M.stop = start, stop
M.setRules = function(rules) return on and rulebook.change(rules) or false end -- the pause menu
M.carReloaded = carReloaded
M.saveFile = function() return saveFile end -- start({file = ...}) takes another one
-- for the police: whether the nitrous pushes right now, and how much of it is left, 0 to 1
M.makeRoom = extras.makeRoom -- for the police, see policecommand/boxTest.lua
M.boost = function()
  if not on then return false, 0 end
  return bar.on and me.share > 0, bar.left
end
M.toggle = function() if on then stop() else start() end end
M.toggleWindow = function() windowOpen[0] = not windowOpen[0] end
-- what the traffic, the police and the racers think, drawn into the world. Loaded when somebody asks for it for the first time
M.toggleRoadView = function()
  M.roadView = M.roadView or require('/lua/ge/extensions/beamforspeed/roadview')
  M.roadView.toggle()
end
M.isOn = function() return on end
M.hudShown = function(yes) seen = yes and true or false end -- sent by the display itself
M.getSave = function() return purse and wallet.data(purse) end
M.getPlaces = function() return list end
M.getJobs = function() return offers, job end
M.giveUp = function() if on then endJob(nil, 'You gave up the job', 'info') end end
M.pay = function(amount) return on and wallet.pay(purse, amount) or false end   -- for jobs and shops to come
M.strength = function(id, power, weight) if on and id == me.id then extras.strength(power, weight) end end -- the car says how strong it is
M.earn = function(amount) if on then wallet.earn(purse, amount) end end

return M
