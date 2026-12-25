-- The switches of the player's own car for the display of Beam for Speed: ESC, ABS, 4WD, range, differentials, launch control, drive modes.
-- Only what this car really has. It looks at the same controllers and powertrain devices as the game's own buttons, and switches them the same way.
-- Loaded and asked by the game side (ge beamforspeed/cockpit.lua). It ends by itself when the game side goes quiet.

local M = {}

local LOOK, QUIET = 0.2, 6 -- s between two looks, s without a word from the game side until it stops looking

local on, heard, lookIn, sent = false, 0, 0, nil
local list = {} -- {id, name, state, tone = 'on' (something special is switched on), 'off' (a helper is switched off) or '', go = function}

local MODE = { -- modes of the devices, in words that fit below a sign
  open = 'Open', locked = 'Locked', lsd = 'LSD', viscous = 'Viscous', torqueVectoring = 'Vector', activeLock = 'Active', dually = 'Dually', connected = 'On', disconnected = 'Off', high = 'High', low = 'Low',
}

-- 'ESC & TC Off' -> 'Off', '4WD High Gear' -> '4WD', 'Low (Center Diff Locked)' -> 'Low lock'
function M.short(name)
  local s = tostring(name or ''):gsub('^ui%.[%w_%.]*%.', ''):gsub('_', ' ')
  local l = s:lower()
  local wheels, low = l:match('^([24]wd)'), l:find('low', 1, true)
  if wheels then return low and wheels == '4wd' and '4 Low' or wheels:upper() end
  if l:find('^high') or l:find('^low') then return (low and 'Low' or 'High') .. (l:find('center diff locked', 1, true) and ' lock' or '') end
  if l:find('unlock', 1, true) then return 'Open' end
  if l:find('limited slip', 1, true) then return 'LSD' end
  if l:find('%f[%w]off%f[%W]') or l:find('disabled', 1, true) then return 'Off' end
  if l:find('^lock%s*%d') then return l:match('%d+') .. '%' end
  if l:find('^esc') and (l:find('enabled', 1, true) or l:find('%f[%w]on%f[%W]')) then return 'On' end
  if s:find('^tt%u') then s = s:sub(3) end
  s = s:gsub('%s*[Mm]ode$', ''):gsub('^%l', string.upper)
  return #s > 9 and (s:match('^[^%s]+') or s):sub(1, 9) or s
end

local function axle(text)
  text = text:lower()
  if text:find('front', 1, true) then return 'F' elseif text:find('rear', 1, true) then return 'R'
  elseif text:find('cent[er][er]') or text:find('middle', 1, true) or text:find('transfer', 1, true) or text:find('interaxle', 1, true) then return 'C' end
end

-- what a controller was built with: the line in the list of controllers and the section with its name
local function built(name)
  local a, b = nil, v and v.data and v.data[name]
  for _, c in pairs(v and v.data and v.data.controller or {}) do
    if type(c) == 'table' and (c.name or c.fileName) == name then a = c end
  end
  return type(a) == 'table' and a or {}, type(b) == 'table' and b or {}
end

local function countModes(name) -- which modes this controller can go through. nil = not known
  local seen, n, found = {}, 0, false
  local a, b = built(name)
  for _, part in ipairs({a, b}) do
    for key, value in pairs(part) do
      if type(key) == 'string' and key:sub(1, 12) == 'enabledModes' and type(value) == 'table' then
        found = true
        for _, mode in pairs(value) do if type(mode) == 'string' and not seen[mode] then seen[mode] = true n = n + 1 end end
      end
    end
  end
  return found and n or nil
end

