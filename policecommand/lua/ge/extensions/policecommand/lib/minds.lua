-- The windows that show what everybody is thinking: one for the police team, one for the suspect.
-- Reads the game state it is handed and draws it. It changes nothing.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local history = require('/lua/ge/extensions/policecommand/lib/history')

local im = ui_imgui
local abs, min, max, floor, sqrt = math.abs, math.min, math.max, math.floor, math.sqrt
local format = string.format
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

-- colours: one per police car, white for the suspect; the state colours always come with a word next to them
local look = require('/lua/ge/extensions/policecommand/lib/windowStyle')
local L = look.C
local INK, MUTED, TRACK = L.ink, L.soft, L.ghost
local GOOD, WARN, SERIOUS, BAD, TURN, STEEL = L.good, L.caution, L.accent, L.danger, L.ice, {0.50, 0.55, 0.62}
local EMPTY = L.page -- the empty map
local STATES = {
  {'drive', 'driving'}, {'dodge', 'dodging', WARN}, {'turn', 'turning', TURN}, {'stuck', 'stuck', BAD},
  {'wait', 'waiting', STEEL}, {'hold', 'holding', INK}, {'out', 'out', {0.16, 0.17, 0.19}},
}
local STATE = {}
for _, s in ipairs(STATES) do STATE[s[1]] = {word = s[2], color = s[3]} end
STATE.none = {word = 'not there', color = {0.10, 0.11, 0.12}}
local HEAT = {STEEL, WARN, WARN, SERIOUS, BAD} -- the level always stands next to it in words
local heatLevels = require('/lua/ge/extensions/policecommand/lib/heat')
local PLAN_SHORT = {follow = 'STOP IT', chase = 'CATCH UP', box = 'BOX', press = 'SLOW IT', pin = 'SURROUND', pit = 'PIT', ram = 'BUMP', caught = 'CAUGHT', rolling = 'ROLLING'}
local PLAN = {follow = 'Traffic stop', chase = 'Catching up', box = 'Box it in', press = 'Slow it down', pin = 'Surround it', pit = 'PIT manoeuvre', ram = 'Bump it from behind', rolling = 'Rolling roadblock'}
local SLOT = {front = 'front', rear = 'back', side = 'side', side2 = 'other side', pit = 'PIT', ram = 'bump', cover = 'reserve', chase = 'follow'}

---------------------------------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------------------------------

local list, scale = nil, 1 -- of the window being drawn

local function paint(c, a)
  a = a or 1
  c.u32 = c.u32 or {}
  c.u32[a] = c.u32[a] or im.GetColorU322(im.ImVec4(c[1], c[2], c[3], a))
  return c.u32[a]
end

local function rect(x1, y1, x2, y2, c, a, round) im.ImDrawList_AddRectFilled(list, im.ImVec2(x1, y1), im.ImVec2(x2, y2), paint(c, a), round or 0) end
local function stroke(x1, y1, x2, y2, c, a, thick) im.ImDrawList_AddLine(list, im.ImVec2(x1, y1), im.ImVec2(x2, y2), paint(c, a), thick or 1) end
local function write(x, y, text, c) im.ImDrawList_AddText1(list, im.ImVec2(x, y), paint(c or INK), text) end
local function width(text) return im.CalcTextSize(text).x end

-- text on a line of its own; long text is cut off by the window, so that nothing below it jumps
local function text(words, c)
  im.PushStyleColor2(im.Col_Text, im.ImVec4((c or INK)[1], (c or INK)[2], (c or INK)[3], 1))
  im.TextUnformatted(words)
  im.PopStyleColor(1)
end

-- room for a drawing of height h: x, y, width
local function space(h)
  local p, w = im.GetCursorScreenPos(), im.GetContentRegionAvailWidth()
  local x, y = p.x, p.y
  im.Dummy(im.ImVec2(w, h))
  return x, y, w
end

local function hovered(x, w)
  if not im.IsItemHovered() then return end
  return clamp((im.GetMousePos().x - x) / w, 0, 0.9999)
end

-- a named bar: name, bar, value in words. mark: a second value shown as a tick on the bar
local function meter(name, share, value, c, mark)
  local line = im.GetTextLineHeight()
  local x, y, w = space(line)
  local left, right = x + w * 0.33, x + w * 0.62
  write(x, y, name, MUTED)
  local t, b = y + line * 0.28, y + line * 0.78
  rect(left, t, right, b, TRACK, 1, 2)
  if share and share > 0.005 then rect(left, t, left + (right - left) * min(1, share), b, c or STEEL, 1, 2) end
  if mark then local m = left + (right - left) * clamp(mark, 0, 1); rect(m - 1, t - 3, m + 1, b + 3, INK) end
  write(right + 8 * scale, y, value or '', INK)
end

