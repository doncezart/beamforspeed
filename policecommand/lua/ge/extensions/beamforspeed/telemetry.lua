-- Writes down how the player drives, and how the rival next to him drives: ten times a second, as text, into beamforspeed/drives/ in the game's user
-- folder. With it the racers can be compared with a real driver on the same road. It costs next to nothing: numbers go into a table, and every few
-- seconds the table is added to the file. Nothing is sent anywhere and nothing is ever deleted: with FILES files it stops.
--   D,t,x,y,z,speed,dx,dy,gas,brakes,gear              the player (m, m/s, pedals 0 to 1)
--   H,t,x,y,speed,dx,dy,wants,brakes,s,l,off,shift,slide,grip,why,gas,brakes,gear,revs     the rival, his feet four times a second. brakes: m/s2 he is told to lose, -1 = he sees to it himself
--   C,t,id,x,y,speed,dx,dy             others within NEAR m, once a second. id = c and the number of a driver: a copy without a car of its own
--   B,t,id,s,l,v                       whom the rival brakes for: m ahead of him, m beside the middle of the road, m/s along it. When it changes, and twice a second
--   R,t,kind,goal,hp per tonne of the rival,node node node ...        a race begins, on these roads
--   E,t                                and is over
--   M,t,map,hp per tonne,mass          the car of the player, whenever it is another one
local M = {}

local FOLDER, STEP, FLUSH, NEAR = 'beamforspeed/drives/', 0.1, 5, 120
local FILES, LONGEST = 40, 3e6 -- files at most, and characters in one of them
local format, concat = string.format, table.concat

local lines, n, size, file, off = {}, 0, 0, nil, false
local clock, stepIn, flushIn, othersIn, still = 0, 0, FLUSH, 0, 0
local racing, car
local byIn, lastBy = 0, nil

local function add(text) n = n + 1 lines[n] = text end

local function flush()
  flushIn = FLUSH
  if n == 0 or off then return end
  local text = concat(lines, '\n', 1, n) .. '\n'
  for i = 1, n do lines[i] = nil end
  n = 0
  if not file or size > LONGEST then
    local fs = rawget(_G, 'FS')
    if not fs or not fs.directoryExists then off = true return end
    if not FS:directoryExists(FOLDER) then FS:directoryCreate(FOLDER, true) end
    if #(FS:findFiles(FOLDER, '*.csv', 0, false, false) or {}) >= FILES then
      off = true
      log('I', 'beamforspeed', 'Drives: ' .. FILES .. ' files are there, no more are written')
      return
    end
    if file then car = nil end -- his car once more at the top of the new one
    file, size = FOLDER .. os.date('drive_%Y-%m-%d_%H%M%S.csv'), 0
    log('I', 'beamforspeed', 'Drives: writing ' .. file)
  end
  local f = io.open(file, 'a')
  if not f then off = true log('W', 'beamforspeed', 'Drives: cannot write ' .. file) return end
  f:write(text)
  f:close()
  size = size + #text
end
M.flush = flush

local function record(W, race)
  local me = W.me
  if not me or not me.id or not me.x then return end
  if me.id ~= car and me.ratio then
    car = me.id
    add(format('M,%.2f,%s,%.0f,%.0f', clock, tostring(getCurrentLevelIdentifier and getCurrentLevelIdentifier() or '-'), me.ratio, me.weight or 0))
  end
  local on = race and race.phase == 'race' and race.way and race
  if on ~= racing then
    if racing then add(format('E,%.2f', clock)) end
    racing = on
    if on then add(format('R,%.2f,%s,%.0f,%.0f,%s', clock, tostring(race.kind), race.track and race.track.goalS or 0, race.ratio or 0, concat(race.way.nodes or {}, ' '))) end
  end
  still = (me.speed or 0) < 1 and still + STEP or 0
  if still > 3 and not on then return end -- he stands: nothing to learn
  add(format('D,%.2f,%.2f,%.2f,%.1f,%.2f,%.3f,%.3f,%.2f,%.2f,%d', clock, me.x, me.y, me.z or 0, me.speed or 0, me.dx or 0, me.dy or 0, me.gas or 0, me.brakes or 0, me.gear or 0))
  if on and race.his and race.his.x and race.pilot then
    local h, p, c = race.his, race.pilot, race.cmd or {}
    add(format('H,%.2f,%.2f,%.2f,%.2f,%.3f,%.3f,%.1f,%.1f,%.1f,%.2f,%.2f,%.2f,%.3f,%.2f,%s,%.2f,%.2f,%d,%.0f', clock, h.x, h.y, h.speed or 0, h.dx or 0, h.dy or 0, c.speed or 0, c.slow or -1,
      p.s or 0, p.l or 0, p.off or 0, p.shift or 0, h.slide or 0, race.grip or 1, tostring(p.why or '-'), race.gas or 0, race.brakes or 0, race.gear or 0, race.revs or 0))
  end
  local plan = on and race.pilot and race.pilot.plan
  local by = plan and race.pilot.why == 'traffic' and plan.by
  byIn = byIn - STEP
  if by and (byIn <= 0 or by.who ~= lastBy) then
    byIn, lastBy = 0.5, by.who
    add(format('B,%.2f,%s,%.1f,%.2f,%.1f', clock, tostring(by.who and (by.who.id or by.who.key and 'c' .. tostring(by.who.key)) or '-'), by.s - (race.pilot.s or 0), by.l, by.v))
  end
  othersIn = othersIn - STEP
  if othersIn <= 0 then
    othersIn = 1
    for _, o in ipairs(W.cars or {}) do
      if o.x and (o.id or o.key) and (o.x - me.x) ^ 2 + (o.y - me.y) ^ 2 < NEAR * NEAR then
        add(format('C,%.2f,%s,%.1f,%.1f,%.1f,%.2f,%.2f', clock, tostring(o.id or 'c' .. tostring(o.key)), o.x, o.y, o.speed or 0, o.dx or 0, o.dy or 0))
      end
    end
  end
end

-- race: the one of races.lua, or nil
function M.update(W, race, dt)
  if off then return end
  clock, stepIn, flushIn = clock + dt, stepIn - dt, flushIn - dt
  if stepIn <= 0 then stepIn = math.max(0, stepIn + STEP) record(W, race) end
  if flushIn <= 0 then flush() end
end

function M.stop()
  flush()
  lines, n, size, file, off, racing, car, still = {}, 0, 0, nil, false, nil, nil, 0
end

return M
