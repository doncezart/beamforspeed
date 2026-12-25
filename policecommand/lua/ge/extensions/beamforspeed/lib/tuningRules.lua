-- Tuning garage: the rules. Which of the hundreds of slots of a car the player sees, in which category and under which name, what a part costs,
-- what belongs to the player already, and the basket. Plain tables only, no game calls.

local M = {}

-- in the order of the row at the bottom of the screen. look: what the camera shows. none: such a part may be left out ("None")
M.CATEGORIES = {
  {id = 'paint', name = 'Paint', group = 'LOOKS', look = 'car', price = 250},
  {id = 'vinyl', name = 'Vinyls', group = 'LOOKS', look = 'side', price = 400, none = true},
  {id = 'bumpers', name = 'Bumpers', group = 'LOOKS', look = 'front', price = 350, none = true},
  {id = 'hood', name = 'Hood', group = 'LOOKS', look = 'hood', price = 350},
  {id = 'spoiler', name = 'Spoiler', group = 'LOOKS', look = 'rear', price = 250, none = true},
  {id = 'body', name = 'Body kit', group = 'LOOKS', look = 'side', price = 200, none = true},
  {id = 'lights', name = 'Lights', group = 'LOOKS', look = 'front', price = 150, none = true},
  {id = 'details', name = 'Details', group = 'LOOKS', look = 'car', price = 60, none = true},
  {id = 'wheels', name = 'Wheels', group = 'LOOKS', look = 'wheel', price = 300},
  {id = 'tyres', name = 'Tyres', group = 'POWER', look = 'wheel', price = 120},
  {id = 'engine', name = 'Engine', group = 'POWER', look = 'engine', price = 1200},
  {id = 'turbo', name = 'Turbo', group = 'POWER', look = 'engine', price = 1500},
  {id = 'exhaust', name = 'Exhaust', group = 'POWER', look = 'exhaust', price = 300},
  {id = 'nitrous', name = 'Nitrous', group = 'POWER', look = 'rear', price = 800, none = true},
  {id = 'gearbox', name = 'Gearbox', group = 'POWER', look = 'car', price = 900},
  {id = 'suspension', name = 'Suspension', group = 'POWER', look = 'wheel', price = 400, none = true},
  {id = 'brakes', name = 'Brakes', group = 'POWER', look = 'wheel', price = 300, none = true},
  {id = 'weight', name = 'Weight', group = 'POWER', look = 'inside', price = 300, none = true},
  {id = 'setup', name = 'Setup', group = 'SETUP', look = 'wheel', price = 0},
}
M.CATEGORY = {}
for i, c in ipairs(M.CATEGORIES) do c.order = i M.CATEGORY[c.id] = c end

