-- The phone of the player: a short list that comes up at the bottom of the screen (drawn by the display, hud.phone).
-- Its key opens and closes it. While it is open the action key works it: a tap goes to the next row, holding it takes the row.
-- What the rows do is in main.lua, which gives it to start() as `o`, so this can be tested without the game:
--   o.free() freeplay?  o.rules() 'arcade', 'realistic' or nil  o.chased()  o.busy() -> why nothing can be done now, or nil  o.car() -> in a car?
--   o.mechanic() -> price, name of the garage or nil  o.call(price)  o.place(kind) -> m to the nearest or nil  o.lead(kind)
--   o.racer() -> x, y, z, m or nil  o.guide(x, y, z, name)  o.guiding() -> what the directions lead to now
--   o.wanted(heat)  o.cars()  o.map()  o.say(text, tone)  o.ear(name)

local M = {}

local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')

local HOLD = 0.35     -- s the key is held to take a row
local TAP = 0.22
local AWAY = 12       -- s without a key until it goes away by itself
local AGAIN = 4       -- s between two looks where the racer has got to

local o, rows, at, open, page, idle, down, held, done, racing, againIn
local out = {title = '', rows = {}, at = 1, time = '', n = 0, hold = 0}

local function clock() return os.date('%H:%M') end
local function metres(m) return m and (m >= 950 and string.format('%.1f km', m / 1000) or string.format('%d m', math.floor(m / 10 + 0.5) * 10)) or 'None on this map' end

local function lead(kind, icon, text)
  local m = o.place(kind)
  return {id = kind, icon = icon, text = text, note = metres(m), off = not m, run = function() o.lead(kind) return true end}
end

local function first()
  local chased, busy, list = o.chased(), o.busy(), {}
  local function add(r) if busy and not r.close then r.off, r.note = true, busy end list[#list + 1] = r end
  local price, garage = o.mechanic()
  local no = not o.car() and 'You are not in a car' or not garage and 'No garage on this map' or chased and 'Lose the police first' or nil
  add({id = 'mechanic', icon = 'mechanic', text = 'Call the mechanic', note = no or wallet.text(price or 0) .. ', repairs it at the garage', off = no ~= nil,
    run = function() o.call(price) return true end})
  add(lead('repair', 'garage', 'Way to a garage'))
  add(lead('fuel', 'fuel', 'Way to a gas station'))
  local _, _, _, m = o.racer()
  add({id = 'race', icon = 'race', text = 'Find a racer', note = chased and 'Lose the police first' or m and metres(m) or 'Nobody around', off = chased or not m,
    run = function() racing, againIn = true, 0 return true end})
  if o.free() then
    add({id = 'police', icon = 'police', text = 'Start a chase', note = chased and 'They are after you' or 'Pick the heat', off = chased, run = function() M.go('police') end})
    if o.rules() ~= 'realistic' then add({id = 'car', icon = 'car', text = 'Another car', note = chased and 'Lose the police first' or 'Any car you have', off = chased, run = function() o.cars() return true end}) end
  end
  if o.crew then add({id = 'crew', icon = 'phone', text = 'Call the crew', note = o.crewNote and o.crewNote() or nil, run = function() M.go('crew') end}) end
  if o.rivals and o.rivals() then add({id = 'rivals', icon = 'race', text = 'Rivals', note = chased and 'Lose the police first' or o.rivals(), off = chased, run = function() o.openRivals() return true end}) end
  add({id = 'map', icon = 'map', text = 'Map', run = function() o.map() return true end})
  add({id = 'close', icon = 'close', text = 'Put it away', close = true, run = function() return true end})
  return list
end

local function police()
  local list = {}
  for _, heat in ipairs({3, 5, 7, 10}) do
    list[#list + 1] = {id = 'heat' .. heat, icon = 'police', text = 'Heat ' .. heat, note = heat == 3 and 'Roadblocks' or heat == 5 and 'Spike strips' or heat == 7 and 'Up to 10 cars' or 'Everything they have',
      run = function() o.wanted(heat) return true end}
  end
  list[#list + 1] = {id = 'back', icon = 'close', text = 'Back', close = true, run = function() M.go('first') end}
  return list
end

local function crew()
  local list = o.crew()
  list[#list + 1] = {id = 'choose', icon = 'plus', text = 'Choose the crew', note = o.chased() and 'Lose the police first' or 'Who comes along', off = o.chased(), run = function() o.chooseCrew() return true end}
  list[#list + 1] = {id = 'back', icon = 'close', text = 'Back', close = true, run = function() M.go('first') end}
  return list
end

local function fill(keep)
  rows = page == 'police' and police() or page == 'crew' and crew() or first()
  if not keep or not rows[at] then at = 1 end
  for i = 0, #rows - 1 do -- the first one from here on that can be taken
    local n = (at + i - 1) % #rows + 1
    if not rows[n].off then at = n break end
  end
  for i = 1, #rows do
    local r = out.rows[i] or {}
    out.rows[i] = r
    r.text, r.note, r.icon, r.off = rows[i].text, rows[i].note, rows[i].icon, rows[i].off or false
  end
  for i = #out.rows, #rows + 1, -1 do out.rows[i] = nil end
  out.title, out.at, out.time, out.n = page == 'police' and 'Police' or page == 'crew' and 'Crew' or 'Phone', at, clock(), out.n + 1
end

function M.go(name) page, at = name, 1 fill() end

function M.start(services) o, open, racing, down = services, false, false, false end
function M.stop() open, racing, o = false, false, nil end
function M.isOpen() return open or false end

function M.close()
  if not open then return end
  open, down = false, false
  if o then o.ear('phone_close') end
end

function M.press() -- the key of the phone
  if not o then return end
  if open then return M.close() end
  open, idle, down, done, held = true, 0, false, true, 0
  M.go('first')
  o.ear('phone_open')
end

local function take()
  local r = rows[at]
  if not r or r.off then return end
  if r.run() then M.close() end
end

-- the action key. Returns true when it was for the phone
function M.key(yes)
  if not open then return false end
  idle = 0
  if yes then down, held, done = true, 0, false return true end
  if down and not done and held < TAP then
    for _ = 1, #rows do at = at % #rows + 1 if not rows[at].off then break end end
    out.at = at
    o.ear('phone_key')
  end
  down = false
  return true
end

function M.update(dt)
  if not o then return end
  if racing then
    againIn = againIn - dt
    if againIn <= 0 then
      againIn = AGAIN
      local x, y, z, m = o.racer()
      local now = o.guiding()
      if not x or o.chased() or m < 60 or M.led and now ~= 'A racer' then
        if now == 'A racer' then o.guide(nil) end
        if m and m < 60 then o.say('There they are. Drive beside them and tap the action key', 'info') elseif not x then o.say('The racer is gone', 'info') end
        racing, M.led = false, nil
      else o.guide(x, y, z, 'A racer') M.led = true end
    end
  end
  if not open then return end
  idle = down and 0 or idle + dt
  if idle > AWAY then return M.close() end
  if down and not done then
    held = held + dt
    if held >= TAP + HOLD then done = true take() end
  end
  out.hold = down and not done and math.min(1, math.max(0, (held - TAP) / HOLD)) or 0
  if open and not down then
    M.freshIn = (M.freshIn or 0) - dt
    if M.freshIn <= 0 then M.freshIn = 0.5 fill(true) end -- distances, and what can be done now
  end
end

function M.fields() return open and out or nil end

return M
