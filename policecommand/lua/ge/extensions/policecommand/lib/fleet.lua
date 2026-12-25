-- Which police vehicle comes: all of them ship with the game. Heat decides what is allowed out, the chase decides what is needed.
-- Plain tables only and no game calls, so it can be tested outside BeamNG.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

-- heat: first and last level it is sent at. contact: built to bump and PIT. offroad: 0 to 1. fast: keeps up with fast cars.
-- block: good at standing in the way. ram: heavy enough to hit from the side. slow: only for standing in the way.
-- side: how often it is the one that comes out of a side road, only heavy cars do that. pull, most: how it gets going there, m/s2 and m/s.
-- bar: it has a bull bar, a push bar or a plough in front. Without one it does not ram, it only does PITs.
-- hp, kg: as it leaves the factory (from its info file). weak: an ordinary patrol car that cannot follow a fast one, see M.weak.
-- power: how fast it really is, how well it does off the road and how heavy it is, 0 to 1 each: decides who gives way to whom.
M.KINDS = {
  saloon      = {name = 'patrol saloon',    model = 'midsize',   config = 'police',               heat = {1, 1}, weight = 1, weak = true, hp = 145, kg = 1531, power = {fast = 0.4, offroad = 0.1, heavy = 0.35}},
  oldie       = {name = 'old patrol saloon', model = 'legran',   config = 'police',               heat = {1, 1}, weight = 1, weak = true, hp = 136, kg = 1671, power = {fast = 0.35, offroad = 0.1, heavy = 0.35}},
  cruiser     = {name = 'patrol car',       model = 'sunburst2', config = 'police',               heat = {1, 2}, weight = 4, weak = true, hp = 145, kg = 1401, power = {fast = 0.45, offroad = 0.1, heavy = 0.3}},
  sedan       = {name = 'old patrol car',   model = 'fullsize',  config = 'police',               heat = {1, 3}, weight = 1.5, contact = true, bar = true, weak = true, hp = 223, kg = 1971, power = {fast = 0.4, offroad = 0.15, heavy = 0.45}},
  interceptor = {name = 'interceptor',      model = 'bastion',   config = 'police_v8_awd_A',      heat = {2, 5}, weight = 4, contact = true, bar = true, fast = 0.5, hp = 369, kg = 2186, power = {fast = 0.8, offroad = 0.2, heavy = 0.4}},
  suv         = {name = 'patrol SUV',       model = 'roamer',    config = 'police',               heat = {2, 4}, weight = 1.2, contact = true, offroad = 0.4, ram = 0.5, bar = true, side = 1.5, pull = 5.5, hp = 264, kg = 2456, power = {fast = 0.5, offroad = 0.5, heavy = 0.6}},
  highway     = {name = 'highway pursuit car', model = 'etkc',   config = 'kc6x_340_police_highway_A', heat = {3, 5}, weight = 3.5, contact = true, fast = 0.9, hp = 346, kg = 1601, power = {fast = 0.95, offroad = 0.1, heavy = 0.35}},
  super       = {name = 'pursuit supercar', model = 'scintilla', config = 'gts_polizia',         heat = {4, 5}, weight = 3, contact = true, fast = 1.3, hp = 661, kg = 1531, power = {fast = 1, offroad = 0, heavy = 0.32}},
  fast        = {name = 'fast interceptor', model = 'sunburst2', config = 'interceptor',          heat = {3, 5}, weight = 1.5, contact = true, fast = 1, hp = 276, kg = 1481, power = {fast = 1, offroad = 0.05, heavy = 0.3}},
  heavy       = {name = 'heavy SUV',        model = 'roamer',    config = 'sheriff',              heat = {3, 5}, weight = 1, contact = true, offroad = 0.5, ram = 1, bar = true, side = 3, pull = 5.5, block = 0.4, hp = 223, kg = 2486, power = {fast = 0.5, offroad = 0.6, heavy = 0.7}},
  van         = {name = 'police van',       model = 'van',       config = 'police',               heat = {3, 5}, weight = 0.5, contact = true, block = 1, ram = 0.7, bar = true, side = 1.5, pull = 4.5, most = 15, slow = true, length = 5.8, hp = 223, kg = 2701, power = {fast = 0.2, offroad = 0.1, heavy = 0.75}},
  ranger      = {name = 'ranger pickup',    model = 'pickup',    config = 'd10_4wd_parkranger',   heat = {1, 5}, weight = 0.3, contact = true, offroad = 0.8, ram = 1, bar = true, side = 2, pull = 5, length = 5.6, hp = 223, kg = 2426, power = {fast = 0.35, offroad = 0.8, heavy = 0.7}},
  climber     = {name = 'off-road 4x4',     model = 'hopper',    config = 'sheriff',              heat = {1, 5}, weight = 0.1, bar = true, offroad = 1, hp = 164, kg = 1676, power = {fast = 0.25, offroad = 1, heavy = 0.5}},
  armored     = {name = 'armoured truck',   model = 'md_series', config = 'md_60_armored_police', heat = {5, 5}, weight = 0.05, contact = true, block = 2, ram = 1.5, bar = true, side = 2, pull = 3.5, most = 12.5, slow = true, length = 7.5, hp = 356, kg = 8106, power = {fast = 0.05, offroad = 0.15, heavy = 1}},
  bulldog     = {name = 'armoured 4x4',     model = 'starlander', config = 'wagon_hardtop_armor_police', heat = {4, 5}, weight = 0, contact = true, block = 0.5, ram = 1.3, bar = true, side = 3, pull = 4.5, most = 14.5, slow = true, length = 5.2, hp = 292, kg = 3525, power = {fast = 0.2, offroad = 0.6, heavy = 0.9}},
  unmarked    = {name = 'unmarked interceptor', model = 'bastion', config = 'police_unmarked_v8_awd_A', heat = {2, 5}, weight = 1, contact = true, bar = true, fast = 0.5, hp = 369, kg = 2116, power = {fast = 0.8, offroad = 0.2, heavy = 0.4}},
  muscle      = {name = 'pursuit muscle car', model = 'bluebuck', config = 'interceptor',         heat = {3, 5}, weight = 0.6, contact = true, fast = 0.6, length = 5.5, hp = 353, kg = 1801, power = {fast = 0.75, offroad = 0.05, heavy = 0.35}},
  coupe       = {name = 'pursuit sports car', model = 'bolide',  config = 'polizia',              heat = {3, 5}, weight = 1, contact = true, fast = 0.9, hp = 263, kg = 1381, power = {fast = 0.95, offroad = 0, heavy = 0.28}},
  -- Built for this mod, see policecommand/vehicles and dev_tests/cars/make_cars.py
  custom      = {name = 'custom interceptor', model = 'bastion', config = 'bfs_pursuit_custom',   heat = {4, 5}, weight = 2, contact = true, bar = true, fast = 1.1, hp = 715, kg = 2230, power = {fast = 1, offroad = 0.15, heavy = 0.42}},
  widebody    = {name = 'widebody interceptor', model = 'sunburst2', config = 'bfs_pursuit_custom', heat = {4, 5}, weight = 2, contact = true, fast = 1.2, hp = 600, kg = 1480, power = {fast = 1, offroad = 0.05, heavy = 0.3}},
  extcab      = {name = 'extended cab pickup', model = 'pickup', config = 'bfs_police_ext',       heat = {2, 5}, weight = 0.4, contact = true, offroad = 0.8, ram = 1, bar = true, side = 2, pull = 5, length = 5.7, hp = 290, kg = 2460, power = {fast = 0.4, offroad = 0.8, heavy = 0.7}},
  crewcab     = {name = 'crew cab pickup',  model = 'pickup',    config = 'bfs_police_crew',      heat = {3, 5}, weight = 0.6, contact = true, offroad = 0.7, ram = 1.1, bar = true, side = 2.5, pull = 5.5, length = 6, hp = 440, kg = 2640, power = {fast = 0.55, offroad = 0.7, heavy = 0.75}},
  offroader   = {name = 'off-road SUV',     model = 'roamer',    config = 'bfs_police_offroad',   heat = {3, 5}, weight = 0.6, contact = true, offroad = 1, ram = 1, bar = true, side = 2.5, pull = 5.5, block = 0.3, length = 5.3, hp = 440, kg = 2760, power = {fast = 0.55, offroad = 0.95, heavy = 0.75}},
  -- The one that comes head-on at the top heat, see rammer.lua. It does nothing else as long as there is somebody else for it
  ram         = {name = 'heavy ram unit',   model = 'starlander', config = 'slantback_hardtop_police', heat = {5, 5}, weight = 0, only = 'ram', contact = true, offroad = 0.5, ram = 1.3, bar = true, length = 5.1, width = 2.05, hp = 186, kg = 3095, power = {fast = 0.4, offroad = 0.5, heavy = 0.9}},
  plough      = {name = 'ram truck',        model = 'md_series', config = 'md_60_armored_ramplow', heat = {5, 5}, weight = 0, contact = true, ram = 2, bar = true, side = 3, pull = 3.5, most = 12.5, slow = true, length = 8, hp = 565, kg = 10131, power = {fast = 0.05, offroad = 0.15, heavy = 1}},
}