-- words in the name of the slot or in what the car calls it. The first line that fits decides. false = the player never sees it
local WORDS = {
  {false, 'licen[sc]e', 'bulb', 'occupant', 'soundscape', 'detent', 'wheeldata', 'spindle', 'fuel ?tank', 'fuel_?tank', 'cargo', 'load$', 'trunk load', 'gps', 'navigation', '_mod$',
    'additional modification', 'horn', 'beeper', 'radio', 'branding', 'sunvisor', 'spare', 'speedlimit', 'speed limiter', 'linelock', 'innerfender', 'inner fender', 'tow ?hitch',
    'towing', 'siren', 'police', 'ambulance', 'upfit', 'flasher', 'pedal', 'padding', 'switches', 'welding', 'skin_gauges', 'skin_interior', 'drivemodes', ' mode$', 'halfshaft', 'driveshaft',
    'door ?panel', 'doorpanel', 'windshield', 'glass$', 'backlight', 'shift ?light', '_body$', 'seat space', 'headliner', 'frame$', 'doorhandle', 'door handle', 'oil ?pan', 'oil ?cooler', 'engine cover', 'windowframe', 'window frame', 'driver_?display'},
  {'vinyl', 'paint_design', 'paint design'},
  {'nitrous', 'n2o', 'nitrous'},
  {'tyres', '^tire_', 'tires$', 'tyres?$'},
  {'wheels', '^wheel_', 'hubcap', 'wheel_?spacer', 'wheel hub', '_hub_', 'front hubs', 'rear hubs', 'trim ring', 'wheel cover', 'center ?cap'},
  {'brakes', 'brake', 'brakepad', '_abs$', 'anti%-lock'},
  {'suspension', 'suspension', 'coilover', 'strut', 'spring', 'shock', 'sway ?bar', 'swaybar', 'anti%-roll', 'steering$', 'power steering', 'control arm', 'leaf', 'subframe', 'stiffening', 'lift kit', 'axle', 'limit ?strap'},
  {'details', 'skin_glass'},
  {'lights', 'headlight', 'taillight', 'tail ?light', 'foglight', 'fog light', 'lightbar', 'light bar', 'rally_?lights', 'rally lights', 'spotlight', 'underglow', 'trunklight', 'trunk light',
    'marker', 'signal', 'reverselight', 'reverse light', 'lights?$', 'pop%-?up'},
  {'turbo', 'turbo', 'supercharger', 'intake', 'intercooler', 'blower', 'boost'},
  {'exhaust', 'exhaust', 'header', 'muffler', 'manifold', 'catalytic', 'downpipe', 'tips$'},
  {'gearbox', 'transmission', 'transaxle', 'transfer', 'differential', 'final ?drive', 'flywheel', 'clutch', 'converter', 'gear_?ratio', 'gear ratio', 'hub_gears', 'esc$', 'traction control', 'stability'},
  {'details', 'hood accessory', 'grille badge', 'antenna', 'snorkel', 'rack', 'roof accessory', 'letter', 'logo', 'badge', 'emblem', 'sunstrip', 'tint', 'skin_glass', 'mirror',
    'accessory', 'hood ornament', 'toolbox', 'tarp', 'bedliner', 'bed liner', 'bed_?cover', 'tonneau', 'trim$'},
  {'hood', 'hood', 'bonnet', 'engcover'},
  {'spoiler', 'spoiler', '[_ ]wing'},
  {'bumpers', 'bumper', 'lip_', ' lip$', 'fascia', 'valance', 'diffuser', 'grille', 'splitter', 'canard', 'bullbar', 'push ?bar', 'undertray', 'skid ?plate'},
  {'engine', 'engine', 'radiator', 'ecu$', 'internals', 'long block', 'camshaft', 'carburetor', 'battery'},
  {'weight', 'roll ?cage', 'seat', 'interior', 'dash', 'console', 'steering wheel', '_steer$', 'shifter', 'gauges', 'shift ?light', 'carpet', 'headliner'},
  {'body', 'skirt', 'fender', 'flare', 'mud ?flap', 'quarter', 'door', 'roof', 'tailgate', 'trunk', 'cladding', 'side', 'running ?board', 'body', 'widebody', 'bed', 'frunk', 'body ?kit'},
}

-- id = name of the slot in the file, words = what the car calls it. Gives the id of a category, or nil for what the player does not need
function M.category(id, words)
  local a, b = tostring(id):lower(), tostring(words or ''):lower()
  if b:find('^steering wheel') or a:find('_steer$') then return 'weight' end
  if b:find('strut b') then return 'suspension' end
  if b == 'exhaust' then return 'exhaust' end
  for _, line in ipairs(WORDS) do
    for i = 2, #line do
      if a:find(line[i]) or b:find(line[i]) then return line[1] or nil end
    end
  end
  return nil -- something we do not know: better not shown than under a wrong name
end

local MUST = {'hood', 'wheel', 'tire', 'engine', 'transmission', 'transaxle', 'suspension_', 'hub', 'strut_[fr]', 'coilover', 'spring', 'steering$', 'differential', 'final', 'transfer', 'intake', 'header', 'manifold',
  'radiator', 'flywheel', 'internals', 'ecu', 'converter', 'brake_', 'brakepad', 'windshield', 'glass', 'headlight', 'taillight', 'door', 'fender_', 'quarter', 'dash', 'interior$', 'shifter', 'gauges', 'axle', 'subframe', 'shock', 'leaf',
  'tailgate$', 'trunk', 'bed_', 'fascia', 'mirror', '_steer$', 'roof$', 'body$'}
