-- The radar detector: beeps that come quicker the nearer a police car is, like a parking sensor. The same sound when a speed gun points
-- at the car, and there is something to see as long as one is near (detector.show): a patrol that drives about has no speed gun, its sign on the circle flashes instead.
-- Silent as long as he drives properly. Numbers only, no game calls.
--
--   detector.see(d, kind, dist, reach, left, text, quiet)   what there is right now: 'patrol', 'gun' = a speed gun stands there, 'laser' = it measures him; nil: nothing.
--                                                    quiet: he drives properly, only to be seen. A few times a second
--   detector.clear(d, text)                          the speed gun is done with him: that stays there for a moment
--   local sound = detector.update(d, dt)             the sound that is due now, or nil
--   detector.show(d, speed, limit)                   for the display, nil: off

local M = {}

local max, min, floor = math.max, math.min, math.floor

M.REACH = 300               -- m: from here on it answers to a patrol
M.RIGHT = 35                -- m: as near as it gets
M.SLOW, M.QUICK = 1.0, 0.15 -- s from beep to beep, far away and close
M.LEAST = 0.24              -- s: as long as the sound is, never quicker
M.WAKE, M.HOLD = 0.3, 1.0   -- s until it answers, and until it is quiet again: a tree in between does not switch it off
M.PACE = 4                  -- how quickly the level follows, per s
M.STAYS = 2.5               -- s: how it went with the speed gun stays to be read
M.SOUND = 'detector_laser' -- the only one

function M.new() return {on = false, level = 0, want = 0, there = 0, away = 0, next = 0, out = {}} end

function M.levelOf(dist, reach) return max(0, min(1, 1 - (dist - M.RIGHT) / max(1, (reach or M.REACH) - M.RIGHT))) end
function M.gap(level) return M.SLOW * (M.QUICK / M.SLOW) ^ level end

function M.see(d, kind, dist, reach, left, text, quiet)
  d.found = kind ~= nil
  d.quiet = quiet and true or false
  d.left = kind == 'laser' and left or nil
  if not kind then return end
  if d.kind ~= kind then d.kind, d.next = kind, min(d.next, 0.05) end
  d.text = text
  d.want = M.levelOf(dist, reach)
  if left then d.want = max(d.want, min(0.94, 1 - left / 4)) end -- the time runs out: quicker as well, wherever he is
end

function M.clear(d, text) d.done, d.doneFor = text, M.STAYS end

function M.off(d) d.on, d.found, d.there, d.away, d.level, d.next, d.left, d.kind, d.done = false, false, 0, 0, 0, 0, nil, nil, nil end

function M.update(d, dt)
  if d.done then
    d.doneFor = d.doneFor - dt
    if d.doneFor <= 0 or d.found and d.kind == 'laser' then d.done = nil end
  end
  if d.found then d.there, d.away = d.there + dt, 0 else d.away = d.away + dt if not d.on or d.away > M.HOLD then d.there = 0 end end
  if not d.on then
    if not d.found or d.there < M.WAKE and d.kind ~= 'laser' then return end
    d.on, d.level, d.next = true, d.want, 0
  elseif d.away > M.HOLD and not d.done then return M.off(d) end
  d.level = d.level + (d.want - d.level) * min(1, dt * M.PACE)
  if d.left then d.left = max(0, d.left - dt) end
  d.next = d.next - dt
  if d.next > 0 then return end
  d.next = max(M.LEAST, M.gap(d.level))
  if d.quiet or d.done and not d.found then return end
  return M.SOUND
end

-- It beeps for a patrol: how near he is, 0 to 1. nil: silent
function M.beeps(d) return d.on and d.kind == 'patrol' and floor(d.level * 20 + 0.5) / 20 or nil end

-- The speed gun and nothing else, from when it comes in sight until he is past it. speed and limit in m/s; the same table every time
function M.show(d, speed, limit)
  if not d.on or d.kind ~= 'laser' and d.kind ~= 'gun' and not d.done then return end
  local o = d.out
  o.kind, o.level, o.left, o.text = 'laser', floor(d.level * 100 + 0.5) / 100, not d.done and d.left and floor(d.left * 10 + 0.5) / 10 or nil, d.done or d.text
  o.calm = (d.done or d.kind == 'gun' and d.quiet) and true or nil -- nothing to be afraid of right now
  o.speed, o.limit = floor((speed or 0) * 3.6 + 0.5), limit and floor(limit * 3.6 + 0.5) or nil
  return o
end

return M
