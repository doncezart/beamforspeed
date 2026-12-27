-- Watches the frame rate. When the computer cannot keep up there are fewer cars for a while, first of all those nobody misses; when there is
-- room again they come back. Nobody vanishes in sight: the others only read M.ease (0 = everything, 3 = as few as possible) and let it thin out.
-- Plain maths and no game calls.

local M = {}
if jit then jit.off(true, true) end

M.SLOW, M.FAST = 41, 48 -- frames per second: below SLOW something has to go, above FAST something may come back
M.VERY_SLOW = 31        -- two steps at once
M.WINDOW = 2            -- s: measured over so long
M.WAIT = 6              -- s until a step is felt: no other one before that
M.BACK = 9              -- s it has to run well before a step back; twice as long each time that turned out to be too much
M.LONGEST = 120         -- s of that at most. It is forgotten step by step when a step back was fine for a minute
M.START = 15            -- s after the loading screen that do not count: everything is still settling
M.MOST = 3

M.TRAFFIC = {[0] = 1, 0.9, 0.8, 0.68} -- share of the traffic. A copy costs little, real cars are what is expensive: mostReal() in traffic.lua
M.POLICE = {[0] = 0, 8, 6, 5}          -- police cars awake in a chase at most, wrecks and all. 0 = as many as the heat says

function M.new() return {ease = 0, frames = 0, time = 0, wait = M.START, slow = 0, good = 0, back = M.BACK, since = 1e9, minute = 0, all = 0, worst = 999, was = 0} end

-- What holds the frame rate back on purpose, as the game reports it: true when the player is in another window (the game then runs at 30), and the limit he has set, or nil
function M.held(why)
  if type(why) ~= 'table' then return false end
  local cap = tonumber(why.fpsCap)
  return why.backgroundActive == true or why.windowFocused == false, cap and cap > 0 and cap or nil
end

-- returns the new step when it changes. paused: this frame says nothing about the computer. cap: frames per second it is held at, nil = as fast as it can
function M.update(p, dt, paused, cap)
  if paused then p.frames, p.time, p.slow = 0, 0, 0 return end -- the menu, or another window
  if dt <= 0 or dt > 0.5 then return end -- something is being loaded
  p.frames, p.time, p.all, p.minute = p.frames + 1, p.time + dt, p.all + 1, p.minute + dt
  if p.time < M.WINDOW then return end
  local fps = p.frames / p.time
  p.fps, p.worst = fps, math.min(p.worst, fps)
  p.wait, p.since = p.wait - p.time, p.since + p.time
  p.slow = fps < math.min(M.SLOW, (cap or 999) * 0.85) and p.slow + 1 or 0 -- held at 30 by the player himself, 30 is all there can be
  p.good = fps > math.min(M.FAST, (cap or 999) * 0.94) and p.good + p.time or 0
  p.frames, p.time = 0, 0
  if p.wait > 0 then return end
  if p.slow >= 2 and p.ease < M.MOST then
    if p.since < 60 then p.back = math.min(M.LONGEST, p.back * 2) -- the last step back was too much
    else p.back = math.max(M.BACK, p.back / 2) end
    p.ease = math.min(M.MOST, p.ease + (fps < M.VERY_SLOW and 2 or 1))
    p.wait, p.slow, p.good, p.was = M.WAIT, 0, 0, math.max(p.was, p.ease)
    return p.ease
  elseif p.ease > 0 and p.good >= p.back then
    p.ease = p.ease - 1
    p.wait, p.good, p.since = M.WAIT, 0, 0
    return p.ease
  end
end

-- once a minute, for the log: average, the worst two seconds, the most steps there were. nil in between
function M.report(p)
  if p.minute < 60 then return end
  local average, worst, was = p.all / p.minute, p.worst, p.was
  p.minute, p.all, p.worst, p.was = 0, 0, 999, p.ease
  return average, worst, was
end

return M
