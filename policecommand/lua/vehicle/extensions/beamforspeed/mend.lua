-- Damage by kind (tyres, engine, drive, body): how bad each one is, and repairing one without the others.
-- Where the game lets us, a repair happens in place: air and grip back into a tyre, the engine and the brakes as new.
-- What is torn off or bent can only be mended by the game setting the whole car back to new. Then we note first how everything
-- else looked, and bend and break that again right after, the way the game's own save function (beamstate.save and load) does it.

local M = {}

local kinds = require('extensions/beamforspeed/kinds')

local max, huge = math.max, math.huge

local AIR = 101325                       -- Pa around the car
local BENT = 0.15                        -- a part of the drive bent worse than this needs the whole reset
local HOLDS = 0.6                        -- m around a wheel that came off: what is in there gets new with it, else the new wheel hangs in the air
local note                               -- how the car looked before the reset, see look()

local function safe(what, fn, ...)
  local ok, a, b = pcall(fn, ...)
  if not ok then log('E', 'beamforspeed_car', what .. ' failed: ' .. tostring(a)) return nil end
  return a == nil and true or a, b
end

-- a local value inside a function of the game: a few counters have to be set back there, and the game offers no other way
local function inside(fn, name)
  if type(fn) ~= 'function' or not debug or not debug.getupvalue then return end
  for i = 1, 60 do
    local n, value = debug.getupvalue(fn, i)
    if not n then return end
    if n == name then return value end
  end
end

local function hurt(group, name) -- the game writes yes, no or a number
  local how = damageTracker.getDamage(group, name)
  return how == true or type(how) == 'number' and how > 0.05
end

