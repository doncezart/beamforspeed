-- The loading screen of Beam for Speed: it covers the picture while the traffic and the police cars are made (10 to 60 s, the game stutters all
-- that time). The picture itself is ui/modules/apps/BeamForSpeedHud/loading.js. We bring our own instead of the game's (core_gamestate,
-- ui_fadeScreen): that one belongs to loading a map, has no steps, ends by going to a menu page, and somebody else's request can end it.
--
-- It has to be the extension beamforspeed_loading (only so the game calls its hooks): extensions.load('beamforspeed_loading').
-- With require it works too, show() then loads the extension itself and hands everything on to it.
--
--   M.show(title, o)          up now. o may be missing: {image = '/levels/x/preview.jpg', tips = {'...'}}
--   M.set(part, text, steps)  part 0..1 (never runs backwards), what is being made now, steps = {{text = '', state = 'done'|'now'|'next'}}
--   M.hide()                  away, the keys are back at once and the picture fades in
--   M.isUp()                  false also after it had to give up by itself, M.why() then says why
--   M.covered()               true when the picture is really covered: wait for it (or for isUp() to be false) before the first car is made
--
-- It must never get stuck. Whatever happens, close() is the one way out, and it gives back keys, car and sound. It is taken when the display does not
-- answer, after LONGEST in all, when the map or Lua goes away. What could not be given back is tried again. The page has its own clock as well.

local M = {}
local logTag = 'beamforspeed_loading'

local FIRST, SILENT = 5, 10     -- s the page has for its first answer, and later on: while cars are made it may need longer
local FRAMES = 10               -- and so many frames: one frame can take seconds, and an answer only comes in between two
local LONGEST = 300             -- s in all
local OPAQUE = 0.35             -- s from the first answer until nothing shines through
local ALIVE, TIP = 0.5, 9       -- s between two messages when nothing changes, s a tip stays
local GROUP = 'beamForSpeedLoading'
local KEEP = {quit = true, toggle_fullscreen = true, cefdev_reload_ui = true, cefdev_console_toggle = true, lua_reload = true, toggleConsoleNG = true, doScreenShot = true}
-- only if the game does not tell us its actions
local FALLBACK = {'accelerate', 'brake', 'accelerate_brake', 'steer_left', 'steer_right', 'steering', 'clutch', 'parkingbrake', 'shiftUp', 'shiftDown', 'reset_physics', 'reset_all_physics', 'recover_vehicle',
  'recover_vehicle_alt', 'recover_to_last_road', 'reload_vehicle', 'vehicle_selector', 'parts_selector', 'switch_next_vehicle', 'switch_previous_vehicle', 'toggleWalkingMode', 'toggleCamera', 'toggleBigMap',
  'toggleMenues', 'pause', 'photomode', 'editorToggle', 'beamforspeed_nitrous', 'beamforspeed_action', 'beamforspeed_power', 'beamforspeed_nextPower', 'beamforspeed_control', 'beamforspeed_nextControl', 'beamforspeed_window'}

M.TIPS = {
  'Patrol cars are normal traffic until they see you break a law.',
  'At heat 1 and 2 the police do not touch you. Pull over and it only costs a fine.',
  'Follow a racer closely and drive like one. That is how you ask for a race.',
  'Drifts, jumps and near misses fill your nitrous and pay a little money.',
  'A weak car against a strong one: win that race and the prize is much bigger.',
  'If you hit another driver and leave, they can call the police.',
  'Nobody sees you and nobody follows you: that is when you should hide.',
  'Broken car? You can repair only the tires if that is all you can pay for.',
  'Oil and smoke work best just before a corner.',
  'A grappler on your wheel tears off. Do what the display at the bottom says.',
  'Spike strips always leave a way past. Look for the gap early.',
  'Small red triangles around the picture are police cars. Bigger means closer.',
  'Tap the action key on the road for directions to gas, repairs and jobs.',
}