-- The cars that drive about in the traffic every day: weak ones, as they left the factory.
M.PATROL = {'cruiser', 'sedan', 'saloon', 'oldie'}
-- who comes head-on when there is no 'ram': the heaviest one that still gets up to speed
M.HEADON = {'ram', 'offroader', 'crewcab', 'heavy', 'extcab', 'ranger', 'suv', 'bulldog', 'van'}

-- In the city nothing can be made during a chase, and the chase may go up to the top heat: these stand next to the patrol cars, the most
-- important first, because the memory decides how many of them there are. Another mix at every start.
-- ratio: horsepower per tonne of the player's car, nil = not known. Returns a list of count kinds.
M.STRONG = 250 -- hp per tonne: from here on only the fastest ones can follow
local POOLS = {
  top = {'custom', 'widebody', 'super'},
  quick = {'highway', 'fast', 'coupe', 'muscle'},
  solid = {'interceptor', 'unmarked', 'interceptor'},
  rough = {'crewcab', 'offroader', 'extcab', 'ranger'},
  heavy = {'heavy', 'crewcab', 'offroader'},
  block = {'van', 'suv', 'bulldog'},
}
local CREWS = { -- the first six come whatever the memory says: always one for the dirt, a heavy one and the ram unit
  strong = {'super', 'top', 'ram', 'rough', 'top', 'heavy', 'quick', 'solid', 'quick', 'top', 'solid', 'rough', 'quick', 'block', 'solid', 'top'},
  normal = {'solid', 'quick', 'ram', 'rough', 'quick', 'heavy', 'top', 'solid', 'rough', 'quick', 'super', 'solid', 'top', 'block', 'quick', 'solid'},
}
function M.crew(count, ratio, missing, random)
  random = random or math.random
  local plan = CREWS[(ratio or 0) > M.STRONG and 'strong' or 'normal']
  local list, have = {}, {}
  for i = 1, count do
    local want = plan[(i - 1) % #plan + 1]
    local best, least
    for _, id in ipairs(POOLS[want] or {want}) do -- the one there are fewest of, and by chance among those
      local n = (have[id] or 0) + random() * 0.9
      if not (missing and missing[id]) and (not best or n < least) then best, least = id, n end
    end
    if want == 'solid' and not have.unmarked and not (missing and missing.unmarked) then best = 'unmarked' end -- it also waits beside the road for speeders
    best = best or missing and missing.interceptor and 'cruiser' or 'interceptor'
    list[i], have[best] = best, (have[best] or 0) + 1
  end
  return list
end
M.TIERS = {'patrol cars', 'interceptors', 'highway pursuit', 'special units', 'everything'} -- what comes at each tier, for the display and the log

-- A pursuit car is no car off the shelf. What it gets depends on the heat and on what the suspect drives:
-- ratio: horsepower per tonne it should have. most: its engine is never multiplied with more than this. press: g of extra weight on
-- the wheels at speed. boost: m/s2 for a few seconds when it has to catch up.
-- suspect: horsepower per tonne of the suspect's car, or nil. tough: 1 normal, 2 hard, 3 ruthless.
local MATCH = {1, 1.15, 1.35, 1.55, 1.7}       -- times what the suspect has
local EASY, CAP = 250, 600                -- above EASY hp per tonne less and less on top: nobody can use it all, and it would only be a rocket in town
local FLOOR = {140, 180, 220, 280, 330}      -- hp per tonne, however slow the suspect's car is
local PRESS, BOOST = {0.05, 0.14, 0.22, 0.32, 0.42}, {1, 2, 3, 4, 5}
local TOUGH = {{0.8, 0.5, 0.5}, {1, 1, 1}, {1.25, 1.3, 1.4}} -- power, press, boost
function M.tune(id, level, suspect, tough)
  local k, t = M.KINDS[id] or {}, TOUGH[tough or 2]
  level = math.max(1, math.min(5, level or 3))
  if level == 1 and M.plain then return 0, 1, 0, 0 end -- ordinary patrol cars, nothing done to them
  local has = math.min(suspect or 0, CAP)
  local more = 1 + (MATCH[level] - 1) * math.min(1, EASY / math.max(1, has))
  local ratio = math.max(FLOOR[level], more * has) * t[1]
  local truck = k.slow and k.side -- one that has to come out of a side road in time
  -- a pursuit car may get more than the others: with 2.8 an interceptor stayed below a car of 700 hp
  local most = level == 1 and 1.5 or k.slow and not truck and 1.6 or (k.fast or 0) >= 0.5 and 3.6 or 2.8
  if k.only then most, ratio = 3.4, math.max(ratio, 300) end -- three tonnes: it needs the engine of a truck to be fast
  return ratio * (k.slow and 0.6 or 1), most, PRESS[level] * t[2], truck and BOOST[level] * 0.8 or k.slow and 0 or BOOST[level] * t[3]
end

-- What it really has after that, in hp per tonne, and what it should have: the engine is never multiplied with more than 'most'
function M.strength(id, level, suspect, tough)
  local k, ratio, most = M.KINDS[id], M.tune(id, level, suspect, tough)
  local own = k.hp / k.kg * 1000
  return math.max(own, math.min(ratio, own * most)), math.max(own, ratio)
end

-- need: role = nil, 'block', 'side' or 'ahead' (waits up the road, so it has to be quick); offRoad = the suspect has been off the road for a while; speed = its usual speed in m/s;
-- ratio = hp per tonne of its car, if known
-- have: {[kind] = how many are out already}. missing: {[kind] = true} for cars this game does not have
function M.weight(id, level, need, have, missing)
  local k = M.KINDS[id]
  local strong = (need.ratio or 0) > M.STRONG and (k.fast or 0) >= 1 -- against a strong car the fastest ones come a step earlier, and more often
  if missing and missing[id] or level < k.heat[1] - (strong and 1 or 0) or level > k.heat[2] then return 0 end
  local w = k.weight * (strong and 2 or 1)
  if k.only then return need.role == k.only and 1 or 0 end
  if need.role == 'side' then return (k.side or 0) / (1 + 0.7 * (have and have[id] or 0)) end
  if need.role == 'block' then w = 0.3 + 4 * (k.block or 0)
  elseif need.role == 'chaser' then w = (k.fast or 0) >= 0.5 and not k.slow and w * (0.5 + k.fast) or 0
  end
  if k.slow and need.role ~= 'block' then return 0 end
  if need.role == 'ahead' then w = k.power.heavy >= 0.7 and 0 or w * (0.1 + 2 * k.power.fast) end
  if need.offRoad then w = (k.offroad or 0) >= 0.4 and (w + 1) * (1 + 5 * k.offroad) or w * 0.1 end
  if (need.speed or 0) > 38 and not need.offRoad and need.role ~= 'block' then w = w * (0.3 + 3 * (k.fast or 0)) end
  return w / (1 + 0.7 * (have and have[id] or 0))
end

function M.choose(level, need, have, missing, random)
  local ids, sum, total = {}, {}, 0
  for id in pairs(M.KINDS) do ids[#ids + 1] = id end
  table.sort(ids)
  for i, id in ipairs(ids) do
    total = total + M.weight(id, level, need, have, missing)
    sum[i] = total
  end
  if total <= 0 then return missing and missing.interceptor and 'cruiser' or 'interceptor' end
  local pick = (random or math.random)() * total
  for i, id in ipairs(ids) do if pick < sum[i] then return id end end
  return ids[#ids]
end

-- Nothing of what the heat asks for is there: the nearest thing to it. have: {[kind] = how many can be sent}
-- Returns nil if none of them can do the job.
function M.nearest(level, need, have)
  local best, bestScore
  for id, k in pairs(M.KINDS) do
    if (have[id] or 0) > 0 then
      local p, role = k.power, need.role
      local score = -0.5 * math.max(0, k.heat[1] - level, level - k.heat[2])
      if role == 'block' then score = score + 1.5 * p.heavy
      elseif role == 'side' then score = score + p.heavy
      else score = score + 1.5 * p.fast end
      if need.offRoad then score = score + 2 * p.offroad end
      if k.only then score = score - 2 end -- somebody else first
      local able = role == 'block' or role == 'side' and k.side and level >= k.heat[1] or role ~= 'side' and not k.slow and (role ~= 'ahead' or p.heavy < 0.7) and (role ~= 'chaser' or (k.fast or 0) >= 0.5)
      if able and (not best or score > bestScore or score == bestScore and id < best) then best, bestScore = id, score end
    end
  end
  return best
end

-- What to have ready in the garage: a list of kinds, the ones needed first in front.
-- Cars that are still good at the levels above count for more, because nothing new comes during a chase.
local WISHES = { -- up = levels above the start
  {up = 0}, {up = 0}, {up = 0, role = 'side'}, {up = 1}, {up = 1, role = 'block'}, {up = 0}, {up = 2, speed = 45}, {up = 2, role = 'side'}, {up = 2},
  {up = 1, offRoad = true}, {up = 3, role = 'block'}, {up = 1}, {up = 3, speed = 45},
}
function M.garage(level, count, missing)
  local ids, list, have = {}, {}, {}
  for id in pairs(M.KINDS) do ids[#ids + 1] = id end
  table.sort(ids)
  for i = 1, count do
    local wish = WISHES[(i - 1) % #WISHES + 1]
    local at, best, bestWeight = math.min(5, level + wish.up), nil, 0
    for _, id in ipairs(ids) do
      local heat = M.KINDS[id].heat
      local good = (math.min(5, heat[2]) - math.max(level, heat[1]) + 1) / (6 - level) -- share of the levels to come
      local w = M.weight(id, at, wish, have, missing) * (0.3 + 0.7 * good)
      if w > bestWeight then best, bestWeight = id, w end
    end
    best = best or 'interceptor'
    list[i], have[best] = best, (have[best] or 0) + 1
  end
  return list
end

-- An ordinary patrol car: from heat 5 on (points, not tiers) it only comes when there is nobody better, see dispatch.lua
M.WEAK_UNTIL = 4
function M.weak(id, heat) return heat > M.WEAK_UNTIL and M.KINDS[id] ~= nil and M.KINDS[id].weak or false end

-- is this car no longer what the police would send now?
function M.outdated(id, level) return level > M.KINDS[id].heat[2] end

return M
