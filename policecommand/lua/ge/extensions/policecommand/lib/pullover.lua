-- Heat 1 and 2: the police only want the driver to stop. Nobody touches the car. Stop, wait for the officer, pay the fine, drive on.
-- Drive on instead, and the heat goes up by itself.
-- Plain numbers only and no game calls, so it can be tested outside BeamNG.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local max, min = math.max, math.min

M.LEVEL = 2                 -- up to this heat
M.IGNORED, M.LEFT = 9, 11   -- heat points for not stopping, and for driving off while the officer walks up
local NEAR, BESIDE = 45, 22 -- m: near enough to count as stopped for them; near enough to get out
local PATIENCE, AGAIN = 9, 16 -- s of driving on right in front of them, the first time and later
local WALK = 6              -- s the officer needs

function M.new() return {phase = 'signal', part = 0, ignored = 0, asked = 0, time = 0} end

-- speed of the suspect in m/s; near: m to the nearest police car; seen: they can see it
-- Returns 'ignored' (it does not stop), 'left' (it stopped and drove off), 'done' (the fine is written) or nil
function M.update(p, speed, near, seen, dt)
  p.time = p.time + dt
  if p.phase == 'done' then return end
  if p.phase == 'stopped' then
    if speed > 3 or near > NEAR + 25 then
      local began = p.part > 0.1 and speed > 3
      p.phase, p.part, p.ignored = 'signal', 0, 0
      return began and 'left' or nil
    end
    if near < BESIDE and speed < 1 then p.part = min(1, p.part + dt / WALK) end
    if p.part >= 1 then p.phase = 'done' return 'done' end
    return
  end
  if speed < 0.8 and near < NEAR then
    p.still = (p.still or 0) + dt
    if p.still > 0.5 then p.phase, p.part, p.still = 'stopped', 0, 0 end
    return
  end
  p.still = 0
  if near < 70 and seen then
    p.asked = p.asked + dt
    p.ignored = speed > 9 and p.ignored + dt or max(0, p.ignored - 2 * dt) -- slowing down and looking for a place is fine
    if p.ignored > (p.again and AGAIN or PATIENCE) then
      p.ignored, p.again = 0, true
      return 'ignored'
    end
  end
end

return M