local function engines() local list = {} for _, e in pairs(powertrain.getDevicesByCategory('engine') or {}) do list[e.name or #list] = e end return list end

---------------------------------------------------------------------------------------------------
-- How bad it is
---------------------------------------------------------------------------------------------------

local state = {flat = 0, gone = 0, wheels = 0, engine = 0, drive = 0, body = 0}
function M.state() return state end

function M.tyre(w) return w.isBroken and 2 or w.isTireDeflated and 1 or w.isPunctured and 1 or 0 end

-- about once per second
function M.measure()
  local flat, gone, all, engine, drive = 0, 0, 0, 0, 0
  for _, w in pairs(wheels.wheels) do
    local t = M.tyre(w)
    all = all + 1
    if t == 2 then gone = gone + 1 drive = kinds.add(drive, kinds.WHEEL) elseif t == 1 then flat = flat + 1 end
    if w.isBrakeMolten then drive = kinds.add(drive, kinds.BRAKE) end
  end
  for name, bad in pairs(kinds.ENGINE) do if hurt('engine', name) then engine = kinds.add(engine, bad) end end
  local motors = engines()
  for _, d in pairs(powertrain.getDevices() or {}) do
    if d.isBroken then
      if motors[d.name] then engine = 1 elseif d.type ~= 'wheel' then drive = kinds.add(drive, kinds.DEVICE) end
    end
  end
  for path, part in pairs(beamstate.getPartDamageData() or {}) do
    local kind = part.damage > 0.05 and kinds.of(path)
    if kind == 'engine' then engine = kinds.add(engine, part.damage * kinds.PART) elseif kind == 'drive' then drive = kinds.add(drive, part.damage * kinds.PART) end
  end
  state.flat, state.gone, state.wheels, state.engine, state.drive = flat, gone, all, engine, drive
  state.body = kinds.body(max(0, (beamstate.damage or 0) - 1000 * flat)) -- the game counts 1000 for every burst tyre
  return state
end

---------------------------------------------------------------------------------------------------
-- In place
---------------------------------------------------------------------------------------------------

local function torn(w) -- a tyre with broken threads holds no air
  local d = v.data.wheels[w.wheelID]
  if w.isBroken or not d then return true end
  for _, name in ipairs({'treadBeams', 'sideBeams', 'peripheryBeams', 'reinfBeams', 'pressuredBeams'}) do
    for _, cid in pairs(d[name] or {}) do if obj:beamIsBroken(cid) then return true end end
  end
  return false
end

local function inflate(w) -- everything beamstate.deflateTire did, backwards
  local d = v.data.wheels[w.wheelID]
  local group = d.pressureGroup and v.data.pressureGroups and v.data.pressureGroups[d.pressureGroup]
  local full = w.startingPressure or 0
  if full <= AIR then full = (d.pressurePSI or 30) * 6894.757 + AIR end
  if group then obj:setGroupPressure(group, full) end
  if w.isTireDeflated then
    for _, cid in pairs(d.treadNodes or {}) do
      local n = v.data.nodes[cid]
      if n and n.frictionCoef then obj:setNodeFrictionSlidingCoefs(cid, n.frictionCoef, n.slidingFrictionCoef or n.frictionCoef) end
    end
    for _, name in ipairs({'treadBeams', 'sideBeams', 'peripheryBeams', 'reinfBeams'}) do
      for _, cid in pairs(d[name] or {}) do
        local b = v.data.beams[cid]
        if b then obj:setBeamSpringDamp(cid, b.beamSpring, b.beamDamp, b.springExpansion or -1, b.dampExpansion or -1) end
      end
    end
    for _, cid in pairs(d.pressuredBeams or {}) do
      local b = v.data.beams[cid]
      if b and b.pressure then obj:setBeamPressureRel(cid, b.pressure - AIR, b.maxPressure and b.maxPressure < huge and b.maxPressure - AIR or huge, -1, -1) end
    end
    beamstate.damageExt = max(0, (beamstate.damageExt or 0) - 1000)
  end
  if w.tirePunctureLoop then obj:stopSFX(w.tirePunctureLoop) end
  w.isTireDeflated, w.isPunctured, w.punctureAngle = false, false, 0
  damageTracker.setDamage('wheels', 'tire' .. w.name, false)
  local count = inside(beamstate.deflateTire, 'wheelBrokenBeams') -- else the game thinks it has burst already, and it never would again
  if count then count[w.wheelID] = nil end
end

local function straighten(kind) -- the game's counters of bent parts
  local parts = inside(beamstate.getPartDamageData, 'partDamageData')
  for path, part in pairs(parts or {}) do if kinds.of(path) == kind then part.beamsBroken, part.beamsDeformed = 0, 0 end end
end

local function renew(d, data) -- one part of the powertrain, in the order the game does it
  for _, g in ipairs(d.deformGroups or {}) do
    d.deformGroupDamages[g.groupType], d.deformGroupLastDamages[g.groupType] = 0, 0
    for _, name in pairs(type(g.groupNames) == 'table' and g.groupNames or {g.groupNames}) do
      local group = beamstate.deformGroupDamage[name]
      if group then group.eventCount, group.damage = 0, 0 end
    end
  end
  d:reset(data)
  damageTracker.setDamage('powertrain', d.name, d.isBroken or false)
  if d.registerStorage then
    for _, name in pairs(type(d.energyStorage) == 'table' and d.energyStorage or {d.energyStorage}) do
      if energyStorage.getStorages()[name] then d:registerStorage(name) end
    end
  end
  if d.resetSounds then d:resetSounds(data) end
end

local function newEngine()
  local data = inside(powertrain.reset, 'deviceJbeamData')
  if not data then return false end
  for name, e in pairs(engines()) do if not data[name] or not e.reset then return false end end
  for name, e in pairs(engines()) do renew(e, data[name]) end
  for name in pairs(kinds.ENGINE) do damageTracker.setDamage('engine', name, false) end
  straighten('engine')
  powertrain.calculateTreeInertia()
  if (electrics.values.ignitionLevel or 0) >= 2 then electrics.setIgnitionLevel(3) end
  return true
end

local function newDrive()
  local data, motors = inside(powertrain.reset, 'deviceJbeamData'), engines()
  for _, d in pairs(powertrain.getDevices()) do
    if d.isBroken and not motors[d.name] then
      if not data or not data[d.name] or not d.reset then return false end
      renew(d, data[d.name])
    end
  end
  for _, w in pairs(wheels.wheels) do
    if w.brakeCoreTemperature then
      local cool = obj:getEnvTemperature() - 273.15
      w.isBrakeMolten, w.padGlazingFactor, w.brakeThermalEfficiency, w.brakeSurfaceTemperature, w.brakeCoreTemperature = false, 0, 1, cool, cool
      damageTracker.setDamage('wheels', 'brake' .. w.name, false)
      damageTracker.setDamage('wheels', 'brakeOverHeat' .. w.name, 0)
    end
  end
  straighten('drive')
  powertrain.calculateTreeInertia()
  return true
end

-- whether something of this kind is torn or bent, which only a reset can mend
local function needsReset(kind)
  if kind == 'body' then return true end
  if kind == 'tyres' then
    for _, w in pairs(wheels.wheels) do if M.tyre(w) == 2 or M.tyre(w) == 1 and torn(w) then return true end end
    return false
  end
  local parts = inside(beamstate.getPartDamageData, 'partDamageData')
  if not parts then return true end
  for path, part in pairs(parts) do
    if kinds.of(path) == kind and (part.beamsBroken > 0 or part.beamsDeformed > max(1, part.beamCount or 0) * BENT) then return true end
  end
  if kind == 'drive' then
    for _, w in pairs(wheels.wheels) do if w.isBroken then return true end end
    for _, d in pairs(powertrain.getDevices()) do -- a gearbox set back alone would no longer agree with its shift logic
      if d.isBroken and (d.gearRatios or tostring(d.type):lower():find('gearbox', 1, true) or tostring(d.type):lower():find('clutch', 1, true)) then return true end
    end
    if hurt('gearbox', 'synchroWear') then return true end
  end
  return false
end

---------------------------------------------------------------------------------------------------
-- Through a reset
---------------------------------------------------------------------------------------------------

local X, Y, Z, O = vec3(), vec3(), vec3(), vec3()
local function frame() -- axes of the car from its reference nodes: a dent moves these least
  local r = v.data.refNodes[0]
  O:set(obj:getNodePosition(r.ref))
  Y:set(obj:getNodePosition(r.back)) Y:setSub(O) Y:normalize()
  Z:set(obj:getNodePosition(r.up)) Z:setSub(O)
  local up = Z:dot(Y)
  Z:set(Z.x - Y.x * up, Z.y - Y.y * up, Z.z - Y.z * up) Z:normalize()
  X:setCross(Y, Z)
end
local function seen(cid) -- where a node is, in those axes
  local p = obj:getNodePosition(cid)
  local x, y, z = p.x - O.x, p.y - O.y, p.z - O.z
  return x * X.x + y * X.y + z * X.z, x * Y.x + y * Y.y + z * Y.z, x * Z.x + y * Z.y + z * Z.z
end

-- One table per car and repair, thrown away right after: this runs behind the black screen, not while driving
local function look(kind)
  frame()
  local n = {kind = kind, nodes = {}, length = {}, broken = {}, bent = {}, tyres = {}, engines = {}, devices = {}, flags = {}, fresh = {}, damage = beamstate.damage or 0}
  for _, node in pairs(v.data.nodes) do local x, y, z = seen(node.cid) n.nodes[node.cid] = {x, y, z} end
  for _, b in pairs(v.data.beams) do
    local cid = b.cid
    if obj:beamIsBroken(cid) then n.broken[cid] = true end
    n.length[cid] = obj:getBeamRestLength(cid)
    local much = obj:getBeamDeformation(cid)
    if much and much > 0 then n.bent[cid] = much end
  end
  for _, w in pairs(wheels.wheels) do n.tyres[w.wheelID] = M.tyre(w) == 2 and 2 or w.isTireDeflated and 1 or w.isPunctured and 1 or 0 end
  if kind ~= 'engine' then
    for name, e in pairs(engines()) do
      local s = {torque = e.outputTorqueState, off = e.isDisabled, broken = e.isBroken, sub = {}}
      if e.getPartCondition then
        for _, sub in ipairs({'main', 'radiator', 'turbocharger'}) do
          local ok, value, condition = pcall(e.getPartCondition, e, sub ~= 'main' and sub or nil)
          if ok and condition and value and value < 1 then s.sub[sub] = condition end
        end
      end
      n.engines[name] = s
    end
    for name in pairs(kinds.ENGINE) do n.flags[name] = hurt('engine', name) or nil end
  end
  if kind ~= 'drive' then
    local motors = engines()
    for _, d in pairs(powertrain.getDevices()) do if d.isBroken and not motors[d.name] and d.type ~= 'wheel' then n.devices[#n.devices + 1] = d.name end end
    n.molten = {}
    for _, w in pairs(wheels.wheels) do if w.isBrakeMolten then n.molten[w.wheelID] = true end end
  end
  return n
end

local function putBack(n) -- the car is new now
  frame()
  local kind = n.kind
  local new, now, held = {}, {}, {}      -- new: this node stays as it is. now: where it is. held: it is new because a new wheel hangs on it
  for _, node in pairs(v.data.nodes) do local x, y, z = seen(node.cid) now[node.cid] = {x, y, z} end
  local function kindOf(thing) return thing.wheelID and 'tyres' or kinds.of(thing.partPath) end

  -- wheels: one that came off or is torn is mended with what holds it, by a repair of the tyres or of the drive
  local spots = {}
  for id, how in pairs(n.tyres) do
    local d = v.data.wheels[id]
    if d and (kind == 'tyres' and how > 0 or kind == 'drive' and how == 2) then
      n.fresh[id] = true
      local a = d.node1 and now[d.node1]
      if a and (how == 2 or kind == 'tyres') then spots[#spots + 1] = a end
    end
  end
  for _, node in pairs(v.data.nodes) do
    local k, cid = kindOf(node), node.cid
    local yes = k == kind
    if k == 'tyres' then
      yes = n.fresh[node.wheelID] or kind == 'drive' -- a wheel goes where its axle is
    elseif not yes and k == 'drive' then
      local p = now[cid]
      for _, s in ipairs(spots) do yes = yes or (p[1] - s[1]) ^ 2 + (p[2] - s[2]) ^ 2 + (p[3] - s[3]) ^ 2 < HOLDS * HOLDS end
      held[cid] = yes
    end
    new[cid] = yes or not n.nodes[cid]
  end

  local to = vec3()
  for cid, p in pairs(n.nodes) do
    if not new[cid] then
      to:set(O.x + X.x * p[1] + Y.x * p[2] + Z.x * p[3], O.y + X.y * p[1] + Y.y * p[2] + Z.y * p[3], O.z + X.z * p[1] + Y.z * p[2] + Z.z * p[3])
      obj:setNodePosition(cid, to)
    end
  end
  local function apart(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2) end
  for _, b in pairs(v.data.beams) do
    local cid = b.cid
    local n1, n2, k = new[b.id1], new[b.id2], kindOf(b)
    local mended = k == kind or held[b.id1] or held[b.id2]
    if k == 'tyres' then mended = n.fresh[b.wheelID] end
    if n.broken[cid] and not mended then obj:breakBeam(cid)
    elseif not (n1 and n2) and now[b.id1] and now[b.id2] and not b.wheelID then
      if not n1 and not n2 and not n.broken[cid] then obj:setBeamLength(cid, n.length[cid])
      else -- between something new and something bent: as long as the gap is, so that nothing jumps
        local was = apart(now[b.id1], now[b.id2])
        local is = apart(n1 and now[b.id1] or n.nodes[b.id1], n2 and now[b.id2] or n.nodes[b.id2])
        if was > 0.01 and is < was * 3 then obj:setBeamLength(cid, obj:getBeamRestLength(cid) * is / was) else obj:breakBeam(cid) end
      end
    end
    if n.bent[cid] and not mended then beamstate.onBeamDeformed(cid, n.bent[cid]) end
  end
  obj:commitLoad()

  for id, how in pairs(n.tyres) do
    if not n.fresh[id] and how == 1 then beamstate.deflateTire(id) end
  end
  for name, s in pairs(n.engines) do
    local e = powertrain.getDevice(name)
    if e then
      for sub, condition in pairs(s.sub) do safe('Engine as it was', e.setPartCondition, e, sub ~= 'main' and sub or nil, 0, condition, 1) end
      if s.torque and s.torque < 1 and e.scaleOutputTorque then e:scaleOutputTorque(s.torque) end
      if s.off and e.disable then e:disable() end
      if s.broken and not e.isBroken then powertrain.breakDevice(e) end
    end
  end
  for name, value in pairs(n.flags) do damageTracker.setDamage('engine', name, value) end
  for _, name in ipairs(n.devices) do
    local d = powertrain.getDevice(name)
    if d and not d.isBroken then safe('Shafts as they were', powertrain.breakDevice, d) end
  end
  for _, w in pairs(wheels.wheels) do if n.molten and n.molten[w.wheelID] then w.isBrakeMolten = true end end
  -- the damage number is the measure for the body, and it starts at zero after a reset
  if kind ~= 'body' then
    local flat = 0
    for _, how in pairs(n.tyres) do if how == 1 then flat = flat + 1 end end
    beamstate.addDamage(max(0, n.damage - 1000 * flat))
  end
end

---------------------------------------------------------------------------------------------------

-- kind: 'tyres', 'engine' or 'drive', 'body'. Returns true when it is done, false when the car has to be reset by the game side now
function M.fix(kind)
  note = nil
  if safe('Looking for damage', needsReset, kind) == false then
    local done
    if kind == 'tyres' then
      done = safe('Tyres', function() for _, w in pairs(wheels.wheels) do if M.tyre(w) == 1 then inflate(w) end end return true end)
    elseif kind == 'engine' then done = safe('Engine', newEngine)
    elseif kind == 'drive' then done = safe('Drive', newDrive) end
    if done == true then return true end
  end
  note = safe('Looking at the car', look, kind) or nil
  if note == true then note = nil end
  return false
end

function M.forget() note = nil end -- the reset never came

-- one frame after the reset. Returns true when there was something to put back
function M.after()
  if not note then return false end
  local n = note
  note = nil
  safe('Putting the other damage back', putBack, n)
  return true
end

return M
