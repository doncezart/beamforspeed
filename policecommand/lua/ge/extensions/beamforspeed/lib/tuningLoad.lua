-- Tuning garage: reads what a car WOULD be with other parts, without touching the car.
-- It uses the game's own loader modules (lua/common/jbeam: slotSystem, variables, tableSchema, io), given to new(), and only the sections
-- the garage needs, so one look at a whole car takes about 30 ms instead of the 1 to 3 s of a real reload.
--
-- run()      one car, one set of parts -> the meshes, weights and engine data of it
-- schedule() which parts to look at in which run: one run shows one part of EVERY slot, so 16 runs show the 16 bumpers and the 7 hoods and ...
-- extras()   the meshes of all those parts as rows the game's loader can take along (see tuning.lua, onJbeamLoadingPhase2)

local M = {}

local KEEP = {slots2 = true, slots = true, variables = true, components = true, partName = true, slotType = true, information = true,
  flexbodies = true, props = true, nodes = true, pressureWheels = true, powertrain = true}
local LIGHT = {SPOTLIGHT = true, POINTLIGHT = true}
local NONE = {}
local function nothing() return NONE, NONE end

local function starts(s, with) return s:sub(1, #with) == with end
M.starts = starts

-- the node of a slot path like '/covet_body/covet_hood/' in a tree of parts
function M.node(tree, path)
  local node = tree
  for id in path:gmatch('[^/]+') do
    node = node and node.children and node.children[id]
  end
  return node
end

-- a copy of the tree with other parts in some slots. Below a slot that changes, the choices of the player stay where the new part has the same slot.
-- want = {[slot path] = part name or ''}
function M.with(tree, want)
  local function copy(node)
    local new = {id = node.id, path = node.path, chosenPartName = node.chosenPartName, partPath = node.partPath}
    if node.children then
      new.children = {}
      for id, child in pairs(node.children) do new.children[id] = copy(child) end
    end
    return new
  end
  local new = copy(tree)
  local paths = {}
  for path in pairs(want) do paths[#paths + 1] = path end
  table.sort(paths) -- a slot always comes before the slots inside it
  for _, path in ipairs(paths) do
    local node, at = new, '/'
    for id in path:gmatch('[^/]+') do
      at = at .. id .. '/'
      node.children = node.children or {}
      node.children[id] = node.children[id] or {id = id, path = at}
      node = node.children[id]
    end
    node.chosenPartName = want[path]
  end
  return new
end

local function rows(section, tables)
  if type(section) ~= 'table' or type(section[1]) ~= 'table' then return NONE end
  local list = {}
  if tables.processTableWithSchemaDestructive(section, list, nil, true) < 0 then return NONE end
  list.__astNodeIdx = nil
  return list
end

local function wheelWeight(w) -- the nodes the game makes for a wheel
  local rays = tonumber(w.numRays) or 0
  local kg = rays * 2 * (tonumber(w.hubNodeWeight) or 0)
  if w.hasTire == true then kg = kg + rays * 2 * (tonumber(w.nodeWeight) or 0) end
  return kg
end

-- game = {slots, variables, tables, io}: the four modules. pause: called between the steps (may be coroutine.yield)
-- cfg = {partsTree, vars, mainPartName}. Gives nil and a word when it did not work.
-- beamsOf = {name of a variable = true}: also give the beams of the parts that use one of them, see stance()
function M.run(game, ioCtx, cfg, pause, beamsOf)
  pause = pause or function() end
  local c = {partsTree = cfg.partsTree, vars = cfg.vars or {}, mainPartName = cfg.mainPartName, mainPartPath = '/' .. cfg.mainPartName}
  -- the lists of everything that fits are half of the work, and nobody needs them here
  local real = game.io.getCompatiblePartNamesForSlot
  game.io.getCompatiblePartNamesForSlot = nothing
  local ok, root, journal, components, tree, _, _, active = pcall(game.slots.findParts, ioCtx, c)
  game.io.getCompatiblePartNamesForSlot = real
  if not ok then return nil, root end
  if not root then return nil, 'no main part' end
  pause()
  root.partOrigin, root.partPath = root.partName, c.mainPartPath
  local values, engines = {}, {}
  for path, name in pairs(active) do values[path] = name end
  local function strip(part)
    for _, row in ipairs(type(part.powertrain) == 'table' and part.powertrain or NONE) do
      if type(row) == 'table' and (row[1] == 'combustionEngine' or row[1] == 'electricMotor') then engines[#engines + 1] = {kind = row[1], name = row[2]} end
    end
  end
  strip(root)
  for _, j in ipairs(journal) do strip(j[2]) end
  local keep = {}
  for _, e in ipairs(engines) do keep[tostring(e.name)] = true end
  local function uses(t)
    for _, v in pairs(t) do
      if type(v) == 'table' then if uses(v) then return true end
      elseif type(v) == 'string' and v:find('$', 1, true) then for name in pairs(beamsOf) do if v:find(name, 1, true) then return true end end end
    end
    return false
  end
  local function thin(part)
    for key, value in pairs(part) do
      if key == 'beams' and beamsOf and type(value) == 'table' and uses(value) then -- stays
      elseif not KEEP[key] and not keep[key] and not (type(value) == 'table' and (key == 'turbocharger' or key == 'supercharger' or key == 'mainEngine')) then part[key] = nil end
    end
  end
  thin(root)
  for _, j in ipairs(journal) do thin(j[2]) end
  local vars = game.variables.getAllVariables(root, journal, c)
  game.variables.processComponents(root, components, c, vars)
  pause()
  game.variables.processParts(root, journal, c, vars)
  pause()
  game.slots.unifyPartJournal(ioCtx, journal)
  pause()

  local out = {tree = tree, active = active, meshes = {}, props = {}, weight = {}, kg = 0, wheels = {}, engines = {}, vars = vars}
  for _, row in pairs(rows(root.flexbodies, game.tables)) do
    if type(row) == 'table' and type(row.mesh) == 'string' and row.mesh ~= '' then
      row.partPath = row.partPath ~= '' and row.partPath or c.mainPartPath
      out.meshes[#out.meshes + 1] = row
    end
  end
  for _, row in pairs(rows(root.props, game.tables)) do
    if type(row) == 'table' and type(row.mesh) == 'string' and not LIGHT[row.mesh] and row.mesh ~= '' then
      out.props[#out.props + 1] = {mesh = row.mesh, partPath = row.partPath ~= '' and row.partPath or c.mainPartPath}
    end
  end
  local function weigh(path, kg)
    path = path ~= '' and path or c.mainPartPath
    out.weight[path or c.mainPartPath] = (out.weight[path or c.mainPartPath] or 0) + kg
    out.kg = out.kg + kg
  end
  local nodes = {} -- the last one of a name counts, as in the game
  for id, n in pairs(rows(root.nodes, game.tables)) do if type(n) == 'table' then nodes[n.name or id] = n end end
  for _, n in pairs(nodes) do weigh(n.partPath, tonumber(n.nodeWeight) or 25) end
  for _, w in pairs(rows(root.pressureWheels, game.tables)) do
    if type(w) == 'table' and w.name then
      out.wheels[#out.wheels + 1] = w
      weigh(w.partPath, wheelWeight(w))
    end
  end
  if beamsOf then
    out.beams = {}
    for i, row in pairs(rows(root.beams, game.tables)) do if type(row) == 'table' then row.order = i out.beams[#out.beams + 1] = row end end
    table.sort(out.beams, function(a, b) return a.order < b.order end)
  end
  for _, e in ipairs(engines) do
    local data = root[e.name]
    if type(data) == 'table' and type(data.torque) == 'table' then
      out.engines[#out.engines + 1] = {kind = e.kind, name = e.name, data = data, turbo = data.turbocharger and root[data.turbocharger], blower = data.supercharger and root[data.supercharger]}
    end
  end
  return out
end

-- every slot of the car as it stands in the tree, with all that fits. cache: a table to keep between calls, the lists do not change.
-- Gives a list of {id, path, words, coreSlot, part, options = {{part, name, value}}}
function M.slots(game, ioCtx, tree, cache)
  cache.fits, cache.about = cache.fits or {}, cache.about or {}
  local map = game.io.getAvailableSlotNameMap(ioCtx)
  local known = game.io.getAvailableParts(ioCtx) or NONE
  local list = {}
  local function about(name)
    local a = cache.about[name]
    if not a then
      local part = game.io.getPart(ioCtx, name)
      local k = known[name]
      local words = k and k.description
      if type(words) ~= 'string' or words == '' then words = name:gsub('_', ' ') end
      local value = part and type(part.information) == 'table' and part.information.value
      a = {part = name, name = words, value = type(value) == 'number' and value or nil}
      cache.about[name] = a
    end
    return a
  end
  local function walk(node, partName)
    local part = partName and partName ~= '' and game.io.getPart(ioCtx, partName)
    for _, def in ipairs(part and (part.slots2 or part.slots) or NONE) do
      local id = def.name or def.type
      local child = node.children and node.children[id]
      if child then
        local key = id .. '|' .. table.concat(type(def.allowTypes) == 'table' and def.allowTypes or NONE, ',') .. '|' .. table.concat(type(def.denyTypes) == 'table' and def.denyTypes or NONE, ',')
        local fits = cache.fits[key]
        if not fits then
          fits = {}
          for _, name in ipairs((game.io.getCompatiblePartNamesForSlot(ioCtx, def, map))) do fits[#fits + 1] = about(name) end
          cache.fits[key] = fits
        end
        local words = def.description
        if type(words) ~= 'string' or words == '' then words = id:gsub('_', ' ') end
        list[#list + 1] = {id = id, path = child.path, words = words, coreSlot = def.coreSlot == true, part = child.chosenPartName or '', options = fits}
        walk(child, child.chosenPartName)
      end
    end
  end
  walk(tree, tree.chosenPartName)
  return list
end

---------------------------------------------------------------------------------------------------
-- Which part to look at in which run
---------------------------------------------------------------------------------------------------

-- slots = list of {path, options = {part names}}. Gives a list of wants: in each, no slot lies inside another one that also changes,
-- because the slots inside a part belong to THAT part.
function M.schedule(slots)
  local open = {}
  for i, s in ipairs(slots) do
    if s.options[1] then open[#open + 1] = {path = s.path, options = s.options, at = 1, order = i} end
  end
  local runs = {}
  while open[1] do
    -- the ones with the most left go first, so the number of runs stays small
    table.sort(open, function(a, b)
      local x, y = #a.options - a.at, #b.options - b.at
      if x ~= y then return x > y end
      return a.order < b.order
    end)
    local want, taken = {}, {}
    for _, s in ipairs(open) do
      local free = true
      for _, t in ipairs(taken) do
        if starts(s.path, t) or starts(t, s.path) then free = false break end
      end
      if free then
        want[s.path] = s.options[s.at]
        s.at = s.at + 1
        taken[#taken + 1] = s.path
      end
    end
    runs[#runs + 1] = want
    for i = #open, 1, -1 do if not open[i].options[open[i].at] then table.remove(open, i) end end
  end
  return runs
end

-- only the slots on the way to the ones that change: the rest of the car stays empty, which makes a run several times faster
function M.pruned(tree, want)
  local new = M.with(tree, want)
  local function cut(node, path)
    for id, child in pairs(node.children or {}) do
      local at = path .. id .. '/'
      local onTheWay, inside = false, false
      for w in pairs(want) do
        onTheWay = onTheWay or starts(w, at)
        inside = inside or starts(at, w)
      end
      if inside then -- stays as it is
      elseif onTheWay then cut(child, at)
      else child.chosenPartName, child.children = '', nil end
    end
  end
  cut(new, '/')
  return new
end

-- what a run says about one of the parts that were looked at in it
function M.about(facts, path, part)
  local info = {path = path, part = part, meshes = {}, kg = 0, props = false, parts = {}}
  for _, row in ipairs(facts.meshes) do if starts(row.partPath, path) then info.meshes[#info.meshes + 1] = row end end
  for _, row in ipairs(facts.props) do if starts(row.partPath, path) then info.props = true end end
  for at, kg in pairs(facts.weight) do if starts(at, path) then info.kg = info.kg + kg end end
  for at, name in pairs(facts.active) do if starts(at, path) then info.parts[#info.parts + 1] = {path = at, name = name} end end
  table.sort(info.parts, function(a, b) return a.path < b.path end)
  return info
end

-- Springs, camber and toe: what a slider does to the length of the beams, for a car that stands there. before, after = run() with beamsOf and the
-- old and the new variables, vdata = the car. Gives {{cid, how long it wants to be, 1 = as drawn}}
function M.stance(before, after, vdata)
  local out, names, index = {}, {}, nil
  for cid, n in pairs(vdata.nodes) do if type(n) == 'table' and n.name then names[n.name] = n names[n.name].cid = n.cid or cid end end
  if #before.beams ~= #after.beams then return out end
  local taken = {}
  for i, a in ipairs(before.beams) do
    local b = after.beams[i]
    if a.beamPrecompression ~= b.beamPrecompression or a.precompressionRange ~= b.precompressionRange then
      local n1, n2 = names[b['id1:']], names[b['id2:']]
      if n1 and n2 then
        if not index then
          index = {}
          for cid, beam in pairs(vdata.beams) do
            if type(beam) == 'table' and beam.id1 and beam.id2 then
              local key = beam.id1 .. ':' .. beam.id2
              index[key] = index[key] or {}
              table.insert(index[key], {cid = beam.cid or cid, beam = beam})
            end
          end
        end
        local function long() return math.sqrt((n1.pos.x - n2.pos.x) ^ 2 + (n1.pos.y - n2.pos.y) ^ 2 + (n1.pos.z - n2.pos.z) ^ 2) end
        for _, e in ipairs(index[n1.cid .. ':' .. n2.cid] or index[n2.cid .. ':' .. n1.cid] or NONE) do
          local spring, own = tonumber(b.beamSpring), tonumber(e.beam.beamSpring) -- several beams between two nodes: the spring tells them apart
          if not taken[e.cid] and (not spring or not own or math.abs(spring - own) <= 0.01 * math.abs(own) + 1) then
            taken[e.cid] = true
            local ratio = tonumber(b.beamPrecompression) or 1
            if type(b.precompressionRange) == 'number' then local l = long() ratio = math.max(0, (l + b.precompressionRange) / (l + 1e-30)) end
            out[#out + 1] = {e.cid, ratio}
            break
          end
        end
      end
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------
-- The meshes of the other parts, for a car that is just being made
---------------------------------------------------------------------------------------------------

local function groupsOf(row)
  local g = row['[group]:'] or row.group
  if type(g) == 'string' then return {g} end
  return type(g) == 'table' and g or NONE
end

-- nodes = the nodes of the car being made (cid, pos, group = {[any] = name}). Gives the ids of the nodes that hold a mesh of these groups.
-- A part that is not on the car has no nodes of its own there: then the nodes nearest to `near` carry it. The car stands still and is whole, so the shape is right
function M.holders(nodes, row, near, index)
  local want, list = {}, {}
  for _, g in pairs(groupsOf(row)) do if g ~= '' then want[g] = true end end
  if index then
    local seen = {}
    for g in pairs(want) do for _, cid in ipairs(index[g] or NONE) do if not seen[cid] then seen[cid] = true list[#list + 1] = cid end end end
  end
  if #list >= 3 then return list, true end
  return near or list, false
end

function M.groupIndex(nodes)
  local index = {}
  for _, n in pairs(nodes) do
    if type(n) == 'table' and n.cid then
      local g = n.group
      if type(g) == 'string' then g = {g} end
      for _, name in pairs(type(g) == 'table' and g or NONE) do
        index[name] = index[name] or {}
        table.insert(index[name], n.cid)
      end
    end
  end
  return index
end

-- the nodes that belong to the part in a slot now, or to the nearest slot around it
function M.nearNodes(nodes, path)
  while path and path ~= '' do
    local list = {}
    for _, n in pairs(nodes) do
      if type(n) == 'table' and n.cid and type(n.partPath) == 'string' and starts(n.partPath, path) and not n.wheelID then list[#list + 1] = n.cid end
    end
    if #list >= 4 then return list end
    if path == '/' then break end
    path = path:match('^(.*/)[^/]+/$')
  end
  local list = {} -- the main part has the path '/name'
  for _, n in pairs(nodes) do if type(n) == 'table' and n.cid and not n.wheelID then list[#list + 1] = n.cid end end
  return list
end

local DROP = {deformGroup = true, deformMaterialBase = true, deformMaterialDamaged = true, deformSound = true, deformVolume = true, breakGroup = true, ['[group]:'] = true,
  group = true, firstGroup = true, cid = true, __astNodeIdx = true, fid = true, meshLoaded = true, originalMesh = true}

-- adds the meshes to vehicle.flexbodies. list = {about(), ...}. Gives {{path, part, cids = {the keys of the rows added}, wanted = how many there should be}, ...}
function M.inject(vehicle, list, copy)
  local flex = vehicle.flexbodies
  if type(flex) ~= 'table' then flex = {} vehicle.flexbodies = flex end
  local top = -1
  for key, row in pairs(flex) do
    if type(key) == 'number' and key > top then top = key end
    if type(row) == 'table' and type(row.cid) == 'number' and row.cid > top then top = row.cid end
  end
  local index, nears, made, count = M.groupIndex(vehicle.nodes), {}, {}, 0
  for _, info in ipairs(list) do
    local entry = {path = info.path, part = info.part, cids = {}, wanted = #info.meshes}
    for _, row in ipairs(info.meshes) do
      nears[info.path] = nears[info.path] or M.nearNodes(vehicle.nodes, info.path)
      local held = M.holders(vehicle.nodes, row, nears[info.path], index)
      if held[1] then
        local new = {}
        for key, value in pairs(row) do if not DROP[key] then new[key] = type(value) == 'table' and copy(value) or value end end
        new._group_nodes = copy(held)
        top, count = top + 1, count + 1
        new.cid = top
        new.beamforspeed = true
        new.disableMeshBreaking = true
        flex[top] = new
        entry.cids[#entry.cids + 1] = top
      end
    end
    made[#made + 1] = entry
  end
  return made, count
end

---------------------------------------------------------------------------------------------------
-- What is to be seen
---------------------------------------------------------------------------------------------------

-- what is different between the car that stands there and the car the player looks at: {[slot path] = part or ''}.
-- tree = the parts of the car that stands there, paid = the parts that belong to the car, want = what the player chose or looks at
function M.diff(tree, paid, want)
  local out = {}
  local function walk(a, b)
    for id, node in pairs(b.children or NONE) do
      local here = a and a.children and a.children[id]
      local x, y = node.chosenPartName or '', here and here.chosenPartName or ''
      if x ~= y then out[node.path] = x elseif here then walk(here, node) end
    end
  end
  walk(tree, M.with(paid, want))
  for path, part in pairs(want) do -- a choice inside a part that changes too
    if out[path] == nil then
      for above in pairs(out) do if above ~= path and starts(path, above) then out[path] = part break end end
    end
  end
  return out
end

-- base = {{path = part path, mesh}, ...}: the car itself. extra = {{path = slot path, part, meshes = {{path = part path, mesh}}}, ...}: parts that came along.
-- diff = see above. Gives {[mesh name] = true or false}, and the list of slots whose new part did not come along.
-- A mesh is seen when the innermost changed slot around it is the one it came for
function M.visible(base, extra, diff, into)
  local show = into or {}
  for k in pairs(show) do show[k] = nil end
  local function owner(path)
    local best
    for slot in pairs(diff) do if starts(path, slot) and (not best or #slot > #best) then best = slot end end
    return best
  end
  local has, missing = {}, {}
  for _, e in ipairs(extra) do has[e.path .. '|' .. e.part] = true end
  for path, part in pairs(diff) do if part ~= '' and not has[path .. '|' .. part] then missing[#missing + 1] = path end end
  table.sort(missing)
  for _, b in ipairs(base) do show[b.mesh] = show[b.mesh] or owner(b.path) == nil end
  for _, e in ipairs(extra) do
    local chosen = diff[e.path] == e.part
    for _, m in ipairs(e.meshes) do show[m.mesh] = show[m.mesh] or (chosen and owner(m.path) == e.path) end
  end
  return show, missing
end

return M