-- In freeplay there is no money, so nothing about prices and prizes
M.FREE_TIPS = {}
for _, t in ipairs(M.TIPS) do if not t:find('money') and not t:find('prize') and not t:find('costs') and not t:find('pay') and not t:find('jobs') then M.FREE_TIPS[#M.FREE_TIPS + 1] = t end end
for _, t in ipairs({'Pull over at heat 1 or 2 and the police let you go.', 'Pick another car in the pause menu whenever you like.', 'Drifts, jumps and near misses fill your nitrous.'}) do M.FREE_TIPS[#M.FREE_TIPS + 1] = t end
M.REALISTIC_TIP = 'Realistic rules: no resets. If your car is broken, call the mechanic.'

local clock = os.clockhp or os.clock
local up                        -- all about the screen that is up, or nil
local owed = {}                 -- what still has to be given back: name -> function
local owedIn, owedTries = 0, 0
local bye, byeIn = 0, 0         -- how many more times the page is told that it is over
local fresh = true              -- nothing was cleaned up yet after loading this file
local last                      -- why the last one closed
local told = {}

local function try(what, fn, ...)
  local ok, r = pcall(fn, ...)
  if ok then return true, r end
  if not told[what] then
    told[what] = true
    log('W', logTag, what .. ' failed: ' .. tostring(r))
  end
  return false
end

local function other() -- the extension, when this table is only a copy somebody got with require
  local e = rawget(_G, logTag)
  return type(e) == 'table' and e ~= M and type(e.show) == 'function' and e or nil
end

---------------------------------------------------------------------------------------------------
-- What is taken from the player, and how it goes back
---------------------------------------------------------------------------------------------------

local function giveBack() -- all that is owed. What fails stays on the list
  for name, fn in pairs(owed) do
    if try('Giving back ' .. name, fn) then owed[name] = nil end
  end
  owedIn = 0.5
end

local function freeKeys() core_input_actionFilter.addAction(0, GROUP, false) end

local function takeKeys()
  owed.keys = freeKeys -- first, so that half a success is given back too
  try('Blocking the keys', function()
    local ok, all = pcall(function() return core_input_actions.getActiveActions() end)
    local list = {}
    if ok and type(all) == 'table' then
      for name in pairs(all) do if not KEEP[name] and not tostring(name):find('^customModifier') then list[#list + 1] = name end end
    end
    core_input_actionFilter.setGroup(GROUP, #list > 0 and list or FALLBACK)
    core_input_actionFilter.addAction(0, GROUP, true)
  end)
end

local function command(id, text)
  local veh = getObjectByID(id)
  if veh then veh:queueLuaCommand(text) end
end

local function holdCar() -- or it rolls down the hill, or drives on with the throttle that was down when the keys were taken
  local veh = getPlayerVehicle(0)
  local id = veh and veh:getID()
  if not id or up.cars[id] then return end
  up.cars[id] = true
  local cars = up.cars
  owed.car = function()
    for car in pairs(cars) do command(car, 'if controller and controller.setFreeze then controller.setFreeze(0) end') end
  end
  command(id, 'if input and input.event then input.event("throttle",0,1) input.event("brake",0,1) input.event("clutch",0,1) end if controller and controller.setFreeze then controller.setFreeze(1) end')
end

local function sound(quiet) SFXSystem.setGlobalParameter('g_FadeTimeMS', 700) SFXSystem.setGlobalParameter('g_GameLoading', quiet and 1 or 0) end
local function soundBack()
  if core_gamestate and core_gamestate.loading and core_gamestate.loading() then return end -- a map is loading: the game does it when it is done
  sound(false)
end

---------------------------------------------------------------------------------------------------
-- Talking to the page
---------------------------------------------------------------------------------------------------

local message, OVER = {on = true}, {on = false} -- the whole state every time: a page that was made anew needs nothing else
local function send()
  local t = clock()
  up.n, up.sent, up.dirty = up.n + 1, t, false
  message.n, message.title, message.part, message.text, message.steps, message.tip, message.image = up.n, up.title, up.part, up.text, up.steps, up.tip, up.image
  try('Telling the display', guihooks.trigger, 'BeamForSpeedLoading', message)
end
local function sendOver() try('Telling the display', guihooks.trigger, 'BeamForSpeedLoading', OVER) end

local function close(why, trouble)
  last = why
  if not up then return end
  local s = up
  up = nil -- before anything that could throw or call us again
  if trouble then log('W', logTag, 'The loading screen closed by itself after ' .. math.floor(clock() - s.from) .. ' s: ' .. why) end
  owedTries = 0
  giveBack()
  bye, byeIn = 4, 0.4
  sendOver()
end

-- 'freeplay' or 'career' and 'arcade' or 'realistic', or nil when the mode was started without the title screen
local function mode()
  local c = rawget(_G, 'beamforspeed_career')
  if type(c) ~= 'table' or type(c.mode) ~= 'function' then return end
  local ok, m, r = pcall(c.mode)
  if ok then return m, r end
end

local function levelPicture()
  local ok, path = pcall(function()
    local level = core_levels.getLevelByName(getCurrentLevelIdentifier())
    return level and type(level.previews) == 'table' and level.previews[1]
  end)
  return ok and type(path) == 'string' and path ~= '' and (path:sub(1, 1) == '/' and path or '/' .. path) or nil
end

---------------------------------------------------------------------------------------------------
-- For the others
---------------------------------------------------------------------------------------------------

function M.show(title, o)
  local e = other()
  if not e and rawget(_G, logTag) == nil and extensions and extensions.load then
    try('Loading the extension', extensions.load, logTag)
    e = other()
  end
  if e then return e.show(title, o) end
  o = type(o) == 'table' and o or {}
  title = title and tostring(title) or ''
  local now, rules = mode()
  if title == '' or title == 'Beam for Speed' then title = now == 'freeplay' and 'Freeplay' or now == 'career' and 'Career' or 'Building the city' end
  if up then up.title = title send() return true end -- a second call only changes the title: the clocks go on
  local t = clock()
  local tips = type(o.tips) == 'table' and #o.tips > 0 and o.tips or now == 'freeplay' and M.FREE_TIPS or M.TIPS
  up = {title = title, part = 0, text = '', steps = {}, image = o.image or levelPicture() or '/ui/modules/apps/BeamForSpeedStyle/pictures/chase.jpg', tips = tips, tipAt = math.random(#tips), tipSince = t,
    n = 0, from = t, heard = t, frames = 0, sent = t, cars = {}}
  up.tip = rules == 'realistic' and M.REALISTIC_TIP or tostring(tips[up.tipAt])
  last, bye, told = nil, 0, {}
  takeKeys()
  try('Holding the car', holdCar)
  try('Letting go of the nitrous', function() if beamforspeed_main and beamforspeed_main.nitro then beamforspeed_main.nitro(false) end end) -- a key that was down does not come up any more
  owed.sound = soundBack
  try('Turning the sound down', sound, true)
  send()
  return true
end

local function words(v) return v ~= nil and tostring(v) or '' end
function M.set(part, text, steps)
  local e = other()
  if e then return e.set(part, text, steps) end
  if not up then return end
  local now = false
  part = tonumber(part)
  if part and part == part and part > up.part then up.part = math.min(1, part) up.dirty = true end
  if text ~= nil and words(text) ~= up.text then up.text = words(text) now = true end
  if type(steps) == 'table' then -- our own copy: the caller may use his table again
    for i = 1, math.max(#steps, #up.steps) do
      local s, own = steps[i], up.steps[i]
      if not s then up.steps[i] = nil now = true
      else
        local name, state = type(s) == 'table' and words(s.text or s[1]) or words(s), type(s) == 'table' and (s.state or s[2]) or 'next'
        if state ~= 'done' and state ~= 'now' then state = 'next' end
        if not own or own.text ~= name or own.state ~= state then up.steps[i] = {text = name, state = state} now = true end
      end
    end
  end
  if now then send() end -- right away: the next thing that happens may be a frame of three seconds
end

function M.hide()
  local e = other()
  if e then return e.hide() end
  close('done')
end
function M.isUp()
  local e = other()
  if e then return e.isUp() end
  return up ~= nil
end
function M.covered()
  local e = other()
  if e then return e.covered() end
  return up ~= nil and up.first ~= nil and clock() - up.first > OPAQUE
end
function M.why()
  local e = other()
  if e then return e.why() end
  return last
end

function M.heard(n) -- the page answers every message
  if not up then return sendOver() end -- it still shows something that is over
  if tonumber(n) and tonumber(n) > up.n then return end
  local t = clock()
  up.heard, up.frames, up.first = t, 0, up.first or t
end

---------------------------------------------------------------------------------------------------
-- What the game calls
---------------------------------------------------------------------------------------------------

local function frame(dt)
  if fresh then -- Lua was loaded anew while the screen was up: the game keeps the blocked keys over that, and the page its picture
    fresh = false
    if not up then
      try('Cleaning up', function() if core_input_actionFilter.getGroup(GROUP) then freeKeys() end end)
      sendOver()
    end
  end
  if next(owed) and not up then
    owedIn = owedIn - dt
    if owedIn <= 0 then
      owedTries = owedTries + 1
      giveBack()
      if owedTries >= 20 then log('E', logTag, 'Giving up on giving back: ' .. tostring(next(owed))) owed = {} end
    end
  end
  if bye > 0 then
    byeIn = byeIn - dt
    if byeIn <= 0 then bye, byeIn = bye - 1, 0.5 sendOver() end
  end
  if not up then return end
  local t = clock()
  up.frames = up.frames + 1
  if t - up.from > LONGEST then return close('it took too long', true) end
  if t - up.heard > (up.first and SILENT or FIRST) and up.frames >= FRAMES then return close('the display does not answer', true) end
  if t - up.tipSince > TIP then
    up.tipSince, up.tipAt = t, up.tipAt % #up.tips + 1
    up.tip, up.dirty = tostring(up.tips[up.tipAt]), true
  end
  if t - up.sent > ALIVE or up.dirty and t - up.sent > 0.1 then
    try('Holding the car', holdCar) -- it may be another one by now
    send()
  end
end

function M.onUpdate(dtReal)
  if other() then return end
  local ok, err = pcall(frame, tonumber(dtReal) or 0)
  if not ok then
    try('The screen', error, err)
    close('an error', true)
  end
end

local function again(id) if up and up.cars[id] then up.cars[id] = nil try('Holding the car', holdCar) end end -- the car was made anew and stands there without our brake
M.onVehicleSpawned, M.onVehicleResetted = again, again
M.onUIInitialised = function() if up then send() end end -- the page is new
M.onClientEndMission = function() close('the map is closing', up ~= nil) end
M.onExtensionUnloaded = function() close('the extension is unloaded', up ~= nil) end
M.onSerialize = function() close('Lua is loaded anew', up ~= nil) return {} end

M.test = function() return up, owed end -- for dev_tests

return M
