-- The tuning garage of Beam for Speed. The car stands in view, the player walks through its parts, and every part is on the car at once.
--
-- How that works. The game can only put another part on a car by making the whole car anew, 1 to 3 s of standing still. But it can show and hide
-- the meshes of a car at any time. So the car is made anew ONCE behind a black screen on the way in, and while the game does that, we hand it the
-- meshes of the other parts too (onJbeamLoadingPhase2): the other bumpers, hoods, spoilers, wheels... all sit on the car, invisible. From then on,
-- looking at a part means hiding some meshes and showing others. Nothing else of the car changes. On the way out the car is made anew once more,
-- with exactly the parts that are paid for, and nothing of us stays in it.
-- Paint is live anyway, the sliders for height, camber and toe are live through the beams of the suspension. Vinyls, and parts that did not fit into
-- the load, need one more reload behind the black screen.
--
-- The rules are in lib/tuningRules.lua, reading of the parts in lib/tuningLoad.lua, the bars in lib/tuningStats.lua, the camera in lib/tuningCamera.lua,
-- the screen in ui/modules/apps/BeamForSpeedGarage/garage.js. This file must be loaded as the extension beamforspeed_tuning, the game calls its hooks.
--
-- beamforspeed_tuning.setup(o), all optional but the first three:
--   o.money() -> dollars   o.pay(amount, what) -> true when paid   o.say(text, tone)
--   o.repair() -> what a full repair costs now, 0 when the car is whole   o.fuel() -> 0 to 1   o.owned() -> a table that is saved with the money
--   o.done(id) the player is out again, the car is new inside: loading the helper into the car, saving it

local M = {}

local load = require('/lua/ge/extensions/beamforspeed/lib/tuningLoad')
local rules = require('/lua/ge/extensions/beamforspeed/lib/tuningRules')
local stats = require('/lua/ge/extensions/beamforspeed/lib/tuningStats')
local camera = require('/lua/ge/extensions/beamforspeed/lib/tuningCamera')

local logTag = 'beamforspeed_tuning'
local ROUTE = 'beamforspeed-garage'
local GROUP = 'beamforspeed_garage'
local MARK = 'beamforspeedGarage'
local BLACK = 0.35              -- s until the screen is black
local SLICE = 0.014             -- s of reading per frame behind the black screen
local MOST = 420                -- meshes that come along in one load
local WINDOW, WIDE = 16, 44     -- how many wheels come along, and how many when the player is at the wheels
local REST = 0.6                -- s on a part that did not come along until it is fetched
local THINK = 0.12              -- s on a part until the bars are worked out
local LATE = {any = 15, screen = 5, again = 2, back = 0.3, answer = 1.5} -- s until a step counts as failed, until the screen is asked for again, and what a screen has to answer
local GUARD = 'beamforspeedGarage'

local clock = os.clockhp or os.clock
local since = 0                 -- when this frame's share of the reading began
local o = {}
local S                         -- everything about the visit, nil while the garage is closed
local told = {}
local cache                     -- names and values of parts, kept between visits to the same kind of car

local function warn(what, err)
  if told[what] then return end
  told[what] = true
  log('E', logTag, what .. ': ' .. tostring(err))
end
local function try(what, fn, ...)
  local ok, a, b = pcall(fn, ...)
  if not ok then warn(what, a) return nil end
  return a == nil and true or a, b
end
local function ask(name, default, ...)
  if type(o[name]) ~= 'function' then return default end
  local ok, v = pcall(o[name], ...)
  if not ok then warn('o.' .. name, v) return default end
  if v == nil then return default end
  return v
end
local function breathe() if clock() - since > 0.005 then coroutine.yield() end end -- for reading while the player looks on
local function vehicle() return S and getObjectByID(S.id) end
local function command(text) local veh = vehicle() if veh then veh:queueLuaCommand(text) end end
local function send(kind, data) data.kind = kind guihooks.trigger('BeamForSpeedGarage', data) end
local function sound(event) pcall(function() Engine.Audio.playOnce('AudioGui', event) end) end
local function drill() pcall(function() local file = '/art/sound/beamforspeed/part.ogg' if FS:fileExists(file) then Engine.Audio.intercomPlayPacenote({filename = file}) end end) end -- a part goes on

local function game()
  return {slots = require('jbeam/slotSystem'), variables = require('jbeam/variables'), tables = require('jbeam/tableSchema'), io = require('jbeam/io')}
end

---------------------------------------------------------------------------------------------------
-- What the screen is told
---------------------------------------------------------------------------------------------------

local function now(path) -- the part in a slot of the car as it is chosen
  if S.basket.want[path] then return S.basket.want[path] end
  local node = load.node(S.facts and S.facts.tree or S.paid.tree, path)
  return node and node.chosenPartName or ''
end
local function paidPart(path)
  local node = load.node(S.paid.tree, path)
  return node and node.chosenPartName or ''
end
local function about(part) return cache.about and cache.about[part] end
local function categoryOf(path) return S.categoryOf[path] end
local function bill()
  return rules.bill(S.basket, function(part, path)
    local a = about(part)
    return {name = a and a.name, value = a and a.value, category = categoryOf(path)}
  end)
end

