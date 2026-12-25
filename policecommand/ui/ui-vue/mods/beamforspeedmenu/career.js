// The one way from our pages to beamforspeed_career in Lua. Never throws: without an answer it returns null.
import { useBridge } from "@/bridge"
import "/ui/modules/apps/BeamForSpeedStyle/style.js"

export const SCREEN = "menu.beamforspeed"

export function text(value) { return useBridge().api.serializeToLua(value === undefined ? null : value) }

// call: 'state()', 'play(1)' ... seconds: how long the answer may take
export function career(call, seconds = 8) {
  return new Promise(done => {
    const late = setTimeout(() => done(null), seconds * 1000)
    try {
      useBridge().api.engineLua(
        `(function() if not beamforspeed_career then extensions.load("beamforspeed_career") end if not beamforspeed_career then return nil end return beamforspeed_career.${call} end)()`,
        answer => { clearTimeout(late); done(answer === undefined ? null : answer) })
    } catch (e) { clearTimeout(late); done(null) }
  })
}

export function go(route) {
  try { return useBridge().lua.extensions.ui_router.navigate(route) } catch (e) { console.warn("Beam for Speed: cannot open " + route, e) }
}

// Our look for what stands inside the pages of the game: class "bf" on the root, with --u = how big a point is there. Put into the page once
export function dress() {
  const style = window.BeamForSpeedStyle
  if (!style) return
  style.fonts("/ui/common/")
  if (document.getElementById("bfs-look")) return
  const el = document.createElement("style")
  el.id = "bfs-look"
  el.textContent = style.CSS
  document.head.appendChild(el)
}
export const icon = id => (window.BeamForSpeedStyle ? window.BeamForSpeedStyle.svg(id) : "")
