-- Tuning garage: the bars. An honest estimate out of the files of the car (torque curve, boost, weight, tyres, brakes), made the way the game's own
-- engine, turbocharger and supercharger count. Plain numbers only, no game calls. facts = what lib/tuningLoad.lua run() gives.

local M = {}

local PSI = 6894.757
local min, max, abs, pi = math.min, math.max, math.abs, math.pi

-- {{'rpm', 'torque'}, {0, 0}, {1000, 90}, ...} or without the header -> function(x) -> y
local function curve(t, col)
  col = col or 2
  local xs, ys = {}, {}
  for _, p in ipairs(type(t) == 'table' and t or {}) do
    if type(p) == 'table' and type(p[1]) == 'number' and type(p[col]) == 'number' then xs[#xs + 1], ys[#ys + 1] = p[1], p[col] end
  end
  if not xs[1] then return nil end
  return function(x)
    if x <= xs[1] then return ys[1] end
    for i = 2, #xs do
      if x <= xs[i] then return ys[i - 1] + (ys[i] - ys[i - 1]) * (x - xs[i - 1]) / max(1e-9, xs[i] - xs[i - 1]) end
    end
    return ys[#ys]
  end, xs[#xs]
end
M.curve = curve

local function most(v) -- a number, or one per gear
  if type(v) == 'number' then return v end
  local m
  for _, x in pairs(type(v) == 'table' and v or {}) do if type(x) == 'number' then m = max(m or x, x) end end
  return m
end

-- W and Nm of one engine, and at which rpm
function M.engine(e)
  local d = e.data
  local base, last = curve(d.torque)
  if not base then return 0, 0, 0 end
  local mult, intake, exhaust = curve(d.torqueModMult), curve(d.torqueModIntake), curve(d.torqueModExhaust)
  local top = min(last, tonumber(d.maxRPM) or last)
  local eff, boost
  if type(e.turbo) == 'table' and e.turbo.engineDef then
    eff = curve(e.turbo.engineDef)
    local psi = 0
    for _, p in ipairs(e.turbo.pressurePSI or {}) do if type(p) == 'table' and type(p[2]) == 'number' then psi = max(psi, p[2]) end end
    local start, limit = most(e.turbo.wastegateStart), most(e.turbo.wastegateLimit)
    if start and start > 0 then psi = min(psi, limit and (start + limit) / 2 or start) end
    boost = psi * PSI
  end
  local blower
  if type(e.blower) == 'table' and tonumber(e.blower.pressurePSIPer1kRPM) then
    local b = e.blower
    local ratio, loss = tonumber(b.gearRatio) or 1, (tonumber(b.crankLossPer1kRPM) or 0) * 0.001
    blower = function(rpm) return 1 + 0.0000087 * b.pressurePSIPer1kRPM * 0.001 * rpm * ratio * 0.85 * PSI - loss * rpm * ratio end
  end
  local power, torque, at = 0, 0, 0
  for rpm = 250, top, 125 do
    local t = base(rpm) * (mult and mult(rpm) or 1) + (intake and intake(rpm) or 0) + (exhaust and exhaust(rpm) or 0)
    if boost and eff then t = t * (1 + 0.0000087 * boost * max(0, eff(rpm))) end
    if blower then t = t * max(0, blower(rpm)) end
    local p = t * rpm * pi / 30
    if p > power then power, at = p, rpm end
    if t > torque then torque = t end
  end
  return power, torque, at
end

local function average(list, key, default)
  local sum, n = 0, 0
  for _, w in ipairs(list) do
    local v = tonumber(w[key]) or default
    if v then sum, n = sum + v, n + 1 end
  end
  return n > 0 and sum / n or default
end

-- how much of the weight on it a tyre holds. The game: the more load, the less of it, down to fullLoadCoef
local function grip(wheels, kg)
  if #wheels == 0 then return 0.8 end
  local load, sum = kg * 9.81 / #wheels, 0
  for _, w in ipairs(wheels) do
    local top, low = tonumber(w.noLoadCoef) or 1.3, tonumber(w.fullLoadCoef) or 0.5
    local g = max(low, top - (tonumber(w.loadSensitivitySlope) or 0.00015) * load) * (tonumber(w.frictionCoef) or 1)
    sum = sum + g
  end
  return sum / #wheels
end

local RACE = {{'race', 1}, {'drag', 0.5}, {'drift', 0.8}, {'rally', 0.7}, {'sport', 0.6}, {'adjust', 0.7}, {'coilover', 0.3}, {'heavy', 0.3}, {'stiff', 0.5}}
local function chassis(active) -- 0 to 1: how much of the suspension is made for going fast. An estimate by the names, and only a small part of the bar
  local sum, n = 0, 0
  for path, name in pairs(active) do
    local id = path:lower()
    if id:find('strut_') or id:find('coilover_') or id:find('spring_') or id:find('shock_') or id:find('swaybar_') or id:find('steering') then
      local best, low = 0, name:lower()
      for _, w in ipairs(RACE) do if low:find(w[1]) then best = max(best, w[2]) end end
      sum, n = sum + best, n + 1
    end
  end
  return n > 0 and sum / n or 0
end

local function clamp(v) return max(0, min(1, v)) end

-- facts -> {power = kW, torque = Nm, kg, top = m/s, time = s from 0 to 100, grip, stop = m from 100 to 0, bars = {speed, accel, handling, brakes, tough}} (bars 0 to 1)
function M.of(facts)
  local s = {power = 0, torque = 0, kg = max(1, facts.kg)}
  for _, e in ipairs(facts.engines) do
    local ok, p, t = pcall(M.engine, e)
    if ok then s.power, s.torque = s.power + p, s.torque + t end
  end
  s.grip = grip(facts.wheels, s.kg)
  local watts = max(1000, s.power) * 0.85 -- what the gearbox leaves
  s.top = (watts / (0.5 * 1.2 * 0.75)) ^ (1 / 3)
  -- 0 to 100 km/h: the tyres hold it back at first, the engine after that
  local v, t = 0, 0
  local driven = 0
  for _ in pairs(facts.wheels) do driven = driven + 1 end
  local hold = s.grip * 9.81 * 0.62
  while v < 27.8 and t < 60 do
    local a = min(hold, watts * 0.8 / (s.kg * max(3, v))) - 0.6 * 1.2 * 0.4 * v * v / s.kg
    v, t = v + max(0.05, a) * 0.05, t + 0.05
  end
  s.time = t
  local torque = 0 -- all brakes together, against what the tyres can hold
  local radius = average(facts.wheels, 'radius', 0.32)
  for _, w in ipairs(facts.wheels) do torque = torque + max(0, tonumber(w.brakeTorque) or 0) end
  local force = torque / radius / s.kg
  local slow = max(2, min(force, s.grip * 9.81 * 0.95))
  s.stop = 27.8 * 27.8 / (2 * slow)
  local soft = chassis(facts.active)
  local cage = 0
  for path, name in pairs(facts.active) do
    local id = path:lower()
    if id:find('rollcage') then cage = 1 elseif (id:find('bumper') or id:find('bullbar') or id:find('stiffening')) and (name:lower():find('heavy') or name:lower():find('bull') or name:lower():find('steel') or name:lower():find('rein')) then cage = max(cage, 0.5) end
  end
  s.bars = {
    speed = clamp((s.top - 30) / 75),
    accel = clamp(1.12 - (s.time - 2) / 14),
    handling = clamp((s.grip - 0.5) / 0.9 * 0.75 + soft * 0.17 + (1500 - s.kg) / 1500 * 0.1),
    brakes = clamp((1.1 - (s.stop - 26) / 48) * 0.7 + min(0.3, force / 9.81 * 0.12)), -- stronger brakes help even where the tyres are the limit: they stay strong when hot
    tough = clamp((s.kg - 600) / 3000 + cage * 0.18),
  }
  return s
end

return M