local function sendState()
  local changed = {}
  for path in pairs(S.basket.want) do local c = categoryOf(path) if c then changed[c] = true end end
  if S.basket.paint then changed.paint = true end
  if next(S.basket.vars) then changed.setup = true end
  local cats = {}
  local has = {paint = true, setup = S.sliders and S.sliders[1] ~= nil or nil}
  for _, item in ipairs(S.items or {}) do has[item.category] = true end
  for _, c in ipairs(rules.CATEGORIES) do if has[c.id] then cats[#cats + 1] = {id = c.id, name = c.name, group = c.group, changed = changed[c.id] or false} end end
  S.bill = bill()
  send('state', {phase = S.phase, black = S.black, word = S.word, load = S.progress, money = math.floor(ask('money', 0)), free = ask('free', false) or nil, unit = ask('free', false) and 'points' or nil, cats = cats, cat = S.cat, bill = S.bill, ask = S.ask or false,
    undo = #S.basket.history > 0, car = S.name, stats = S.stats and {now = S.stats.paid, new = S.stats.new} or false})
end

local function sendList()
  local out = {cat = S.cat, items = {}}
  for i, item in ipairs(S.items or {}) do
    if item.category == S.cat then
      local options = {}
      for j, opt in ipairs(item.options) do
        local price, own = rules.cost(opt, S.basket.owned)
        options[j] = {name = opt.name, price = price, own = own, inch = opt.inch}
      end
      out.items[#out.items + 1] = {n = i, name = item.name, options = options, chosen = rules.chosen(item, now) or 0, fitted = rules.chosen(item, paidPart) or 0}
    end
  end
  if S.cat == 'setup' then
    out.sliders = {}
    for i, s in ipairs(S.sliders or {}) do
      local v = S.basket.vars[s.name] or s.value
      out.sliders[i] = {name = s.name, title = s.title, group = s.group, unit = s.unit, digits = s.digits, from = s.from, to = s.to, step = s.step, value = rules.shown(s, v), was = rules.shown(s, s.value)}
    end
  elseif S.cat == 'paint' then out.paint = S.basket.paint or S.paid.paint or false end
  send('list', out)
end

---------------------------------------------------------------------------------------------------
-- The car: what is shown
---------------------------------------------------------------------------------------------------

local function wanted() -- the basket and the part the player is looking at
  if not S.hover then return S.basket.want end
  local want = {}
  for path, part in pairs(S.basket.want) do want[path] = part end
  for path, part in pairs(S.hover.parts) do
    for inside in pairs(want) do if inside ~= path and load.starts(inside, path) then want[inside] = nil end end
    want[path] = part
  end
  return want
end

local QUIET = {engine = true, turbo = true, gearbox = true, nitrous = true}

-- 'live' = it is to be seen, 'none' = there is nothing to be seen, 'later' = seen when the car is made anew, 'load' = it did not come along yet
local function look()
  local veh = vehicle()
  if not veh or not S.extra then return 'none' end
  local diff = load.diff(S.loaded, S.paid.tree, wanted())
  local show, missing = load.visible(S.base, S.extra, diff, S.show)
  local function counts(path) -- the question is about the part he looks at, not about all the others in the basket
    if not S.hover then return true end
    for at in pairs(S.hover.parts) do if load.starts(path, at) then return true end end
    return false
  end
  local state, any, changed = 'live', false, false
  for path, part in pairs(diff) do
    if counts(path) then
      changed = true
      any = any or part == '' or (S.counts[path .. '|' .. part] or 0) > 0
    end
  end
  if changed and not any then state = 'none' end
  for _, path in ipairs(missing) do
    local key = path .. '|' .. diff[path]
    if counts(path) and state ~= 'load' then
      local info, category = S.infos[key], categoryOf(path)
      if info and info.meshes == 0 then if info.props then state = 'later' end
      elseif not info and QUIET[category] then -- nothing one could see from outside
      else state = S.tried[key] and 'later' or 'load' end
    end
  end
  for path in pairs(diff) do if counts(path) and categoryOf(path) == 'vinyl' then state = 'later' end end
  if missing[1] then -- what we cannot show does not leave a hole: the old part stays
    for _, path in ipairs(missing) do diff[path] = nil end
    show = load.visible(S.base, S.extra, diff, S.show)
  end
  for mesh, yes in pairs(show) do
    local alpha = yes and 1 or 0
    if yes and S.open and S.open[mesh] then alpha = 0.12 end -- the hood, while the engine is looked at
    if S.shown[mesh] ~= alpha then
      S.shown[mesh] = alpha
      veh:setMeshAlpha(alpha, mesh, false)
    end
  end
  return state
end

local function openHood(yes)
  S.open = nil
  if yes then
    S.open = {}
    for path, category in pairs(S.categoryOf) do
      if category == 'hood' then
        for _, b in ipairs(S.base) do if load.starts(b.path, path) then S.open[b.mesh] = true end end
        for _, e in ipairs(S.extra or {}) do if e.path == path then for _, m in ipairs(e.meshes) do S.open[m.mesh] = true end end end
      end
    end
  end
end

local function gamePaint(paint)
  return createVehiclePaint({x = paint[1], y = paint[2], z = paint[3], w = 1}, {metallic = paint.metallic or 0.6, roughness = paint.roughness or 0.35, clearcoat = 1, clearcoatRoughness = 0.03})
end
local function paintCar(paint) -- only on the screen: what is saved about the car stays as it is
  if paint then core_vehicle_manager.liveUpdateVehicleColors(S.id, vehicle(), 1, gamePaint(paint)) end
end

local function setup(vars) -- into a table with everything, for the loader
  local all = {}
  for k, v in pairs(S.paid.vars) do all[k] = v end
  for k, v in pairs(vars or S.basket.vars) do all[k] = v end
  return all
end

local function stance() -- the sliders, on the car that stands there. Runs in a coroutine, some ms per frame
  local names = {}
  for name in pairs(S.basket.vars) do names[name] = true end
  for name in pairs(S.bent) do names[name] = true end
  if not next(names) then return end
  local cfg = {partsTree = S.loaded, mainPartName = S.paid.main, vars = S.loadedVars}
  local list = {}
  for name in pairs(names) do list[#list + 1] = name end
  table.sort(list)
  local key = table.concat(list, ' ')
  if not S.beamsAs or S.beamsAs.key ~= key then S.beamsAs = {key = key, facts = assert(load.run(S.game, S.io, cfg, breathe, names))} end
  cfg.vars = setup()
  local bent = {}
  for name in pairs(S.basket.vars) do bent[name] = true end
  local after = assert(load.run(S.game, S.io, cfg, breathe, names))
  local vd = core_vehicle_manager.getVehicleData(S.id)
  local text = {}
  list = load.stance(S.beamsAs.facts, after, vd.vdata)
  local seen = {}
  for _, e in ipairs(list) do seen[e[1]] = true text[#text + 1] = string.format('{%d,%.5f}', e[1], e[2]) end
  if S.beamsBefore then for cid, ratio in pairs(S.beamsBefore) do if not seen[cid] then text[#text + 1] = string.format('{%d,%.5f}', cid, ratio) end end end
  S.beamsBefore = S.beamsBefore or {}
  for i = 1, #list do -- what they were, for going back
    local beam = vd.vdata.beams[list[i][1]]
    if S.beamsBefore[list[i][1]] == nil and beam then
      local a, b = vd.vdata.nodes[beam.id1].pos, vd.vdata.nodes[beam.id2].pos
      local long = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2)
      S.beamsBefore[list[i][1]] = type(beam.precompressionRange) == 'number' and math.max(0, (long + beam.precompressionRange) / (long + 1e-30)) or tonumber(beam.beamPrecompression) or 1
    end
  end
  S.bent = bent
  if text[1] then command('for _,b in ipairs({' .. table.concat(text, ',') .. '}) do obj:setPrecompressionRatio(b[1],b[2]) end') end
end

---------------------------------------------------------------------------------------------------
-- Reading the parts, and making the car anew. All of this runs in a coroutine behind the black screen
---------------------------------------------------------------------------------------------------

local pause = coroutine.yield

local function config(want, vars)
  local c = {}
  for k, v in pairs(S.paid.rest) do c[k] = v end
  c.partsTree, c.vars, c.paints, c.mainPartName = load.with(S.paid.tree, want), setup(vars), S.paid.paints, S.paid.main
  return c
end

local function readItems(facts)
  S.facts = facts
  local slots = load.slots(S.game, S.io, facts.tree, cache)
  S.items = rules.items(slots)
  S.sliders = rules.sliders(facts.vars)
  for _, s in ipairs(S.sliders) do if S.paid.vars[s.name] then s.value = S.paid.vars[s.name] end end
  S.categoryOf = {}
  for _, slot in ipairs(slots) do S.categoryOf[slot.path] = rules.category(slot.id, slot.words) end
end

local ORDER = {'bumpers', 'hood', 'spoiler', 'body', 'lights', 'wheels', 'details', 'tyres', 'brakes', 'exhaust', 'turbo', 'suspension', 'engine', 'weight', 'nitrous', 'gearbox'}

-- which parts to take along: {{path, options, rank}}
local function plan(focus)
  local bySlot, list = {}, {}
  local rank = {}
  for i, id in ipairs(ORDER) do rank[id] = id == focus and 0 or i end
  for _, item in ipairs(S.items) do
    if rank[item.category] then
      local from, to = 1, #item.options
      if item.category == 'wheels' and to > 30 then
        local n = item.category == focus and WIDE or WINDOW
        if #item.slots == 1 then n = math.floor(n / 3) end
        local at = S.hover and S.hover.item == item.id and S.hover.option or rules.chosen(item, now) or 1
        from = math.max(1, math.min(at - math.floor(n / 2), to - n + 1))
        to = math.min(to, from + n - 1)
      end
      for i = from, to do
        for path, part in pairs(item.options[i].parts) do
          local s = bySlot[path]
          if not s then
            s = {path = path, options = {}, seen = {}, rank = rank[item.category]}
            bySlot[path] = s
            list[#list + 1] = s
          end
          if part ~= '' and part ~= now(path) and not s.seen[part] then
            s.seen[part] = true
            s.options[#s.options + 1] = part
          end
        end
      end
    end
  end
  table.sort(list, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.path < b.path end)
  return list
end

local function survey(focus)
  local want = S.basket.want
  local cfg = config(want)
  local facts, err = load.run(S.game, S.io, cfg, pause)
  if not facts then error('cannot read the car: ' .. tostring(err)) end
  readItems(facts)
  pause()
  local slots = plan(focus)
  local runs = load.schedule(slots)
  local found = {}
  for i, run in ipairs(runs) do
    S.progress = 0.05 + 0.6 * i / #runs
    local ok, seen = pcall(load.run, S.game, S.io, {partsTree = load.pruned(facts.tree, run), vars = cfg.vars, mainPartName = cfg.mainPartName}, pause)
    if ok and seen then
      for path, part in pairs(run) do
        local info = load.about(seen, path, part)
        S.infos[path .. '|' .. part] = {meshes = #info.meshes, props = info.props, kg = info.kg}
        found[path .. '|' .. part] = info
      end
    else warn('Reading a part', seen) end
    pause()
  end
  local list, meshes = {}, 0
  local function take(key)
    local info = found[key]
    if info and not (#info.meshes == 0 and info.props) and meshes + #info.meshes <= MOST then
      meshes = meshes + #info.meshes
      list[#list + 1] = info
      found[key] = nil
    end
  end
  for path, part in pairs(S.hover and S.hover.parts or {}) do take(path .. '|' .. part) end -- what the player looks at right now must be there
  for _, s in ipairs(slots) do for _, part in ipairs(s.options) do take(s.path .. '|' .. part) end end
  log('I', logTag, string.format('%d parts with %d meshes come along, read in %d runs', #list, meshes, #runs))
  return list
end

local function wait(what, done)
  local left = LATE.any
  while not done() do
    left = left - pause('wait')
    if left <= 0 then error(what .. ' took too long') end
  end
end

local function respawn(cfg, extra)
  local veh = vehicle()
  if not veh then error('the car is gone') end
  S.plan, S.made, S.spawned = extra, nil, false
  if extra then core_vehicle_manager.queueAdditionalVehicleData({[MARK] = true, spawnWithEngineRunning = false}, S.id) end
  S.extra, S.base = nil, nil
  veh:respawn(serialize(cfg))
  wait('Making the car', function() return S.spawned end)
  S.plan = nil
  core_vehicle_manager.queueAdditionalVehicleData(nil, nil)
  local vd = core_vehicle_manager.getVehicleData(S.id)
  if not vd or not vd.config or not vd.config.partsTree or not vd.vdata then error('the car did not come back') end
  S.io, S.loaded, S.loadedVars, S.shown, S.bent, S.beamsBefore, S.beamsAs, S.bend = vd.ioCtx, vd.config.partsTree, cfg.vars, {}, {}, nil, nil, nil
  return vd
end

local function sort(vd) -- which mesh belongs to what
  local flex = vd.vdata.flexbodies or {}
  local ours = {}
  S.base, S.extra, S.counts = {}, {}, {}
  for _, e in ipairs(S.made or {}) do
    local entry = {path = e.path, part = e.part, meshes = {}}
    for _, cid in ipairs(e.cids) do
      local row = flex[cid]
      ours[cid] = true
      if row and row.mesh and row.meshLoaded ~= false then entry.meshes[#entry.meshes + 1] = {mesh = row.mesh, path = row.partPath or e.path} end
    end
    S.counts[e.path .. '|' .. e.part] = #entry.meshes
    if e.wanted == 0 or entry.meshes[1] then S.extra[#S.extra + 1] = entry end
  end
  for key, row in pairs(flex) do
    if type(row) == 'table' and row.mesh and not ours[key] then S.base[#S.base + 1] = {path = row.partPath or '/', mesh = row.mesh} end
  end
  for _, row in pairs(vd.vdata.props or {}) do
    if type(row) == 'table' and row.mesh and row.mesh ~= 'SPOTLIGHT' and row.mesh ~= 'POINTLIGHT' then S.base[#S.base + 1] = {path = row.partPath or '/', mesh = row.mesh} end
  end
end

local function hold() command('controller.setFreeze(1) input.event("parkingbrake",1,1)') end
local function fuel() -- a new car has a full tank. The helper in the car takes a jump like this for what it is
  command(string.format('for _,s in pairs(energyStorage.getStorages() or {}) do if s.energyType~="air" and s.energyType~="n2o" and s.energyCapacity and s.storedEnergy then s.storedEnergy=s.energyCapacity*%.4f end end', S.fuel))
end

local function measure() -- where the car stands and how big it is, for the camera
  local veh = vehicle()
  if not veh then return end
  local f, u = veh:getDirectionVector(), veh:getDirectionVectorUp()
  local c = veh:getSpawnWorldOOBB():getCenter()
  local lx, ly, lz = u.y * f.z - u.z * f.y, u.z * f.x - u.x * f.z, u.x * f.y - u.y * f.x -- up x forwards = to the left
  local n = math.max(1e-6, math.sqrt(lx * lx + ly * ly + lz * lz))
  local h = veh:getInitialHeight()
  local b = S.box or {}
  b.fx, b.fy, b.fz, b.ux, b.uy, b.uz, b.lx, b.ly, b.lz = f.x, f.y, f.z, u.x, u.y, u.z, lx / n, ly / n, lz / n
  b.length, b.width, b.height = veh:getInitialLength(), veh:getInitialWidth(), h
  b.x, b.y, b.z = c.x - u.x * h / 2, c.y - u.y * h / 2, c.z - u.z * h / 2
  S.box = b
end

local function storePaid() -- so that whoever saves the car now saves what is paid for, not what is only tried on
  local veh = vehicle()
  if veh then veh:setField('partConfig', '', serialize(config({}, {}))) end
end

-- the car with everything the player may look at next
local function showroom(focus)
  local list = survey(focus)
  S.progress = 0.7
  sendState()
  pause('wait')
  local vd = respawn(config(S.basket.want), list)
  try('Sorting the meshes', sort, vd)
  if not S.base then error('no meshes') end
  if S.basket.paint then paintCar(S.basket.paint) end
  storePaid()
  hold()
  openHood(S.cat and rules.CATEGORY[S.cat].look == 'engine')
  if S.hover then for path, part in pairs(S.hover.parts) do S.tried[path .. '|' .. part] = true end end -- once is enough
  look()
  S.progress = 0.9
  for _ = 1, 12 do pause('wait') end -- the car settles on its springs
  measure()
  local facts = load.run(S.game, S.io, config(S.basket.want), pause)
  if facts then
    readItems(facts)
    S.stats = S.stats or {}
    S.stats.new = stats.of(facts)
    S.stats.paid = S.stats.paid or S.stats.new
  end
end

---------------------------------------------------------------------------------------------------
-- In and out
---------------------------------------------------------------------------------------------------

local BLOCK = {'accelerate', 'brake', 'accelerate_brake', 'steer_left', 'steer_right', 'steering', 'clutch', 'parkingbrake', 'parkingbrake_temporary', 'parkingbrake_toggle', 'shiftUp', 'shiftDown',
  'toggleShifterMode', 'activateStarterMotor', 'toggleTransbrake', 'reset_physics', 'reset_all_physics', 'recover_vehicle', 'recover_vehicle_alt', 'recover_to_last_road', 'dropPlayerAtCamera',
  'dropPlayerAtCameraNoReset', 'loadHome', 'saveHome', 'reload_vehicle', 'reload_all_vehicles', 'vehicle_selector', 'parts_selector', 'vehicledebugMenu', 'switch_next_vehicle', 'switch_previous_vehicle',
  'toggleWalkingMode', 'toggleCamera', 'dropCameraAtPlayer', 'photomode', 'toggleTrackBuilder', 'toggleBigMap', 'toggleTraffic', 'toggleAITraffic', 'switch_camera_next', 'switch_camera_prev', 'camera_1', 'camera_2',
  'camera_3', 'camera_4', 'camera_5', 'camera_6', 'camera_7', 'camera_8', 'camera_9', 'camera_10', 'center_camera', 'look_back', 'nodegrabberAction', 'nodegrabberGrab', 'latchesOpen', 'latchesClose',
  'toggleRadialMenuSandbox', 'toggleRadialMenuPlayerVehicle', 'toggleRadialMenuFavorites', 'toggleRadialMenuMulti', 'gearR', 'gear1', 'gear2', 'gear3', 'gear4', 'gear5', 'gear6', 'gear7', 'gear8', 'gearN',
  'beamforspeed_nitrous', 'beamforspeed_action', 'beamforspeed_window', 'editorToggle'}

local function takeOver()
  try('The keys', function()
    core_input_actionFilter.setGroup(GROUP, BLOCK)
    core_input_actionFilter.addAction(0, GROUP, true)
    S.keys = true
  end)
  try('The camera', function()
    S.wasCamera = core_camera.getActiveCamName(0)
    core_camera.setByName(0, 'free')
    S.free = true
    S.wasFov = core_camera.getFovDeg and core_camera.getFovDeg() or nil
  end)
  try('The screen', function() S.screen = true extensions.ui_router.navigate(ROUTE) end)
end

-- Escape does not come to our page: the game takes it for itself and goes "back", to the road, and the garage lost its screen that way.
-- The router asks a guard before it leaves a page. Ours says no, and hands the key to the page as "one step back".
-- A page that does not answer keeps nobody: then the way is free
local function page() -- where the game's menus are now
  local ok, entry = pcall(function() return extensions.ui_router.getCurrent() end)
  if ok and type(entry) == 'table' and type(entry.resolved) == 'table' then return entry.resolved, entry.resolved.name end
end
local function mayLeave(route, _, context)
  local s = S
  if not s or s.leaving or not s.up then return true end
  local to = tostring(context and context.routeName or route and route.name or '')
  if to ~= 'play' and to ~= 'pause' and to:sub(1, 6) ~= 'pause.' and to ~= 'menu.careerPause' then return true end -- somebody means it: a mission, another map
  if s.asked and s.asked > LATE.answer then return true end
  s.asked = s.asked or 0
  send('key', {name = 'back'})
  return false
end
local function lock()
  local here, name = page()
  if name ~= ROUTE or S.locked == here then return end
  S.locked = here
  try('Keeping the page', function()
    local guards = require('ge/extensions/ui/router/managers/guardManager')
    guards.removeGuard(GUARD)
    guards.addGuard(GUARD, mayLeave)
    here.exitGuards = {GUARD}
  end)
end

-- everything back as it was. Never throws, may be called at any time, and works without the car
local function tidy()
  local s = S
  if not s then return end
  if s.keys then try('The keys', function() core_input_actionFilter.addAction(0, GROUP, false) end) end
  if s.free then
    try('The camera', function()
      if s.wasFov then core_camera.setFOV(0, s.wasFov) end
      core_camera.exitCinematicCamera()
      if s.wasCamera and s.wasCamera ~= 'free' then core_camera.setByName(0, s.wasCamera) end
    end)
  end
  try('The car', function() command('controller.setFreeze(0) input.event("parkingbrake",0,1)') end)
  try('The loader', function() core_vehicle_manager.queueAdditionalVehicleData(nil, nil) end)
  send('close', {})
  s.leaving = true
  if s.locked then try('Letting the page go', function() s.locked.exitGuards = nil require('ge/extensions/ui/router/managers/guardManager').removeGuard(GUARD) end) end
  if s.screen then try('The screen', function() extensions.ui_router.navigate('play') end) end
  local id = s.id
  S = nil
  return id
end

local function finish()
  local id = tidy()
  if id and type(o.done) == 'function' then try('o.done', o.done, id) end
end

-- something went wrong: the car gets the parts it had (or has paid for), and the player is out
local function fail(err)
  if not S then return end
  log('E', logTag, 'The garage stops: ' .. tostring(err))
  if S.failing then return finish() end
  S.failing, S.job, S.think, S.hover, S.plan = true, nil, nil, nil, nil
  local veh = vehicle()
  local ok = veh and S.dirty and pcall(function()
    rules.clear(S.basket)
    core_vehicle_manager.queueAdditionalVehicleData(nil, nil)
    veh:respawn(S.bought and serialize(config({}, {})) or S.first)
    fuel()
  end)
  if veh and S.dirty and not ok then pcall(function() veh:respawn(S.first) fuel() end) end
  ask('say', nil, 'The garage had a problem. Your car is as it was.', 'bad')
  finish()
end

local function black(yes) S.black = yes sendState() end

local function go(word, fn) -- fade out, do it, fade in
  if S.job then return end
  S.think, S.bend, S.word, S.progress, S.phase, S.late = nil, nil, word, 0, 'work', 0
  S.job = coroutine.create(function()
    black(true)
    local t = 0
    while t < BLACK do t = t + pause('wait') end
    fn()
    if not S then return end
    S.progress, S.phase, S.word = 1, 'look', nil
    pause('wait')
    black(false)
    sendList()
  end)
end

local function enter()
  hold()
  go('ROLLING IN', function()
    while not S.up do pause('wait') end -- without a screen the car is not touched, see update
    S.dirty = true
    showroom()
    S.cat = S.cat or 'paint'
    camera.to(S.cam, 'car')
  end)
end

local function leave()
  S.hover = nil
  go('ROLLING OUT', function()
    rules.clear(S.basket)
    S.out = true
    try('The camera', core_camera.exitCinematicCamera)
    S.free = false
    respawn(config({}, {}), nil)
    if S.repainted then try('Painting', core_vehicle_colors.setVehiclePaint, 1, gamePaint(S.paid.paint), S.id) end
    S.progress = 0.9
    hold()
    fuel()
    for _ = 1, 10 do pause('wait') end
    fuel() -- the helper in the car may have been slower than we were
    finish()
  end)
end

local function readCar() -- what the car is now
  local veh = vehicle()
  local vd = core_vehicle_manager.getVehicleData(S.id)
  if not veh or not vd or not vd.config or type(vd.config.partsTree) ~= 'table' then error('no data about the car') end
  local c = deepcopy(vd.config)
  S.first = tostring(veh.partConfig or '')
  if S.first == '' or S.first:sub(1, 1) ~= '{' then S.first = serialize(c) end -- it can also be the name of a file
  S.paid = {tree = c.partsTree, vars = c.vars or {}, paints = c.paints, main = vd.mainPartName or c.mainPartName or c.partsTree.chosenPartName, rest = {}}
  for k, v in pairs(c) do if k ~= 'partsTree' and k ~= 'parts' and k ~= 'additionalVehicleData' then S.paid.rest[k] = v end end
  local p = c.paints and c.paints[1]
  if p and p.baseColor then S.paid.paint = {p.baseColor[1], p.baseColor[2], p.baseColor[3], metallic = p.metallic, roughness = p.roughness} end
  S.io, S.loaded, S.loadedVars = vd.ioCtx, c.partsTree, S.paid.vars
  local model = tostring(veh:getJBeamFilename())
  if not cache or cache.model ~= model then cache = {model = model} end
  local store = ask('owned', nil)
  local owned = {}
  if type(store) == 'table' then store[model] = type(store[model]) == 'table' and store[model] or {} owned = store[model] end
  local function walk(node)
    if node.chosenPartName and node.chosenPartName ~= '' then owned[node.chosenPartName] = true end
    for _, child in pairs(node.children or {}) do walk(child) end
  end
  walk(c.partsTree)
  S.basket = rules.basket(owned)
  local known = core_vehicles and core_vehicles.getModel and core_vehicles.getModel(model)
  local m = known and known.model
  S.name = m and ((m.Brand and m.Brand .. ' ' or '') .. (m.Name or model)) or model
end

function M.isOpen() return S ~= nil end

-- Gives true, or false and why not
function M.open(place)
  if S then return true end
  local veh = getPlayerVehicle(0)
  if not veh then return false, 'no car' end
  told = {}
  S = {id = veh:getID(), place = place, phase = 'work', black = false, progress = 0, shown = {}, show = {}, infos = {}, tried = {}, counts = {}, bent = {}, categoryOf = {}, cam = camera.new(), late = 0, sinceBox = 0, ready = 0}
  local ok, err = pcall(function()
    S.game = game()
    S.fuel = math.max(0, math.min(1, tonumber(ask('fuel', 1)) or 1))
    readCar()
    measure()
  end)
  if not ok then
    log('E', logTag, 'Cannot open the garage: ' .. tostring(err))
    S = nil
    ask('say', nil, 'This car cannot be tuned', 'bad')
    return false, 'broken'
  end
  hold()
  takeOver()
  local price = math.floor(tonumber(ask('repair', 0)) or 0)
  if price > 0 then
    S.phase, S.ask = 'ask', {what = 'repair', price = price, can = ask('money', 0) >= price}
    sendState()
  else enter() end
  return true
end

-- at once and without a question: the mode ends, the map is left
function M.close()
  if not S then return end
  S.job, S.think, S.hover = nil, nil, nil
  if S.dirty and not S.out then
    local veh = vehicle()
    if veh then
      pcall(function() rules.clear(S.basket) core_vehicle_manager.queueAdditionalVehicleData(nil, nil) veh:respawn(serialize(config({}, {}))) fuel() end)
    end
  end
  finish()
end

---------------------------------------------------------------------------------------------------
-- What the player does. All of it comes from the screen
---------------------------------------------------------------------------------------------------

local function free() return S ~= nil and S.phase == 'look' and not S.job and not S.ask end

local function seeCategory()
  local c = rules.CATEGORY[S.cat]
  if not c then return end
  local want = c.look
  if want == 'engine' and S.facts then -- where is it?
    for path in pairs(S.facts.active) do if path:lower():find('midengine') or path:lower():find('rearengine') or path:lower():find('engine_r') then want = 'engineRear' end end
  end
  camera.to(S.cam, want)
  openHood(c.look == 'engine')
  look()
end

function M.cat(id)
  if not free() or not rules.CATEGORY[id] then return end
  S.hover, S.cat = nil, id
  try('The view', seeCategory)
  sendState()
  sendList()
end

local function mark(state)
  send('mark', {see = state, item = S.hover and S.hover.n or 0, option = S.hover and S.hover.option or 0, stats = S.stats and {now = S.stats.paid, new = S.stats.new} or false})
end

-- the player looks at a part. n = number of the item, option 0 = away from it
function M.look(n, option)
  if not free() then return end
  local item = S.items[n]
  local opt = item and item.options[option]
  S.hover = opt and {n = n, item = item.id, option = option, parts = opt.parts} or nil
  if item then
    local low = item.name:lower()
    local want = rules.CATEGORY[item.category].look
    if want == 'wheel' and low:find('rear') then want = 'wheelRear' end
    if (want == 'front' or want == 'side') and (low:find('rear') or low:find('tail') or low:find('trunk')) then want = 'rear' end
    if want ~= 'engine' and want ~= S.cam.look then camera.to(S.cam, want) end
  end
  local state = try('Showing a part', look) or 'none'
  S.hoverState, S.rest, S.thinkIn = state, 0, THINK
  mark(state)
end

-- into the basket
function M.choose(n, option)
  if not free() then return end
  local item = S.items[n]
  local opt = item and item.options[option]
  if not opt then return end
  drill()
  rules.put(S.basket, opt.parts, paidPart, function(path) return opt.key ~= '' and load.node(S.facts.tree, path) ~= nil and S.hoverTree ~= nil and load.node(S.hoverTree, path) ~= nil end)
  S.hover = nil
  local state = try('Showing a part', look) or 'none'
  S.reread, S.thinkIn = true, 0
  sendState()
  sendList()
  if state == 'load' or (state == 'later' and item.category == 'vinyl') then
    go(item.category == 'vinyl' and 'PUTTING IT ON' or 'FITTING', function() showroom(S.cat) end)
  end
end

function M.paint(r, g, b, metallic, roughness, done) -- done: into the basket, otherwise only to look at
  if not free() then return end
  local p = {r, g, b, metallic = metallic, roughness = roughness}
  try('Painting', paintCar, p)
  if done then
    rules.setPaint(S.basket, p)
    sendState()
  end
end
function M.noPaint() if free() then try('Painting', paintCar, S.basket.paint or S.paid.paint) end end

function M.slide(name, shown)
  if not free() then return end
  for _, s in ipairs(S.sliders or {}) do
    if s.name == name then
      rules.setVar(S.basket, name, rules.real(s, shown), s.value)
      S.stanceIn = S.stanceIn or 0.03
      return sendState()
    end
  end
end

function M.undo()
  if not free() then return end
  local paint = S.basket.paint
  if not rules.undo(S.basket) then return end
  S.hover = nil
  if paint ~= S.basket.paint then try('Painting', paintCar, S.basket.paint or S.paid.paint) end
  S.stanceIn, S.reread, S.thinkIn = 0, true, 0
  local state = try('Showing a part', look)
  sendState()
  sendList()
  if state == 'load' then go('FITTING', function() showroom(S.cat) end) end
end

local function weed(tree) -- a chosen part whose place is gone goes too: a spoiler for a boot lid that is not there any more
  for path in pairs(S.basket.want) do if not load.node(tree, path) then S.basket.want[path] = nil end end
end

-- pays for everything in the basket. true when it belongs to the player now
function M.pay()
  if not free() then return false end
  if rules.empty(S.basket) then return true end
  local facts, err = load.run(S.game, S.io, config(S.basket.want))
  if not facts then fail(err) return false end
  weed(facts.tree)
  local b = bill()
  if b.total > 0 and not ask('pay', false, b.total, 'tuning') then
    ask('say', nil, 'Not enough money', 'bad')
    send('no', {})
    return false
  end
  S.paid.tree, S.paid.vars = facts.tree, setup()
  if S.basket.paint then
    S.paid.paint = S.basket.paint
    S.paid.paints = deepcopy(S.paid.paints or {})
    S.paid.paints[1] = gamePaint(S.basket.paint)
    S.repainted = true
  end
  for _, name in pairs(facts.active) do S.basket.owned[name] = true end
  rules.clear(S.basket)
  S.bought, S.hover = true, nil
  S.stats.new = stats.of(facts)
  S.stats.paid = S.stats.new
  try('Saving the car', storePaid)
  try('Reading the parts', readItems, facts)
  sound('event:>UI>Career>Buy_01')
  sendState()
  sendList()
  send('paid', {total = b.total})
  return true
end

-- how: nil = the player wants out, 'pay' = pay and leave, 'drop' = leave without it, 'stay'
function M.leave(how)
  if not S then return end
  if S.ask and S.ask.what == 'repair' then
    if how == 'pay' then
      if not ask('pay', false, S.ask.price, 'repair') then send('no', {}) return end
      S.ask, S.phase = nil, 'look'
      enter()
    else
      S.ask = nil
      finish()
    end
    return
  end
  if S.phase ~= 'look' or S.job then return end
  if how == 'stay' then S.ask = nil return sendState() end
  if not S.ask and not rules.empty(S.basket) then
    S.hover = nil
    look()
    local b = bill()
    S.ask = {what = 'leave', price = b.total, can = ask('money', 0) >= b.total}
    return sendState()
  end
  S.ask = nil
  if how == 'pay' and not M.pay() then return sendState() end
  leave()
end

function M.orbit(yaw, pitch, zoom) if S then camera.move(S.cam, tonumber(yaw), tonumber(pitch), tonumber(zoom)) end end
function M.heard() if S then S.asked = nil end end -- the page got the key
function M.ready() -- the screen is there. It says so until it hears from us
  if not S then return end
  S.up, S.lost, S.ready, S.asked = true, nil, 0, nil
  sendState()
  if S.cat then sendList() end
end

---------------------------------------------------------------------------------------------------
-- Every frame, and what the game tells us
---------------------------------------------------------------------------------------------------

local function ray(px, py, pz, dx, dy, dz, far) return castRayStatic(vec3(px, py, pz), vec3(dx, dy, dz), far) end

local function film(dt)
  S.sinceBox = S.sinceBox + dt
  if S.sinceBox > 0.5 and S.phase == 'look' then S.sinceBox = 0 measure() end
  camera.update(S.cam, dt)
  if not S.free then return end
  if not commands.isFreeCamera() then core_camera.setByName(0, 'free') end
  local px, py, pz, tx, ty, tz = camera.place(S.cam, S.box, ray)
  local q = quatFromDir(vec3(tx - px, ty - py, tz - pz), vec3(0, 0, 1))
  core_camera.setPosRot(0, px, py, pz, q.x, q.y, q.z, q.w)
  if not S.fovSet then S.fovSet = true core_camera.setFOV(0, 42) end
end

-- the bars for what the player looks at, some ms per frame
local function think()
  local reread, want = S.reread, wanted()
  S.reread = false
  S.think = coroutine.create(function()
    local facts = load.run(S.game, S.io, config(want), breathe)
    if not facts then return end
    S.stats = S.stats or {}
    S.stats.new = stats.of(facts)
    S.hoverTree = facts.tree
    if reread then
      weed(facts.tree)
      readItems(facts)
      sendState()
      sendList()
    end
    mark(S.hoverState or 'none')
  end)
end

local function show() -- the screen once more
  S.again = true
  log('W', logTag, 'The screen is asked for again')
  try('The screen', function() extensions.ui_router.navigate(ROUTE) end)
end

local function step(co, dt)
  since = clock()
  local ok, err = coroutine.resume(co, dt)
  if not ok then return nil, err end
  return coroutine.status(co) ~= 'dead', err
end

function M.update(dtReal)
  if not S then return end
  local dt = math.min(0.1, dtReal)
  if not vehicle() then return finish() end
  lock()
  if S.asked and not S.job then
    S.asked = S.asked + dt
    if S.asked > LATE.answer * 2 then return fail('the screen does not answer') end
  end
  if not S.up then
    S.ready = S.ready + dt
    local _, name = page()
    if S.lost and S.ready > LATE.back then
      if name ~= 'play' or S.again then log('W', logTag, 'The garage closes: the game went to ' .. tostring(name)) return M.close() end
      S.lost, S.ready = nil, LATE.screen - LATE.again -- the road without anybody wanting it: our page once more, but only for a moment
      show()
    elseif not S.again and S.ready > LATE.again then show()
    elseif S.ready > LATE.screen then return fail('the screen did not come up, the page is ' .. tostring(name)) end
  end
  try('The camera in the garage', film, dt)
  if S.job then
    S.late = S.late + dt
    if S.late > LATE.any * 2 then return fail('it takes too long') end
    local from = clock()
    repeat
      local alive, word = step(S.job, dt)
      if alive == nil then return fail(word) end
      if not S then return end
      if not alive then S.job = nil break end
      if word == 'wait' then break end
    until clock() - from > SLICE
    S.tell = (S.tell or 0) - dt
    if S.job and S.tell <= 0 then S.tell = 0.1 send('load', {load = S.progress, word = S.word}) end
    return
  end
  if S.phase ~= 'look' then return end
  if S.think then
    local alive, err = step(S.think, dt)
    if alive == nil then warn('Working out the bars', err) end
    if not alive then S.think = nil end
  elseif S.thinkIn then
    S.thinkIn = S.thinkIn - dt
    if S.thinkIn <= 0 then S.thinkIn = nil think() end
  end
  if S.bend then
    local alive, err = step(S.bend, dt)
    if alive == nil then warn('The sliders', err) end
    if not alive then S.bend = nil end
  elseif S.stanceIn then
    S.stanceIn = S.stanceIn - dt
    if S.stanceIn <= 0 then S.stanceIn, S.bend = nil, coroutine.create(stance) end
  end
  if S.hover and S.hoverState == 'load' and not S.ask then
    S.rest = S.rest + dt
    if S.rest > REST then
      S.rest = 0
      go('FETCHING MORE PARTS', function() showroom(S.cat) end) -- the screen looks at the part again when it gets the list
    end
  end
end

function M.gone() -- the screen is gone although we did not close it: another page was opened
  if S and S.up then S.up, S.lost, S.ready, S.asked = false, true, 0, nil end
end

-- called by the game while it makes a car: here the other parts get on it
M.onJbeamLoadingPhase2 = function(_, id, car, _, cfg)
  if not S or not S.plan or tonumber(id) ~= S.id or not cfg or not cfg.additionalVehicleData or not cfg.additionalVehicleData[MARK] then return end
  local ok, made, count = pcall(load.inject, car, S.plan, deepcopy)
  if ok then S.made = made log('I', logTag, count .. ' meshes added') else warn('Adding the parts', made) end
end
M.onVehicleSpawned = function(id) if S and id == S.id then S.spawned = true end end
M.onVehicleDestroyed = function(id) if S and id == S.id and not S.job then finish() end end
M.onVehicleSwitched = function(_, new) if S and new ~= S.id and new ~= -1 and not S.job then M.close() end end
M.onClientEndMission = function() if S then S.dirty = false finish() end end
M.onExtensionUnloaded = function() M.close() end
M.onSerialize = function() M.close() return {} end

function M.setup(options) o = options or {} end
M.test = function() return S end -- for dev_tests

return M