-- may this slot be left empty? Never where the car could not drive without it, and never where only the body would have a hole
function M.mayBeEmpty(slot, category)
  if slot.coreSlot or not (M.CATEGORY[category] or {}).none then return false end
  local id = slot.id:lower()
  if id:find('hubcap') then return true end
  for _, word in ipairs(MUST) do if id:find(word) then return false end end
  return true
end

---------------------------------------------------------------------------------------------------
-- Left and right, front and rear
---------------------------------------------------------------------------------------------------

local function squeeze(s) return (s:gsub('%s+', ' '):gsub('^ ', ''):gsub(' $', '')) end

-- takes words out of a name, whatever way they are written: 'Front Right Door' -> 'Front Door', true. The left and the right one become the same
local function without(words, list)
  local s, found = ' ' .. tostring(words or '') .. ' ', false
  for _, w in ipairs(list) do
    local pattern = w:gsub('%a', function(c) return '[' .. c:upper() .. c .. ']' end)
    local n
    s, n = s:gsub('%f[%w]' .. pattern .. '%f[%W]', ' ')
    found = found or n > 0
  end
  return squeeze(s), found
end
function M.sideKey(words) return without(words, {'left', 'right'}) end
function M.axleKey(words) return without(words, {'front', 'rear'}) end

-- the names of two parts that belong together become the same: 'covet_door_L' and 'covet_door_R', or 'steel_15x7_F' and 'steel_15x7_R'
function M.twin(name, how)
  local s = name:gsub('_', '__') .. '_' -- so that two marks next to each other are both found
  if how == 'axle' then s = s:gsub('_[FR]_', '_#_') s = s:gsub('_([FR])([LR])_', '_#%2_')
  else s = s:gsub('_([FR]?)[LR]_', '_%1#_') end
  return s
end

---------------------------------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------------------------------

M.MOST = 60000
local function round(v) return math.floor(v / 10 + 0.5) * 10 end

-- value = what the file of the part says it is worth (dollars), nil in many mods
function M.price(category, value)
  local c = M.CATEGORY[category]
  if type(value) ~= 'number' or value ~= value or value < 0 then return c and c.price or 200 end
  if value == 0 then return 0 end
  return math.min(M.MOST, math.max(10, round(value)))
end

---------------------------------------------------------------------------------------------------
-- The list the player sees
---------------------------------------------------------------------------------------------------

-- '15x7' in the name of a wheel: how wide and how high it is
function M.size(name)
  local a, b = tostring(name):match('(%d%d)x(%d+%.?%d*)')
  return a and tonumber(a) or nil, b and tonumber(b) or nil
end

local function better(a, b) -- the same size together, then by price
  if (a.inch or 0) ~= (b.inch or 0) then return (a.inch or 0) < (b.inch or 0) end
  if (a.value or 0) ~= (b.value or 0) then return (a.value or 0) < (b.value or 0) end
  return a.name < b.name
end

