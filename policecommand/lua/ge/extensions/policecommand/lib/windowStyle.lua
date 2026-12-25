-- The look of the mod's small windows (Police Command, Beam for Speed, the two thinking windows): the same surfaces, white and corners as every
-- other screen, see ui/modules/apps/BeamForSpeedStyle/style.js and dev_tests/DESIGN.md. push() before im.Begin, pop() after im.End.
local M = {}
local im = ui_imgui

-- the colours of style.js, 0..1
M.C = {
  panel = {0.075, 0.086, 0.106}, raised = {0.110, 0.125, 0.153}, high = {0.153, 0.176, 0.212}, top = {0.230, 0.260, 0.310},
  ink = {0.957, 0.965, 0.973}, soft = {0.68, 0.70, 0.72}, ghost = {0.20, 0.215, 0.24}, page = {0.043, 0.051, 0.063},
  accent = {1, 0.478, 0.184}, danger = {1, 0.271, 0.227}, caution = {1, 0.773, 0.239}, good = {0.239, 0.863, 0.518}, ice = {0.455, 0.780, 1},
}

local LOOK = {
  {'WindowBg', 'panel', 0.94}, {'Border', 'ink', 0.10}, {'Text', 'ink'}, {'Separator', 'ink', 0.10},
  {'TitleBg', 'page', 0.94}, {'TitleBgActive', 'page', 0.98}, {'TitleBgCollapsed', 'page', 0.80},
  {'FrameBg', 'raised'}, {'FrameBgHovered', 'high'}, {'FrameBgActive', 'high'}, {'CheckMark', 'ink'}, {'SliderGrab', 'ink'}, {'SliderGrabActive', 'accent'},
  {'Button', 'raised'}, {'ButtonHovered', 'top'}, {'ButtonActive', 'accent'},
  {'ScrollbarBg', 'page', 0}, {'ScrollbarGrab', 'high'}, {'ResizeGrip', 'high'}, {'ResizeGripHovered', 'top'}, {'ResizeGripActive', 'accent'},
}
local SHAPE = {{'WindowRounding', 10}, {'FrameRounding', 6}, {'GrabRounding', 6}, {'WindowBorderSize', 1}}
local colours, sizes

function M.push()
  if not colours then -- made once and kept
    colours, sizes = {}, {}
    for i, l in ipairs(LOOK) do local c = M.C[l[2]] colours[i] = {im['Col_' .. l[1]], im.ImVec4(c[1], c[2], c[3], l[3] or 1)} end
    for i, s in ipairs(SHAPE) do sizes[i] = {im['StyleVar_' .. s[1]], s[2]} end
  end
  local scale = im.uiscale and im.uiscale[0] or 1
  for _, c in ipairs(colours) do im.PushStyleColor2(c[1], c[2]) end
  for _, s in ipairs(sizes) do im.PushStyleVar1(s[1], s[2] == 1 and 1 or s[2] * scale) end
end

function M.pop()
  im.PopStyleColor(#LOOK)
  im.PopStyleVar(#SHAPE)
end

return M