-- gas, brake and steering side by side
local function pedals(t)
  local line = im.GetTextLineHeight()
  local x, y, w = space(line)
  local part = w / 3
  for i, p in ipairs({{'Gas', t.throttle}, {'Brake', t.brake}, {'Steer', t.steer}}) do
    local px = x + (i - 1) * part
    local from, to = px + 42 * scale, px + part - 10 * scale
    local top, bottom = y + line * 0.28, y + line * 0.78
    write(px, y, p[1], MUTED)
    rect(from, top, to, bottom, TRACK, 1, 2)
    local v = p[2] or 0
    if i < 3 then
      if v > 0.02 then rect(from, top, from + (to - from) * min(1, v), bottom, INK, 0.85, 2) end
    else
      local mid = (from + to) * 0.5
      local at = mid + (to - from) * 0.5 * clamp(v, -1, 1)
      rect(min(mid, at) - 1, top, max(mid, at) + 1, bottom, INK, 0.85)
    end
  end
end

local function headline(name, words, c)
  local line = im.GetTextLineHeight()
  local x, y = space(line + 2)
  if c then rect(x, y + line * 0.2, x + line * 0.62, y + line * 0.82, c, 1, 2) end
  local from = x + (c and line * 0.95 or 0)
  write(from, y, name, INK)
  write(from + width(name) + 10 * scale, y, words, INK)
end

local function seconds(value, limit)
  if limit then return format('%.1f of %.3g s', min(value, limit), limit) end
  return format('%.1f s', value)
end

local function kmh(v) return format('%.0f km/h', max(0, v) * 3.6) end

---------------------------------------------------------------------------------------------------
-- What to say
---------------------------------------------------------------------------------------------------

local function teamThought(v)
  local team, play = v.team, v.team.play
  if team.caught then return 'It is over, everybody stays put.' end
  if v.lost then return 'Nobody sees it. Everybody looks somewhere else.' end
  local box = team.boxIn
  if box and not box.done then
    if not box.front then return format('Boxing it in: %s beside it, %s behind. Waiting for a car in front.', box.beside.name, box.rear.name) end
    if box.phase == 'hold' then return 'The box is shut: slower and slower until it stands.' end
    return format('Boxing it in: %s in front, %s beside it, %s behind.', box.front.name, box.beside.name, box.rear.name)
  end
  local trick = team.trick
  if trick then
    if trick.go then return format('A gap! %s goes, the other one stays on it.', trick.go.name) end
    return format('%s left, %s right: whoever gets a gap goes.', trick.left.name, trick.right.name)
  end
  if team.wantAhead then return 'Nobody gets past. Somebody has to come from ahead.' end
  if play == 'chase' then return format('Nearest car is %.0f m away. New plan at 40 m.', team.nearest or 0) end
  if play == 'box' then return 'One car in front, one beside, one behind.' end
  if play == 'press' then return 'The box is closed: brake together.' end
  if play == 'pin' then return 'It stopped: stand round it, no pushing.' end
  if play == 'ram' then return team.ram and team.ram.hit and 'Hit it, backing off.' or 'One car bumps, the others stay clear.' end
  local pit = team.pit
  if not pit then return 'Picking a car for it.' end
  local side = pit.side < 0 and 'left' or 'right'
  if pit.phase == 'line up' then return format('%s lines up at the %s rear wheel, others hang back.', pit.unit.name, side) end
  if pit.phase == 'strike' then return pit.unit.name .. ' turns into it now!' end
  return 'Waiting to see if it spins.'
end

local function pitReason(v)
  local team, speed = v.team, v.suspect.speed
  if not team.style.pit then return 'not at this level' end
  if team.canHit == false then return 'no push bar close by' end
  if team.slippery then return 'too slippery' end
  if team.bendy then return 'bends ahead' end
  if speed <= 9 then return 'too slow for it' end
  if speed >= 36 then return 'too fast for it' end
end

local function slotName(name) return SLOT[name:match('^%a+%d?')] or SLOT[name:match('^%a+')] or name end

