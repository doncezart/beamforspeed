// Puts the display of Beam for Speed on the screen by itself, the same way as ../policecommand/index.js does for the police chase.
// It stays invisible, and costs nothing, until the mode is switched on.
import { useBridge } from "@/bridge"
import "/ui/modules/apps/BeamForSpeedStyle/style.js"
import "/ui/modules/apps/BeamForSpeedHud/hud.js"
import "/ui/modules/apps/BeamForSpeedHud/result.js"
import "/ui/modules/apps/BeamForSpeedHud/loading.js"
import "/ui/modules/apps/BeamForSpeedHud/way.js"

let host, front, hud, result, screen, way, bridge, chase = false
const on = {}
const lua = code => bridge.api && bridge.api.engineLua && bridge.api.engineLua(code)

export function onLoad() {
  if (host) return
  bridge = useBridge()
  host = document.createElement("div")
  host.style.cssText = "position:fixed;inset:0;z-index:0;pointer-events:none;"
  document.body.prepend(host) // first, so that menus and messages are always in front of it
  const onShown = yes => lua(`if beamforspeed_main then beamforspeed_main.hudShown(${yes ? "true" : "false"}) end`)
  hud = window.BeamForSpeedHud.create(host, { fonts: "/ui/common/", onShown })
  window.BeamForSpeedHudOnScreen = true
  // the page after a chase or a race. While it stands there the big display keeps its own final screen away
  result = window.BeamForSpeedResult.create(host, { fonts: "/ui/common/", onShown: yes => bridge.events.emit("BeamForSpeedResultShown", yes) })
  // the loading screen covers everything, also menus (12000), but not the loading screen of the game itself (13000): that one is on top until the map is there
  front = document.createElement("div")
  front.style.cssText = "position:fixed;inset:0;z-index:12500;pointer-events:none;"
  document.body.append(front)
  screen = window.BeamForSpeedLoading.create(front, { fonts: "/ui/common/", heard: n => lua(`if beamforspeed_loading then beamforspeed_loading.heard(${n}) end`) })
  const setUnits = () => { try { hud.units(bridge.units.speed(1).unit === "mph" ? "imperial" : "metric") } catch (e) { /* stays metric */ } }
  setUnits()
  on.BeamForSpeedHud = data => { if (data && data.key) hud.key(data.key); hud.feed(data) }
  on.BeamForSpeedPose = data => hud.pose(data) // with every picture of the game: where the car of a racer is, for the panel beside it
  way = window.BeamForSpeedWay.create() // the race and the directions on the small map of Velocity UI
  on.BeamForSpeedWay = data => way.feed(data)
  on.velocityuiMinimapData = data => way.middle(data)
  on.BeamForSpeedResult = data => result.feed(data)
  on.BeamForSpeedLoading = data => screen.feed(data)
  on.PoliceChaseHud = data => { // the same words the big display gets, here only to know if there is a chase
    const now = !!data && !!data.on && !data.idle
    if (now !== chase) { chase = now; hud.chase(now); result.chase(now) }
  }
  on.SettingsChanged = () => setTimeout(setUnits, 0)
  on.UiAppsRouteUpdate = data => data && typeof data.shown === "boolean" && (hud.allow(data.shown), result.allow(data.shown)) // away while a menu is open
  for (const name in on) bridge.events.on(name, on[name])
}

export function onUnload() {
  if (!host) return
  for (const name in on) { bridge.events.off(name, on[name]); delete on[name] }
  hud.destroy(); result.destroy(); screen.destroy(); way.destroy()
  host.remove(); front.remove()
  host = front = hud = result = screen = way = null
  chase = false
  window.BeamForSpeedHudOnScreen = false
}
