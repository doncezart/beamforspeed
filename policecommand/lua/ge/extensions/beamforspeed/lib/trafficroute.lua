-- The way from one piece of road to another over the whole map. It is looked for a little per frame, so a far goal is no hitch.
-- Plain maths and no game calls. Roads as in trafficroads.lua

local M = {}

local sqrt, floor = math.sqrt, math.floor
local FASTEST = 33 -- m/s: no road is faster

local Search = {}
Search.__index = Search

-- from: the piece somebody is on. goal: the piece they want to get to; the other side of the same road will do as well
function M.new(from, goal)
  local s = setmetatable({from = from, goal = goal, x = goal.x + goal.dx * goal.len / 2, y = goal.y + goal.dy * goal.len / 2,
    heap = {}, value = {}, n = 0, cost = {[from] = 0}, before = {}, closed = {}}, Search)
  s:push(from, 0)
  return s
end

function Search:push(e, f)
  local heap, value = self.heap, self.value
  self.n = self.n + 1
  local i = self.n
  while i > 1 do
    local up = floor(i / 2)
    if value[up] <= f then break end
    heap[i], value[i] = heap[up], value[up]
    i = up
  end
  heap[i], value[i] = e, f
end

function Search:pop()
  local heap, value, n = self.heap, self.value, self.n
  local top, e, f = heap[1], heap[n], value[n]
  heap[n], value[n] = nil, nil
  n = n - 1
  self.n = n
  if n > 0 then
    local i = 1
    while true do
      local k = i * 2
      if k > n then break end
      if k < n and value[k + 1] < value[k] then k = k + 1 end
      if value[k] >= f then break end
      heap[i], value[i] = heap[k], value[k]
      i = k
    end
    heap[i], value[i] = e, f
  end
  return top
end

-- count: how many pieces it may look at now. Returns nil = not done yet, false = there is no way, or the list of pieces after `from`
function Search:run(count)
  local goal, back = self.goal, self.goal.back
  for _ = 1, count do
    if self.n == 0 then return false end
    local e = self:pop()
    if not self.closed[e] then
      self.closed[e] = true
      if e == goal or e == back then
        local list, k = {}, 0
        while e ~= self.from do
          k = k + 1
          list[k] = e
          e = self.before[e]
        end
        for i = 1, floor(k / 2) do list[i], list[k + 1 - i] = list[k + 1 - i], list[i] end
        return list
      end
      local out, g = e.b.out, self.cost[e]
      for i = 1, #out do
        local f = out[i]
        if not self.closed[f] then
          local c = g + f.len / f.limit + 1
          if f == e.back then c = c + (#out == 1 and 5 or 400) end -- round only where the road ends, or when there is no other way at all
          if e.dx * f.dx + e.dy * f.dy < -0.75 and f ~= e.back then c = c + 20 end
          if not self.cost[f] or c < self.cost[f] then
            self.cost[f], self.before[f] = c, e
            local rx, ry = f.b.x - self.x, f.b.y - self.y
            self:push(f, c + sqrt(rx * rx + ry * ry) / FASTEST)
          end
        end
      end
    end
  end
end

return M