local function weighedUp(u)
  if u.solo or not u.options or not u.options[1] then return end
  local parts = {}
  for i, o in ipairs(u.options) do if i <= 6 or o.taken then parts[#parts + 1] = format(o.taken and '[%s %.0f s]' or '%s %.0f s', slotName(o.name), o.cost) end end -- with 14 cars there are too many places for one line
  return 'Weighed up: ' .. table.concat(parts, ', ')
end

local function unitThought(v, i, u)
  local tele, solo = u.tele or {}, u.solo
  if u.out then
    for _, r in ipairs(v.replacements) do if r.slot == i then return r.wait > 0 and format('Fresh car in %.0f s.', r.wait) or 'Looking for a spot for a fresh car.' end end
    return 'No replacement coming.'
  end
  if u.joining then return 'Rolling up from behind.' end
  if v.team.caught then return 'Job done.' end
  if solo and solo.job == 'post' then return solo.phase == 'clear' and 'It is past: out of the way of the others first.' or solo.spikes and 'Strip is out. Joins when the suspect is past.' or 'Stands across the road until the suspect is past.' end
  if solo and solo.job == 'gate' then return 'Keeps this side road shut, so it stays on course for the trap.' end
  if solo and solo.job == 'side' then return solo.went and 'Everything on one card.' or 'Goes when the suspect is close enough to hit.' end
  if solo and solo.job == 'lead' then return 'Lets the suspect catch up, then it is in front.' end
  if solo and solo.job == 'around' then return format('Trail is no good: %s.', solo.why or 'too steep') end
  if solo and solo.job == 'search' then return solo.line and 'Checks a road it may have taken.' or 'Looking and listening.' end
  if u.doing == 'getting unstuck' then return format('Trying way out no. %d.', max(1, tele.way or 1)) end
  if tele.retrace then return 'Driving back along its own tracks.' end
  if tele.detour then return 'Going a different way, the last one was blocked.' end
  if u.turning and not u.turnGo then return 'Lets the others turn first, so nobody crashes.' end
  if u.turnGo then return 'The suspect is behind it: turn round.' end
  if solo then
    if solo.job == 'cutoff' then return solo.loop and 'It will meet the suspect coming the other way.' or 'Another road gets there before the suspect.' end
    if solo.job == 'block' then return solo.set and 'In place. Leaves when the suspect goes elsewhere.' or 'The suspect is coming this way.' end
    if solo.job == 'road' then return 'The roads are shorter than following the tracks.' end
    return 'The others carry on without it.'
  end
  if u.doing == 'avoiding an obstacle' then return format('Something in the way, %.0f m of clear road.', tele.free or 0) end
  if u.holding then return 'In place, blocks this side.' end
  if v.team.trick and (v.team.trick.left == u or v.team.trick.right == u) then return v.team.trick.go == u and 'There is room, full speed past it.' or 'Keeps it busy, waits for a gap.' end
  if u.lost then return 'Too far off its line, straight back to it.' end
  if u.following then return 'Far behind: follows the exact tracks, they are clear.' end
  return weighedUp(u) or 'Waiting for a spot.'
end

-- the timer that matters most for this car: name, seconds, limit, colour
local function unitTimer(v, u)
  local tele, solo, pit = u.tele or {}, u.solo, v.team.pit
  if u.out then return 'Standing here', nil end
  if (u.downFor or 0) > 0 then return 'On its roof', u.downFor, 3, BAD end
  if u.doing == 'getting unstuck' then return 'This way out', tele.wayTime or 0, nil, BAD end
  if (u.turnWait or 0) > 0 then return 'Waiting to turn', u.turnWait, 6, STEEL end
  if tele.turnTime then return 'Turning round', tele.turnTime, nil, TURN end
  if (tele.stuck or 0) > 0.2 then return 'Not moving', tele.stuck, 1.6, SERIOUS end
  if pit and pit.unit == u then
    if pit.phase == 'line up' then return 'Lined up', pit.ready, 0.25, WARN end
    if pit.phase == 'strike' then return 'Turning in', pit.time, 1.4, BAD end
  end
  if solo and solo.time and solo.job ~= 'free' then return 'On its own job', solo.time, solo.job == 'block' and 14 or 40, STEEL end
  if (u.stillFor or 0) > 0.5 then return 'Standing still', u.stillFor, nil, STEEL end
  return 'No timer running', nil
end

local function place(u)
  local along = u.s > 0 and 'ahead' or 'behind'
  local aside = abs(u.l) < 0.8 and '' or format(', %.0f m %s', abs(u.l), u.l < 0 and 'left' or 'right')
  return format('%.0f m %s%s', abs(u.s), along, aside)
end

-- the next real turn on the suspect's planned route, and where that route is slowest
function M.readRoute(r)
  local p, dist, turnAt, turn = r.points, 0, nil, nil
  local hx, hy
  for i = 5, #p - 3, 4 do
    local dx, dy = p[i] - p[i - 4], p[i + 1] - p[i - 3]
    local d = sqrt(dx * dx + dy * dy)
    if d > 0.5 then
      dx, dy = dx / d, dy / d
      if hx then
        local angle = math.atan2(hx * dy - hy * dx, hx * dx + hy * dy)
        if not turn and abs(angle) > 0.6 then turn, turnAt = angle > 0 and 'left' or 'right', dist end
        -- follow slow bends, so that only a sharp change counts
        hx, hy = hx * 0.7 + dx * 0.3, hy * 0.7 + dy * 0.3
        local h = sqrt(hx * hx + hy * hy)
        if h > 0.01 then hx, hy = hx / h, hy / h end
      else hx, hy = dx, dy end
      dist = dist + d
      local speed = p[i + 3]
      if speed >= 0 and (not r.slowest or speed < r.slowest) then r.slowest, r.slowestAt = speed, dist end
    end
  end
  r.turn, r.turnAt = turn, turnAt
  return r
end

local function targetName(v, id)
  for _, u in ipairs(v.units) do if u.id == id then return u.name end end
  return 'the police'
end

-- what is going on in the suspect's head, or under your own right foot
function M.suspectThought(v)
  local s, t = v.suspect, v.suspect.tele
  if v.team.caught then return 'Caught.' end
  if not t then return 'No news from this car yet.' end
  if t.engineDead then return 'The engine is dead.' end
  if abs(t.speed) < 1 and t.throttle > 0.5 then return 'Flat out, but going nowhere.' end
  if t.speed < -0.7 then return 'Backing up.' end
  local route = s.route
  if t.ai ~= 'disabled' then
    if route == false then return 'No road to follow: straight away from ' .. targetName(v, t.target) .. '.' end
    if route and route.want >= 0 and t.brake > 0.2 then return format('Braking, wants %s here.', kmh(route.want)) end
    if route and route.want > s.speed + 3 then return format('Speeding up, wants %s here.', kmh(route.want)) end
    if route then return 'Holding speed along its route.' end
  end
  if t.brake > 0.6 then return 'Braking hard.' elseif t.brake > 0.1 then return 'Braking.' end
  if abs(t.steer) > 0.6 then return 'Turning hard ' .. (t.steer < 0 and 'left.' or 'right.') end
  if t.throttle > 0.9 then return 'Flat out.' elseif t.throttle > 0.1 then return 'On the gas.' end
  return s.speed > 1 and 'Rolling.' or 'Standing still.'
end

local function carState(t)
  local list = {}
  if t.wheelsOff > 0 then list[#list + 1] = t.wheelsOff .. (t.wheelsOff == 1 and ' wheel off' or ' wheels off') end
  if t.flat > 0 then list[#list + 1] = t.flat .. (t.flat == 1 and ' flat tyre' or ' flat tyres') end
  if t.engineDead then list[#list + 1] = 'engine dead' end
  return list[1] and table.concat(list, ', ') or 'wheels, tyres and engine fine'
end

---------------------------------------------------------------------------------------------------
-- Strips, graph and map
---------------------------------------------------------------------------------------------------

local function timeline(v)
  local line = im.GetTextLineHeight()
  local row = line + 3
  local rows = #v.units + 1
  local x, y, w = space(row * rows)
  local from = x + 60 * scale
  local long = w - 60 * scale
  write(x, y, 'Plan', MUTED)
  history.stretches(v.history, 'plan', function(a, b, plan)
    rect(from + a * long, y + 1, from + b * long - 1, y + line, STEEL, 0.45)
    if width(PLAN_SHORT[plan]) + 6 < (b - a) * long then write(from + a * long + 3, y, PLAN_SHORT[plan], INK) end
  end)
  for i, u in ipairs(v.units) do
    local top = y + row * i
    write(x, top, u.gone and '-' or u.name, MUTED)
    history.stretches(v.history, i, function(a, b, state)
      if not state then return end -- this seat was not used yet
      rect(from + a * long, top + 1, from + b * long - 1, top + line, STATE[state].color or v.colors[i], state == 'drive' and 0.55 or 1)
    end)
  end
  local f = hovered(from, long)
  local then_ = f and history.at(v.history, f)
  if then_ then
    local words = {format('%.0f s ago: %s', (1 - f) * history.SECONDS, PLAN_SHORT[then_.plan]:lower())}
    for i = 1, #v.units do if then_[i] and not v.units[i].gone then words[#words + 1] = format('%s: %s', v.units[i].name, STATE[then_[i]].word) end end
    im.SetTooltip(table.concat(words, '\n'))
  end
  -- what the colours mean
  local lx, ly = space(line)
  for _, s in ipairs(STATES) do
    if s[3] then
      rect(lx, ly + line * 0.25, lx + line * 0.55, ly + line * 0.8, s[3], 1, 2)
      write(lx + line * 0.75, ly, s[2], MUTED)
      lx = lx + line * 0.75 + width(s[2]) + 10 * scale
    end
  end
end

local function speedGraph(v)
  local h, line = 64 * scale, im.GetTextLineHeight()
  local x, y, w = space(h + line)
  local top = 60
  for _, p in ipairs(v.history) do top = max(top, p.speed * 3.6) end
  top = math.ceil(top / 20) * 20
  local n = #v.history
  local function at(i) return x + (i + (history.SECONDS / history.STEP - n)) / (history.SECONDS / history.STEP) * w, y + h * (1 - v.history[i].speed * 3.6 / top) end
  stroke(x, y + h, x + w, y + h, MUTED, 0.6)
  stroke(x, y + h * 0.5, x + w, y + h * 0.5, MUTED, 0.2)
  for i = 2, n do
    local x1, y1 = at(i - 1)
    local x2, y2 = at(i)
    stroke(x1, y1, x2, y2, INK, 1, 2)
  end
  write(x + 2, y - 2, format('%d km/h', top), MUTED)
  write(x, y + h + 1, 'a minute ago', MUTED)
  write(x + w - width('now'), y + h + 1, 'now', MUTED)
  local f = hovered(x, w)
  local p = f and history.at(v.history, f)
  if p then
    stroke(x + f * w, y, x + f * w, y + h, INK, 0.5)
    im.SetTooltip(format('%.0f s ago: %s', (1 - f) * history.SECONDS, kmh(p.speed)))
  end
end

local function short(name) -- 'Alpha 2' -> 'A2'
  local team, number = name:match('^(%a)%a*%s+(%d+)$')
  return team and team .. number or name
end

local mapReach = 60 -- m from the suspect to the top of the map

local function drawMap(v)
  local h = 230 * scale
  local x, y, w = space(h)
  local s, tracker = v.suspect, v.tracker
  local far = 35
  for _, u in ipairs(v.units) do if not u.out then far = max(far, sqrt((u.x - s.x) ^ 2 + (u.y - s.y) ^ 2) * 1.15) end end
  mapReach = mapReach + (min(far, 170) - mapReach) * 0.04
  local k, cx, cy = h * 0.5 / mapReach, x + w * 0.5, y + h * 0.5
  local dx, dy = tracker.dx or s.dx, tracker.dy or s.dy
  local function at(px, py) -- the way the suspect is going is up
    local rx, ry = px - s.x, py - s.y
    return cx + (rx * dy - ry * dx) * k, cy - (rx * dx + ry * dy) * k
  end
  local function car(c, color, alpha, long, wide)
    local fx, fy = c.dx or 0, c.dy or 1
    local a, b = max(long * 0.5, 4 / k), max(wide * 0.5, 2.2 / k) -- never too small to see
    local p = {}
    for i, q in ipairs({{1, -1}, {1, 1}, {-1, 1}, {-1, -1}}) do
      local qx, qy = at(c.x + fx * a * q[1] + fy * b * q[2], c.y + fy * a * q[1] - fx * b * q[2])
      p[i] = im.ImVec2(qx, qy)
    end
    im.ImDrawList_AddQuadFilled(list, p[1], p[2], p[3], p[4], paint(color, alpha))
  end
  rect(x, y, x + w, y + h, EMPTY, 0.9, 4)
  im.ImDrawList_PushClipRect(list, im.ImVec2(x, y), im.ImVec2(x + w, y + h), true)
  -- the road the police expect it to take
  local px, py = tracker:pointAt(-50, 0)
  local lx, ly = at(px, py)
  for along = -40, 120, 10 do
    px, py = tracker:pointAt(along, 0)
    local nx, ny = at(px, py)
    stroke(lx, ly, nx, ny, TRACK, 1, max(3, (v.roadWidth or 7) * k))
    lx, ly = nx, ny
  end
  -- the way it wants to go itself
  local r = s.route
  if r and r.points[8] then
    for i = 1, #r.points - 3, 4 do
      local qx, qy = at(r.points[i], r.points[i + 1])
      im.ImDrawList_AddCircleFilled(list, im.ImVec2(qx, qy), 2.2 * scale, paint(INK, 0.9))
    end
  end
  for _, h in ipairs(v.hazards or {}) do -- strips and roadblocks: a line across the road
    local ax, ay = at(h.x + h.dy * h.half, h.y - h.dx * h.half)
    local bx, by = at(h.x - h.dy * h.half, h.y + h.dx * h.half)
    stroke(ax, ay, bx, by, h.kind == 'strip' and BAD or WARN, 1, 3 * scale)
    write(max(ax, bx) + 4, ay - 6, h.kind == 'strip' and 'spikes' or 'block', INK)
  end
  if v.air and v.air.x then
    local ax, ay = at(v.air.x, v.air.y)
    ax, ay = clamp(ax, x + 6, x + w - 30), clamp(ay, y + 6, y + h - 14)
    im.ImDrawList_AddCircle(list, im.ImVec2(ax, ay), 5 * scale, paint(INK), 12, 1.5)
    write(ax + 8, ay - 6, 'Air 1', INK)
  end
  for _, wreck in ipairs(v.wrecks) do car(wreck, STEEL, 0.6, wreck.length, wreck.width) end
  for i, u in ipairs(v.units) do
    if not u.out then
      local c = v.colors[i]
      local gx, gy
      if u.goalS then gx, gy = tracker:pointAt(u.goalS, u.goalL) elseif u.solo and u.goalX then gx, gy = u.goalX, u.goalY end
      local ux, uy = at(u.x, u.y)
      if gx then
        local tx, ty = at(gx, gy)
        stroke(ux, uy, tx, ty, c, 0.55)
        im.ImDrawList_AddRect(list, im.ImVec2(tx - 5, ty - 5), im.ImVec2(tx + 5, ty + 5), paint(c, 0.9))
      end
      car(u, c, 1, u.length, u.width)
      write(ux + 7, uy - 7, short(u.name), INK)
    end
  end
  car({x = s.x, y = s.y, dx = s.dx, dy = s.dy}, INK, 1, s.length, s.width)
  im.ImDrawList_PopClipRect(list)
  local step = mapReach > 90 and 50 or 20
  stroke(x + 8, y + h - 8, x + 8 + step * k, y + h - 8, MUTED, 1, 2)
  write(x + 8, y + h - 12 - im.GetTextLineHeight(), step .. ' m', MUTED)
  text('Squares: wanted spots.  Dots: the suspect\'s own route.', MUTED)
end

---------------------------------------------------------------------------------------------------
-- The two windows
---------------------------------------------------------------------------------------------------

local function begin(title, open, right, w, h)
  scale = im.uiscale and im.uiscale[0] or 1
  w, h = w * scale, h * scale
  local view = im.GetMainViewport()
  im.SetNextWindowPos(im.ImVec2(view.Pos.x + (right and view.Size.x - w - 12 or 12), view.Pos.y + (right and 40 * scale or max(40 * scale, view.Size.y - h - 60 * scale))), im.Cond_FirstUseEver)
  im.SetNextWindowSize(im.ImVec2(w, min(h, view.Size.y - 100 * scale)), im.Cond_FirstUseEver)
  im.SetNextWindowBgAlpha(0.88)
  look.push()
  local shown = im.Begin(title, open)
  list = im.GetWindowDrawList()
  return shown
end

-- how badly they want it, and what that brings
local function heatMeter(v)
  local h = v.heat
  if not h then return end
  headline(format('Heat %d of 10:', h.level), heatLevels.NAMES[h.level], HEAT[h.tier])
  local nextAt = heatLevels.LEVELS[h.level + 1]
  local trend = h.trend > 0.05 and 'rising' or h.trend < -0.05 and 'cooling down' or 'steady'
  meter('Heat', h.points / 100, format('%.0f, %s%s', h.points, trend, nextAt and format(', next at %d', nextAt) or ''), HEAT[h.tier], nextAt and nextAt / 100)
end

local function arrestMeter(v)
  local a = v.team.arrest
  local note = v.team.caught and 'caught' or not v.team.fled and 'not until it runs' or a.meter > 0 and format('%.0f%%', a.meter * 100) or 'still driving'
  meter('Arrest', a.meter, note, v.team.caught and GOOD or BAD)
end

-- the helicopter, when it is there
local function airLine(v)
  local a = v.air
  if not a then return end
  headline('Air 1:', a.doing or 'on its way', a.sees and GOOD or STEEL)
  text(format('%s%s', a.sees and 'Sees the suspect' or 'Does not see the suspect', a.distance and format(', %.0f m away', a.distance) or ''), MUTED)
end

-- where every strip and roadblock on the road is, seen from the suspect
local function hazardLines(v)
  for _, h in ipairs(v.hazards or {}) do
    local rx, ry = h.x - v.suspect.x, h.y - v.suspect.y
    local ahead = rx * v.tracker.dx + ry * v.tracker.dy
    text(format('%s %.0f m %s%s', h.kind == 'strip' and 'Spike strip' or 'Roadblock', sqrt(rx * rx + ry * ry), ahead > 0 and 'ahead' or 'behind',
      h.kind == 'strip' and format(', %.0f m of road open next to it', h.width or 0) or h.gap and format(', %.0f m left open', h.width or 0) or ', no way past'), INK)
  end
end

function M.drawPolice(v, open)
  if begin('What the police think', open, true, 430, 860) then
    local team = v.team
    if v.heat then
      heatMeter(v)
      local p = v.plan
      text(format('Up to %d cars. %s', min(p.size, v.maxCars), not p.support and 'No roadblocks yet.' or p.side and 'Roadblocks, spikes, cars from side roads.' or p.spikes and 'Roadblocks and spikes.' or 'Roadblocks.'), MUTED)
      if p.support then meter('Next surprise', 1 - max(0, v.supportIn or 0) / p.support, (v.supportIn or 0) > 0 and format('in about %.0f s', v.supportIn / (team.wantAhead and 2.5 or 1)) or 'looking for a place', SERIOUS) end
      im.Separator()
    end
    headline('Plan:', team.caught and 'Suspect in custody' or v.lost and 'Search' or PLAN[team.play])
    text(teamThought(v), MUTED)
    local name, value, limit = team:clock()
    meter(name, limit and value / limit or 0, seconds(value, limit), WARN)
    if v.lost then meter('Out of sight', v.unseen / v.giveUp, format('%.0f of %.0f s', v.unseen, v.giveUp), WARN) end
    arrestMeter(v)
    hazardLines(v)
    airLine(v)
    local learned = v.learned
    if learned and learned[1] then
      im.Separator()
      text('What they have learned about this driver:', MUTED)
      for i = 1, min(3, #learned) do text(v.say(learned[i])) end
    end
    im.Separator()
    text('If they had to pick a new plan now:', MUTED)
    local box, pit, ram = team:odds(v.suspect)
    if v.suspect.speed < 3 then box, pit, ram = 0, 0, 0 end
    local sum = max(0.01, box + pit + ram)
    local function share(x) return format('%.0f%%', x / sum * 100) end
    meter('Box it in', box / sum, v.suspect.speed < 3 and 'it stopped' or share(box) .. (team.boxFails > 0 and format(', failed %d', team.boxFails) or ''))
    meter('PIT', pit / sum, pit > 0 and share(pit) .. (team.pitFails > 0 and format(', failed %d', team.pitFails) or '') or pitReason(v) or 'it stopped')
    meter('Bump it', ram / sum, ram > 0 and share(ram) or 'not now')
    im.Separator()
    local shown = 0
    for _, u in ipairs(v.units) do if not u.gone then shown = shown + 1 end end
    for i, u in ipairs(v.units) do if not u.gone then
      local t = u.tele or {}
      headline(u.name .. (u.lead and ' (leads)' or ''), u.label or u.text or '', v.colors[i])
      text(unitThought(v, i, u), MUTED)
      local who = u.officer and u.officer.word
      if u.vehicle or who then text(format('%s%s', u.vehicle and u.vehicle:gsub('^%l', string.upper) or 'Car', who and ', ' .. who .. ' driver' or ''), MUTED) end
      local want = u.out and 0 or max(0, u.wantSpeed or 0)
      meter('Speed', (u.speed or 0) / 55, format('%.0f, wants %.0f km/h', (u.speed or 0) * 3.6, want * 3.6), v.colors[i], want / 55)
      local tname, tvalue, tlimit, tcolor = unitTimer(v, u)
      if shown <= 3 or tvalue then meter(tname, tvalue and tlimit and tvalue / tlimit or 0, tvalue and seconds(tvalue, tlimit) or '-', tcolor) end
      if shown > 3 then -- the short version, so that everybody fits
        text(format('%s, %s, grip %.0f%%%s', place(u), u.ground or 'ground unknown', (u.grip or 1) * 100, not u.out and u.limit and ', limited by ' .. u.limit or ''), MUTED)
      else
      local bad, most = u.fit and u.fit.bad or 0, u.broken and 6 or 25
      meter('Going nowhere', bad / most, u.out and 'given up' or seconds(bad, most), bad > 8 and BAD or SERIOUS)
      pedals(t)
      text(format('%s, %s, grip %.0f%%, %s', place(u), u.ground or 'ground unknown', (u.grip or 1) * 100, u.offRoad and 'off the road' or 'on the road'), MUTED)
      if (u.worst or 1) < 0.62 and (u.worst or 1) < (u.grip or 1) - 0.05 then text(format('Knows about a slippery place ahead: grip %.0f%%', u.worst * 100), INK) end
      local limit = not u.out and u.limit
      text(format('Speed limited by: %s%s', limit or 'nothing', (t.near or 0) > 0 and format('.  Things close by: %d', t.near) or ''), limit and INK or MUTED)
      end
      im.Separator()
    end end
    text('The last minute', INK)
    timeline(v)
    im.Separator()
    text('Radio', INK)
    local events = team.events
    for i = #events, max(1, #events - 5), -1 do text(format('%3.0f s ago  %s', team.time - events[i].time, v.say(events[i].text)), i == #events and INK or MUTED) end
  end
  im.End()
  look.pop()
end

function M.drawSuspect(v, open)
  if begin('What the suspect thinks', open, false, 400, 700) then
    local s, t, team = v.suspect, v.suspect.tele, v.team
    headline(v.mode == 'player' and 'You:' or 'Suspect:', M.suspectThought(v), INK)
    local ai = t and t.ai ~= 'disabled'
    text(ai and format('The game\'s AI is driving (%s), running from %s.', t.ai, targetName(v, t.target)) or v.mode == 'player' and 'You are driving.' or 'Waiting for news.', MUTED)
    local r = s.route
    local want = ai and r and r.want >= 0 and r.want or nil
    meter('Speed', s.speed / 55, want and format('%.0f, wants %.0f km/h', s.speed * 3.6, want * 3.6) or kmh(s.speed), INK, want and want / 55)
    if t then
      pedals(t)
      text(format('Gear %s, %.0f rpm, %s', t.gear, t.rpm, carState(t)), (s.limp or 0) > 0.3 and INK or MUTED)
      if (s.limp or 0) > 0.05 then meter('Damage', s.limp, s.limp > 0.3 and 'limping' or 'still drives well', SERIOUS) end
    else
      text('-', MUTED)
      text('-', MUTED)
    end
    if ai then
      if r then
        text(r.turn and format('Route: next turn %s in %.0f m', r.turn, r.turnAt) or format('Route: no sharp turn in the next %.0f m', r.length), INK)
        text(r.slowest and format('Slowest spot it sees: %s in %.0f m', kmh(r.slowest), r.slowestAt) or 'No speeds planned yet', MUTED)
      else
        text(r == false and 'Route: none' or t.knows and 'Route: no news yet' or 'Route: this game version does not show it', INK)
        text(r == false and 'It drives where the police are not.' or '-', MUTED)
      end
    else
      text(v.tracker.onRoad and 'Police expect: along this road' or 'Police expect: straight on', INK)
      text(team.bendy and 'Bends ahead, so they wait with passing.' or 'Straight enough to pass.', MUTED)
    end
    text(format('Under the wheels: %s, grip %.0f%%', s.ground or 'unknown', (s.grip or 1) * 100), (s.grip or 1) < 0.6 and INK or MUTED)
    if s.breakout then text('The suspect: ' .. (s.breakout == 'driving' and 'driving round them' or s.breakout) .. '.', INK) end
    im.Separator()
    if v.heat then
      heatMeter(v)
      if v.unseen > 1.5 then meter('Out of sight', v.unseen / v.giveUp, format('%.0f s, away after %.0f', v.unseen, v.giveUp), GOOD) else meter('Out of sight', 0, 'they see you') end
      local news = v.heat.news
      for i = #news, max(1, #news - 2), -1 do text(format('%3.0f s ago  %s  +%.0f', v.heat.time - news[i].time, news[i].why, news[i].points), i == #news and INK or MUTED) end
      im.Separator()
    end
    local front, rear, left, right
    for _, u in ipairs(v.units) do
      if not u.out and u.length then
        if abs(u.l) < 1.8 and abs(u.s) < 13 then if u.s > 0 then front = u else rear = u end
        elseif abs(u.s) < 4.5 and abs(u.l) < 5 then if u.l < 0 then left = u else right = u end end
      end
    end
    local function side(name, u) return name .. ': ' .. (u and u.name or 'free') end
    text(side('Front', front) .. '   ' .. side('Back', rear), INK)
    text(side('Left', left) .. '   ' .. side('Right', right), INK)
    arrestMeter(v)
    local a = team.arrest
    local still = s.speed < 5 and a.still or 0
    meter('Standing still', still / 1.5, still > 0 and format('%.1f s, %d police close', still, a.close or 0) or 'no', SERIOUS)
    local nearest, who = math.huge, nil
    for _, u in ipairs(v.units) do
      if not u.out then local d = sqrt((u.x - s.x) ^ 2 + (u.y - s.y) ^ 2) if d < nearest then nearest, who = d, u end end
    end
    meter('Nearest police', who and nearest / 100 or 0, who and format('%.0f m, %s', nearest, who.name) or 'nobody', STEEL)
    if v.limit then meter('Gets away in', v.try.time / v.limit, format('%.0f s', max(0, v.limit - v.try.time)), GOOD) else meter('Chased for', 0, format('%.0f s', v.try.time)) end
    text(format('Boxes escaped %d, PITs taken %d, touched %d times', team.boxFails, team.hits, v.try.contacts), MUTED)
    im.Separator()
    text('Speed, the last minute', INK)
    speedGraph(v)
    im.Separator()
    drawMap(v)
  end
  im.End()
  look.pop()
end

---------------------------------------------------------------------------------------------------
-- In the world
---------------------------------------------------------------------------------------------------

-- a line from every police car to the point it steers for, and dots along the route the suspect has planned
function M.drawWorld(v, police) -- police = the road view draws them already
  for i, u in ipairs(v.units) do
    if not police and not u.out and not u.joining and u.aimX and (u.wantSpeed or 0) > 0.5 then
      local c = v.colors[i]
      local aim = vec3(u.aimX, u.aimY, (u.aimZ or u.z) + 1)
      local ground = be:getSurfaceHeightBelow(aim)
      if ground > aim.z - 4 then aim.z = ground + 0.4 end
      debugDrawer:drawLine(vec3(u.x, u.y, u.z + 0.3), aim, ColorF(c[1], c[2], c[3], 1))
      debugDrawer:drawSphere(aim, 0.35, ColorF(c[1], c[2], c[3], 0.8))
    end
  end
  local r = v.suspect.route
  if r then
    local p = r.points
    for i = 1, #p - 3, 4 do debugDrawer:drawSphere(vec3(p[i], p[i + 1], p[i + 2] + 0.5), 0.3, ColorF(1, 1, 1, 0.8)) end
  end
end

return M
