-- Where a fresh police car joins the chase: on the road behind the suspect, driving towards it, out of sight.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local roadline = require('/lua/ge/extensions/policecommand/lib/roadline')

local M = {}

local DISTANCES = {150, 190, 230, 280, 340}

-- points: the road behind the suspect, running away from it. x, y: the suspect. side: metres right of the middle to drive.
-- free(x, y, z, dx, dy) = nothing stands there and nobody is about to run into a car that heads that way, seen(x, y, z) = the player would see it appear
-- returns x, y, z, dx, dy, metres from the suspect
function M.spot(points, x, y, side, free, seen)
  local start, total = roadline.progress(points, x, y)
  local fallback
  for _, d in ipairs(DISTANCES) do
    if start + d > total - 5 then break end
    local p, dx, dy = roadline.at(points, start + d)
    dx, dy = -dx, -dy
    local px, py = p.x + dy * side, p.y - dx * side
    if free(px, py, p.z, dx, dy) then
      fallback = {px, py, p.z, dx, dy, d} -- the farthest one, if all of them can be seen
      if not seen(px, py, p.z) then break end
    end
  end
  if fallback then return unpack(fallback) end
end

return M