-- slots = list of {id, path, words, coreSlot, part = what is in it, options = {{part, name, value}}} in the order of the car.
-- Gives {{id, category, name, slots = {paths}, options = {{key, name, price, value, parts = {[path] = part}}}}}
function M.items(slots)
  local items, groups = {}, {}
  local function add(category, key, name, slot, how)
    local id = category .. ':' .. key
    local g = groups[id]
    if not g then
      g = {id = id, category = category, name = name, slots = {}, how = how, from = {}, order = #items + 1, empty = true}
      groups[id] = g
      items[#items + 1] = g
    end
    g.slots[#g.slots + 1] = slot.path
    g.from[#g.from + 1] = slot
    g.empty = g.empty and (M.mayBeEmpty(slot, category) or (slot.part or '') == '')
  end
  for _, slot in ipairs(slots) do
    local category = M.category(slot.id, slot.words)
    if category then
      local words = tostring(slot.words or slot.id)
      local depth = select(2, slot.path:gsub('/', '')) -- the same name deeper inside the car is something else
      local side, isSide = M.sideKey(words)
      if category == 'weight' then side, isSide = words, false end -- one seat may go and the other stay
      if category == 'wheels' or category == 'tyres' then
        local axle, isAxle = M.axleKey(side)
        if isAxle then add(category, axle, axle, slot, 'axle') end
        add(category, side .. '#', side, slot, isSide and 'side' or nil)
      elseif isSide then add(category, side .. depth, side, slot, 'side')
      else add(category, slot.path, words, slot) end
    end
  end

  local out = {}
  for _, g in ipairs(items) do
    local byKey, list = {}, {}
    for _, slot in ipairs(g.from) do
      for _, o in ipairs(slot.options) do
        local key = g.how and M.twin(o.part, g.how) or o.part
        local e = byKey[key]
        if not e then
          e = {key = key, name = o.name, value = nil, parts = {}, n = 0}
          byKey[key] = e
          list[#list + 1] = e
        end
        if not e.parts[slot.path] then
          e.parts[slot.path], e.n = o.part, e.n + 1
          if type(o.value) == 'number' then e.value = (e.value or 0) + o.value end
        end
      end
    end
    -- wheels for "all four" must exist for both axles. A light that only exists on the left is still a light
    if g.how == 'axle' then
      for i = #list, 1, -1 do if list[i].n < #g.from then table.remove(list, i) end end
    end
    for _, o in ipairs(list) do
      o.price = 0
      for _, slot in ipairs(g.from) do
        for _, s in ipairs(slot.options) do
          if s.part == o.parts[slot.path] then o.price = o.price + M.price(g.category, s.value) break end
        end
      end
      o.n = nil
      if g.category == 'wheels' then o.inch = M.size(o.key) end
      if g.how then
        local name, was = M.sideKey(o.name)
        if g.how == 'axle' then name = M.axleKey(name) was = true end
        if was then o.name = name end
      end
    end
    table.sort(list, better)
    if g.empty and #list > 0 then
      local none = {key = '', name = 'None', price = 0, value = 0, parts = {}}
      for _, slot in ipairs(g.from) do none.parts[slot.path] = '' end
      table.insert(list, 1, none)
    end
    if #list > 1 and (g.how ~= 'axle' or #g.from > 1) then
      g.options, g.from = list, nil
      if g.how == 'side' and not g.name:find('s$') then g.name = g.name .. 's' end
      if g.how == 'axle' then g.name = g.category == 'tyres' and 'All tyres' or (g.name:lower() == 'wheels' and 'All wheels' or 'All ' .. g.name:lower()) end
      g.name = g.name:gsub('Tires', 'Tyres')
      out[#out + 1] = g
    end
  end
  table.sort(out, function(a, b)
    local x, y = M.CATEGORY[a.category].order, M.CATEGORY[b.category].order
    if x ~= y then return x < y end
    if (a.how == 'axle') ~= (b.how == 'axle') then return a.how == 'axle' end -- all four first
    return a.order < b.order
  end)
  return out
end

-- which option is on the car, by what is in each slot. now = function(path) -> part name
function M.chosen(item, now)
  for i, o in ipairs(item.options) do
    local all = true
    for _, path in ipairs(item.slots) do
      if o.parts[path] and (now(path) or '') ~= o.parts[path] then all = false break end
    end
    if all then return i end
  end
  return nil
end

---------------------------------------------------------------------------------------------------
-- The basket
---------------------------------------------------------------------------------------------------

-- owned = {[part name] = true}: what the player has bought for this kind of car, and what was on it
function M.basket(owned)
  return {want = {}, paint = nil, vars = {}, owned = owned or {}, history = {}}
end

local function copy(t)
  local n = {}
  for k, v in pairs(t) do n[k] = v end
  return n
end

local function remember(b)
  local h = b.history
  h[#h + 1] = {want = copy(b.want), paint = b.paint, vars = copy(b.vars)}
  if #h > 60 then table.remove(h, 1) end
end

local function starts(s, with) return s:sub(1, #with) == with end

-- puts parts into the basket. was = function(path) -> what is really on the car there, as it was paid for.
-- Whatever was chosen INSIDE a part that goes away goes away with it, unless keeps(path) says that the new part has the same place
function M.put(b, parts, was, keeps)
  remember(b)
  for path, part in pairs(parts) do
    for inside in pairs(b.want) do
      if inside ~= path and starts(inside, path) and not (keeps and keeps(inside)) then b.want[inside] = nil end
    end
    if (was(path) or '') == part then b.want[path] = nil else b.want[path] = part end
  end
end

function M.setPaint(b, paint) remember(b) b.paint = paint end
function M.setVar(b, name, value, was)
  remember(b)
  if value == was then b.vars[name] = nil else b.vars[name] = value end
end

function M.undo(b)
  local last = table.remove(b.history)
  if not last then return false end
  b.want, b.paint, b.vars = last.want, last.paint, last.vars
  return true
end

function M.clear(b) b.want, b.paint, b.vars, b.history = {}, nil, {}, {} end
function M.empty(b) return next(b.want) == nil and b.paint == nil and next(b.vars) == nil end

-- facts(part, path) -> {name, value, category}. Gives the bill: {total, lines = {{name, price, path}}}
function M.bill(b, facts)
  local lines, total, had = {}, 0, {}
  local paths = {}
  for path in pairs(b.want) do paths[#paths + 1] = path end
  table.sort(paths)
  for _, path in ipairs(paths) do
    local part = b.want[path]
    if part ~= '' then
      local f = facts(part, path) or {}
      local price = b.owned[part] and 0 or M.price(f.category or 'details', f.value)
      lines[#lines + 1] = {name = f.name or part, price = price, path = path}
      total = total + price
    end
  end
  if b.paint then
    lines[#lines + 1] = {name = 'Paint', price = M.CATEGORY.paint.price}
    total = total + M.CATEGORY.paint.price
  end
  return {total = total, lines = lines}
end

-- what an option would cost now
function M.cost(option, owned)
  if option.key == '' then return 0 end
  for _, part in pairs(option.parts) do if not owned[part] then return option.price, false end end
  return 0, true
end

---------------------------------------------------------------------------------------------------
-- The sliders
---------------------------------------------------------------------------------------------------

local HIDDEN = {'fuel', 'ffb', 'headlightpitch', 'steer_center', 'n2o_'}
local ORDER = {['wheel alignment'] = 1, suspension = 2, wheels = 3, brakes = 4, transmission = 5, differentials = 6, engine = 7}

-- vars = vdata.variables. Gives {{name, title, group, min, max, step, value, from, to, digits, unit}} in order
function M.sliders(vars)
  local list = {}
  for name, v in pairs(vars or {}) do
    local low, hidden = tostring(name):lower(), v.type ~= 'range'
    for _, w in ipairs(HIDDEN) do hidden = hidden or low:find(w, 1, true) ~= nil end
    if not hidden and type(v.min) == 'number' and type(v.max) == 'number' and v.min ~= v.max then
      local a, b = tonumber(v.minDis) or v.min, tonumber(v.maxDis) or v.max
      local step = math.abs(tonumber(v.stepDis) or (b - a) / 50)
      if step == 0 or step ~= step then step = math.abs(b - a) / 50 end
      local digits = step >= 1 and 0 or step >= 0.1 and 1 or step >= 0.01 and 2 or 3
      local where = v.subCategory and v.subCategory ~= '' and squeeze(tostring(v.subCategory)) .. ' ' or ''
      list[#list + 1] = {name = name, title = squeeze(where .. tostring(v.title or name)), group = squeeze(tostring(v.category or 'Other')), min = v.min, max = v.max, from = a, to = b, step = step,
        digits = digits, unit = v.unit == '%' and '%' or v.unit or '', value = tonumber(v.val) or v.default or v.min, normal = tonumber(v.default)}
    end
  end
  table.sort(list, function(a, b)
    local x, y = ORDER[a.group:lower()] or 9, ORDER[b.group:lower()] or 9
    if x ~= y then return x < y end
    if a.group ~= b.group then return a.group < b.group end
    return a.title < b.title
  end)
  return list
end

-- between what the file counts in and what the player reads
function M.shown(s, value) return s.from + (value - s.min) / (s.max - s.min) * (s.to - s.from) end
function M.real(s, shown)
  shown = math.max(math.min(s.from, s.to), math.min(math.max(s.from, s.to), shown))
  return s.min + (shown - s.from) / (s.to - s.from) * (s.max - s.min)
end
function M.stepped(s, value, steps)
  local at = M.shown(s, value)
  return M.real(s, math.floor(at / s.step + 0.5) * s.step + steps * s.step)
end

return M
