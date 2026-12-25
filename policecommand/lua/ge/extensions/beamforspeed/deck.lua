-- The page with cards in a row: your cars, cars for sale, the crew, the rivals. One screen for all of them, drawn by
-- ui/modules/apps/BeamForSpeedDeck/deck.js. It must be the extension beamforspeed_deck, its page finds it by that name.
-- While it is open the game stands still. main.lua gives setup() the pages and says what an action does:
--   o.pages = {[name] = {make = function() -> what is on it (see deck.js), act = function(card, action) -> true, false or the name of another page, back = name}}
--   o.money() -> dollars   o.free() -> true in freeplay

local M = {}

local logTag = 'beamforspeed_deck'
local ROUTE, GROUP, GUARD, PAUSE = 'beamforspeed-deck', 'beamforspeed_deck', 'beamforspeedDeck', 'beamforspeed_deck'
local LATE, ANSWER = 5, 1.5     -- s until a screen that does not come counts as gone, and until one that does not answer lets go
local o, S = {}, nil

local function try(what, fn, ...)
  local ok, a = pcall(fn, ...)
  if ok then return a end
  log('E', logTag, what .. ': ' .. tostring(a))
end
local function send(kind, data) data.kind = kind guihooks.trigger('BeamForSpeedDeck', data) end

local function show(at)
  local p = S and o.pages and o.pages[S.page]
  local data = p and try('Making the page ' .. tostring(S.page), p.make)
  if not data then return false end
  data.page, data.money, data.free, data.unit, data.at, data.canBack = S.page, math.floor(o.money and o.money() or 0), o.free and o.free() or false, o.free and o.free() and 'points' or nil, at or data.at, p.back ~= nil
  S.data = data
  if S.up then send('page', data) end
  return true
end

-- Escape: the game keeps it for itself and goes back to the road. On a page that was opened from another one it means one step back, see tuning.lua
local function mayLeave(route, _, context)
  if not S or S.leaving or not S.up then return true end
  local to = tostring(context and context.routeName or route and route.name or '')
  if to ~= 'play' and to:sub(1, 5) ~= 'pause' and to ~= 'menu.careerPause' then return true end
  if S.asked and S.asked > ANSWER then return true end
  S.asked = S.asked or 0
  send('key', {name = 'back'})
  return false
end
local function lock()
  local ok, entry = pcall(function() return extensions.ui_router.getCurrent() end)
  local here = ok and type(entry) == 'table' and entry.resolved
  if type(here) ~= 'table' or here.name ~= ROUTE or S.locked == here then return end
  S.locked = here
  try('Keeping the page', function()
    local guards = require('ge/extensions/ui/router/managers/guardManager')
    guards.removeGuard(GUARD)
    guards.addGuard(GUARD, mayLeave)
    here.exitGuards = {GUARD}
  end)
end

function M.isOpen() return S ~= nil end
function M.page() return S and S.page end

function M.open(name, at)
  if S then S.page = name return show(at) end
  if not o.pages or not o.pages[name] or not getPlayerVehicle(0) then return false end
  S = {page = name, up = false, since = 0}
  if not show(at) then S = nil return false end
  try('Stopping the time', simTimeAuthority.pushPauseRequest, PAUSE)
  try('The keys', function()
    core_input_actionFilter.setGroup(GROUP, {'beamforspeed_nitrous', 'beamforspeed_action', 'beamforspeed_phone', 'beamforspeed_power', 'beamforspeed_nextPower', 'beamforspeed_control', 'beamforspeed_nextControl', 'beamforspeed_window', 'pause',
      'reset_physics', 'reset_all_physics', 'recover_vehicle', 'recover_vehicle_alt', 'recover_to_last_road', 'reload_vehicle', 'reload_all_vehicles', 'vehicle_selector', 'parts_selector',
      'switch_next_vehicle', 'switch_previous_vehicle', 'toggleWalkingMode', 'toggleBigMap', 'dropPlayerAtCamera', 'dropPlayerAtCameraNoReset', 'editorToggle'})
    core_input_actionFilter.addAction(0, GROUP, true)
  end)
  try('The screen', function() extensions.ui_router.navigate(ROUTE) end)
  return true
end

function M.close()
  local s = S
  if not s then return end
  s.leaving = true
  send('close', {})
  try('The keys', function() core_input_actionFilter.addAction(0, GROUP, false) end)
  if s.locked then try('Letting the page go', function() s.locked.exitGuards = nil require('ge/extensions/ui/router/managers/guardManager').removeGuard(GUARD) end) end
  S = nil
  try('The time goes on', simTimeAuthority.popPauseRequest, PAUSE)
  if not s.gone then try('The screen', function() extensions.ui_router.navigate('play') end) end
end

-- from the screen --------------------------------------------------------------------------------

function M.ready() if S then S.up, S.asked = true, nil if S.data then send('page', S.data) end end end
function M.heard() if S then S.asked = nil end end
function M.act(card, action)
  local p = S and o.pages[S.page]
  if not p then return end
  local answer = try('An action', p.act, card, action)
  if not S then return end -- it closed the page
  if type(answer) == 'string' then S.page = answer show() elseif answer then show(card) send('done', {card = card, action = action}) else send('no', {card = card}) end
end
function M.back()
  local p = S and o.pages[S.page]
  if not p then return end
  if p.back and S.page ~= p.back then S.page = p.back show() else M.close() end
end
function M.gone() if S and S.up and not S.leaving then S.gone = true M.close() end end -- another page was opened

function M.update(dtReal)
  if not S then return end
  lock()
  if S.asked then S.asked = S.asked + dtReal if S.asked > ANSWER * 2 then return M.close() end end
  if not S.up then
    S.since = S.since + dtReal
    if S.since > LATE then log('W', logTag, 'the screen did not come up') M.close() end
  end
end

M.onClientEndMission = function() if S then S.gone = true M.close() end end
M.onExtensionUnloaded = function() M.close() end
M.onSerialize = function() M.close() return {} end
function M.setup(options) o = options or {} end
M.test = function() return S end -- for dev_tests

return M
