-- Follows a police chase from outside and notices how it ends. Nothing in the police files has to know about this mode.
-- Plain tables only and no game calls, so it can be tested outside BeamNG.

local M = {}

function M.new() return {on = false, heat = 0, time = 0, caught = false, unseen = 0, suspect = nil} end

-- state, message: from policecommand_boxTest.getState(). chase, team: from getChase(). car: the id of the player's car.
-- Returns 'started', 'escaped', 'busted', 'fined' (stopped for a traffic fine), 'over' or nil.
function M.update(w, state, message, chase, team, car, dt)
  local suspect = chase and chase.suspect
  if state == 'run' and chase and suspect then
    local started
    if not w.on then
      if suspect.id ~= car then return end -- an AI driver flees, or a test: not our business
      w.on, w.heat, w.time, w.caught, w.suspect, started = true, 0, 0, false, suspect.id, 'started'
    end
    w.suspect = suspect.id
    w.time = w.time + dt
    w.unseen = chase.unseen or 0
    if chase.heat then w.heat = math.max(w.heat, chase.heat.level or 0) end
    if team and team.caught and not w.caught then
      w.caught = true
      -- they caught a car the player is not in any more: that is a way to get away
      return car ~= suspect.id and 'escaped' or 'busted'
    end
    return started
  end
  if w.on and state ~= 'run' then
    local told = w.caught
    w.on, w.caught, w.unseen = false, false, 0
    if told then return end
    if message and message:find('Fined.', 1, true) == 1 then return 'fined' end
    return message and message:find('You got away', 1, true) and 'escaped' or 'over'
  end
end

return M
