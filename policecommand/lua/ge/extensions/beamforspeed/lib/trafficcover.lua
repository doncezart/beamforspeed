-- What stands behind a building is not drawn. The game itself only leaves out what is beside the picture, so in a town most of what it draws of the
-- traffic is behind houses, once for the picture and again for every shadow. Decides which of the rigid copies are covered; it moves nothing itself.
-- A copy is hidden only after three looks in a row that found no part of it, from where the camera is and from where it will be in a moment, so it is
-- back before it comes round the corner. Beside the picture nobody is looked at: those count as not covered.
local M = {}
local sqrt, min, floor = math.sqrt, math.min, math.floor

M.NEAR, M.FAR = 60, 830 -- m: nearer ones are always drawn. Even far away one is still six to nine things to draw
M.RAYS = 700            -- per second
M.LOOKS = 3             -- in a row that see nothing
M.AGAIN = {0.12, 0.30}  -- s between two looks: at a covered one, at one that is drawn
M.SOON = 0.45           -- s: how far it looks ahead
M.JUMP = 12             -- m between two frames: another camera, everything is drawn until it has been looked at again

local C = {}
C.__index = C

-- ray(ax, ay, az, bx, by, bz): is the way free? inPicture(x, y)
function M.new(ray, inPicture) return setmetatable({ray = ray, inPicture = inPicture, clock = 0, at = 0, n = 0, rays = 0}, C) end

local function free(self, d, ex, ey, ez, ahead) -- the roof and both ends
  local ray, s = self.ray, ahead * (d.v or 0)
  local x, y, z, hx, hy = d.x + d.hx * s, d.y + d.hy * s, d.coverZ or d.z or 0, d.hx * 2.3, d.hy * 2.3
  self.rays = self.rays + 1
  if ray(ex, ey, ez, x, y, z + 1.6) then return true end
  self.rays = self.rays + 1
  if ray(ex, ey, ez, x + hx, y + hy, z + 0.9) then return true end
  self.rays = self.rays + 1
  return ray(ex, ey, ez, x - hx, y - hy, z + 0.9)
end

local function open(d) d.covered, d.coverN = nil, 0 end

-- list: the drivers, d.copy = what is drawn of one. eye: where the camera is
function C:step(dt, eye, list)
  local x, y, z = eye.x, eye.y, eye.z
  local vx, vy, vz, jump = 0, 0, 0, false
  if self.x and dt > 0 then
    vx, vy, vz = x - self.x, y - self.y, z - self.z
    jump = vx * vx + vy * vy + vz * vz > M.JUMP * M.JUMP
    vx, vy, vz = vx / dt, vy / dt, vz / dt
  end
  self.x, self.y, self.z, self.rays, self.clock = x, y, z, 0, self.clock + dt
  local n, hidden, most = #list, 0, min(26, floor(M.RAYS * dt + 0.5))
  if n == 0 then self.n = 0 return end
  if jump then for i = 1, n do open(list[i]) end self.n = 0 return end
  -- the covered ones first, they must be back in time; what is left of the rays goes to the others, one after the other
  for round = 1, 2 do
    local from = round == 1 and (self.first or 0) or self.at
    for k = 1, n do
      local i = (from + k - 1) % n + 1
      local d = list[i]
      local mine = d.covered and true or false
      if mine == (round == 1) then
        local dx, dy = (d.x or x) - x, (d.y or y) - y
        local r2 = dx * dx + dy * dy
        if d.body or not d.copy or d.copy ~= d.coverOf or not d.x or r2 < M.NEAR * M.NEAR or r2 > M.FAR * M.FAR or not self.inPicture(d.x, d.y) then
          open(d)
          d.coverOf = d.copy
        elseif self.clock >= (d.coverAt or 0) then
          if self.rays >= most then
            if round == 1 then self.first = i - 1 else self.at = i - 1 end
            break
          end
          d.coverAt = self.clock + M.AGAIN[mine and 1 or 2]
          d.coverTurn = not d.coverTurn
          local soon = M.SOON
          local seen
          if d.coverTurn then seen = free(self, d, x, y, z, 0) else seen = free(self, d, x + vx * soon, y + vy * soon, z + vz * soon, soon) end
          if seen then open(d)
          else
            d.coverN = (d.coverN or 0) + 1
            if d.coverN < M.LOOKS then d.coverAt = self.clock + 0.05 end
            d.covered = d.coverN >= M.LOOKS or nil
          end
        end
        if d.covered and round == 1 then hidden = hidden + 1 end
      end
    end
  end
  self.n = hidden
end

return M