local function add(order, id, name, state, tone, go) list[#list + 1] = {order = order, id = id, name = name, state = state, tone = tone or '', go = go} end

local function modes(c) -- one controller 'driveModes': ESC with its steps, or a lock, or the transfer case
  local key = c.getCurrentDriveModeKey and c.getCurrentDriveModeKey()
  local mode = key and c.getDriveModeData(key)
  if not mode or (countModes(c.name) or 2) < 2 then return end
  local a, b = built(c.name)
  local text = table.concat({tostring(c.name), tostring(b.uiName or a.uiName or ''), tostring(b.quickAccessTitle or a.quickAccessTitle or '')}, ' ')
  local l, state, go = text:lower(), M.short(mode.name), function() c.nextDriveMode() end
  if l:find('splitter', 1, true) then return end -- gears of a truck, no switch for us
  if l:find('transfercase', 1, true) or l:find('4wd', 1, true) then return add(3, 'dm:' .. c.name, 'DRIVE', state, (state == '2WD' or state == 'High') and '' or 'on', go) end
  if l:find('range', 1, true) then return add(4, 'dm:' .. c.name, 'RANGE', state, state:find('^Low') and 'on' or '', go) end
  if l:find('lock', 1, true) or l:find('diff', 1, true) then
    local first = b.defaultMode or a.defaultMode
    return add(5, 'dm:' .. c.name, 'DIFF ' .. (axle(text) or 'C'), state, (state == 'Locked' or first and key ~= first) and 'on' or '', go)
  end
  local esc = l:find('esc', 1, true) or l:find('dse', 1, true)
  for _, s in pairs(mode.settings or {}) do
    local n = type(s) == 'table' and s.controllerName
    if n == 'tractionControl' or n == 'yawControl' or n == 'esc' then esc = true end
  end
  add(esc and 1 or 8, 'dm:' .. c.name, esc and 'ESC' or 'MODE', state, esc and state == 'Off' and 'off' or '', go)
end

local function byName(a, b) return tostring(a.name) < tostring(b.name) end

local function devices() -- what the powertrain itself can switch, unless a controller above does it
  local groups, order, taken = {}, {}, {}
  for _, c in ipairs(list) do taken[c.name] = true end
  local all = {}
  for _, d in pairs(powertrain.getDevices() or {}) do all[#all + 1] = d end
  table.sort(all, byName)
  for _, d in ipairs(all) do
    if type(d.availableModes) == 'table' and #d.availableModes > 1 and d.uiSimpleModeControl and not d.isPhysicallyDisconnected and not d.isBroken then
      local place, name, rank = axle(tostring(d.uiName or '') .. ' ' .. tostring(d.name or ''))
      if d.type == 'differential' then name, rank = 'DIFF ' .. (place or 'C'), 5
      elseif d.type == 'rangeBox' then name, rank = 'RANGE', 4
      elseif d.type == 'shaft' then
        if d.connectedWheel then name, rank = 'HUBS', 6 else name, rank = 'DRIVE', 3 end
      end
      if name and not taken[name] then
        local g = groups[name]
        if not g then g = {name = name, rank = rank} groups[name] = g order[#order + 1] = g end
        g[#g + 1] = d
      end
    end
  end
  for _, g in ipairs(order) do
    local d, state, tone = g[1], nil, ''
    state = MODE[d.mode] or M.short(d.mode)
    if d.type == 'differential' then tone = d.mode == 'locked' and 'on' or ''
    elseif d.type == 'rangeBox' then tone = d.mode == 'low' and 'on' or ''
    elseif g.name == 'DRIVE' then state, tone = d.mode == 'connected' and '4WD' or '2WD', d.mode == 'connected' and 'on' or ''
    else tone = d.mode ~= d.defaultMode and 'on' or '' end
    add(g.rank, 'pt:' .. g.name, g.name, state, tone, function()
      local want = d.availableModes[1]
      for i, mode in ipairs(d.availableModes) do if mode == d.mode then want = d.availableModes[i + 1] or d.availableModes[1] end end
      for _, e in ipairs(g) do powertrain.setDeviceMode(e.name, want) end -- both hubs of an axle together
    end)
  end
end

local function brakes()
  local has = false
  for _, w in pairs(wheels and wheels.wheelRotators or {}) do if w.hasABS then has = true end end
  if not has or not wheels.toggleABSBehavior then return end
  local works = electrics.values.hasABS and true or false -- the game keeps this one up to date
  add(2, 'abs', 'ABS', works and 'On' or 'Off', works and '' or 'off', function() wheels.toggleABSBehavior() end)
end

local function launch(c)
  local s = c.getState and c.getState()
  local yes = s and s[c.name .. '_enabled']
  if yes == nil then return end
  add(7, 'launch', 'LAUNCH', yes and 'On' or 'Off', yes and 'on' or '', function() c.toggleTwoStep() end)
end

local broken = {}
local function safely(what, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok and not broken[what] then broken[what] = true log('E', 'beamforspeed_controls', what .. ' failed: ' .. tostring(err)) end
end

local function look()
  list = {}
  local esc
  for _, c in pairs(controller.getAllControllers() or {}) do
    if c.typeName == 'driveModes' then safely('A drive mode', modes, c)
    elseif c.typeName == 'twoStepLaunch' then safely('The launch control', launch, c)
    elseif c.typeName == 'esc' then esc = c end
  end
  local has = {}
  for _, c in ipairs(list) do has[c.name] = true end
  if esc and not has.ESC then
    safely('The ESC', function()
      local now = esc.getCurrentConfigData and esc.getCurrentConfigData()
      if not now then return end -- this car has none
      local state = M.short(now.name)
      add(1, 'esc', 'ESC', state, state == 'Off' and 'off' or '', function() esc.toggleESCMode() end)
    end)
  end
  safely('The ABS', brakes)
  safely('The powertrain', devices)
  table.sort(list, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.id < b.id end)
  local diffs, one = 0, nil
  for _, c in ipairs(list) do if c.name:find('^DIFF') then diffs, one = diffs + 1, c end end
  if diffs == 1 then one.name = 'DIFF' end
end

local function tell()
  local parts = {}
  for i, c in ipairs(list) do parts[i] = string.format('{id=%q,name=%q,state=%q,tone=%q}', c.id, c.name, c.state, c.tone) end
  local text = table.concat(parts, ',')
  if text == sent then return end
  sent = text
  obj:queueGameEngineLua(string.format('if beamforspeed_main and beamforspeed_main.cockpit then beamforspeed_main.cockpit.heard(%d,{%s}) end', obj:getId(), text))
end

-- the game side is there. again: it does not know anything yet
function M.hello(again)
  on, heard = true, 0
  if again then sent, lookIn = nil, 0 end
end

function M.next(id) -- the next step of this switch
  look()
  for _, c in ipairs(list) do
    if c.id == id then
      safely('Switching ' .. c.name, c.go)
      look()
      tell()
      return true
    end
  end
  sent = nil tell() -- the car has changed meanwhile: say what it has now
  return false
end

function M.updateGFX(dt)
  if not on then return end
  heard, lookIn = heard + dt, lookIn - dt
  if heard > QUIET then on = false return end
  if lookIn > 0 then return end
  lookIn = LOOK
  look()
  tell()
end

M.onReset = function() lookIn = 0 end
M.list = function() return list end

return M
