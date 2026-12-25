-- What the player may do besides driving. mode: 'career' or 'freeplay'. rules: 'arcade' (everything) or 'realistic' (no setting back, no teleports,
-- no taking of other cars, no grabbing). It uses the game's own list of blocked keys, and takes only its own entry out again.

local M = {mode = 'career', rules = nil}

local NAME = 'beamforspeed_realistic'
local GROUPS = {'vehicleTeleporting', 'resetPhysics', 'vehicleMenues', 'physicsControls', 'vehicleSwitching', 'funStuff', 'aiControls'}

local blocked = false

local function block(yes)
  local f = core_input_actionFilter
  if not f or yes == blocked then return end
  if yes then f.setGroup(NAME, f.createActionTemplate(GROUPS)) end
  f.addAction(0, NAME, yes)
  blocked = yes
end

function M.start(o)
  o = type(o) == 'table' and o or {}
  M.mode = o.mode == 'freeplay' and 'freeplay' or 'career'
  M.rules = (o.rules == 'realistic' or o.rules == 'arcade') and o.rules or nil
  block(M.rules == 'realistic')
end

-- while driving, from the pause menu
function M.change(rules)
  if rules ~= 'realistic' and rules ~= 'arcade' then return false end
  M.rules = rules
  block(rules == 'realistic')
  return true
end

function M.stop()
  block(false)
  M.mode, M.rules = 'career', nil
end

function M.free() return M.mode == 'freeplay' end
function M.strict() return M.rules == 'realistic' end

-- freeplay counts points: the same words, with points where there are still dollars in them (new texts use wallet.text)
function M.words(text)
  if M.mode ~= 'freeplay' or type(text) ~= 'string' or not text:find('$', 1, true) then return text end
  return (text:gsub('%$(%d[%d,]*)', function(n)
    local rest = n:match(',+$') or '' -- the comma after it belongs to the sentence
    n = n:gsub(',', '')
    local k
    repeat n, k = n:gsub('^(%d+)(%d%d%d)', '%1,%2') until k == 0
    return n .. ' pts' .. rest
  end))
end

return M
