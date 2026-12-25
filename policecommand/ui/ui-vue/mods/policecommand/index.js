// Puts the police chase display on the screen by itself. The game runs onLoad of every /ui/ui-vue/mods/<name>/index.js when its page starts
// (see the README there), so nobody has to add an app to a layout, and no layout and no setting is changed.
// It stays invisible, and costs nothing, until the first message of a chase arrives.
import { useBridge } from "@/bridge"
import "/ui/modules/apps/BeamForSpeedStyle/style.js"
import "/ui/modules/apps/PoliceChaseHud/hud.js"

const STREAMS = ["engineInfo", "electrics"]
let host, hud, bridge, listening = false, hidApps = false, wantHide = false, shown = false, mode = false
const on = {}

// The game's own gauges make room while the display is there. This only lasts until the chase is over and is not saved anywhere.
function makeRoom() {
  const hide = shown && wantHide
  if (hide === hidApps) return
  hidApps = hide
  bridge.events.emit("ShowApps", !hide)
}

function onShown(yes) {
  shown = yes
  // the plain messages of the mod step aside only while this display is really there
  if (bridge.api && bridge.api.engineLua) bridge.api.engineLua(`if policecommand_boxTest and policecommand_boxTest.hudShown then policecommand_boxTest.hudShown(${yes ? "true" : "false"}) end`)
  if (yes !== listening) { // speed and revs are only asked for while they are needed
    listening = yes
    if (yes) bridge.streams.add(STREAMS)
    else bridge.streams.remove(STREAMS)
    // damage is only sent when it changes, so ask once for what is broken already
    if (yes && bridge.api && bridge.api.activeObjectLua) bridge.api.activeObjectLua("if damageTracker then damageTracker.sendNow() end")
  }
  makeRoom()
}

export function onLoad() {
  if (host) return
  bridge = useBridge()
  host = document.createElement("div")
  host.style.cssText = "position:fixed;inset:0;z-index:0;pointer-events:none;"
  document.body.prepend(host) // first, so that menus and messages are always in front of it
  hud = window.PoliceChaseHud.create(host, { fonts: "/ui/common/", onShown })
  window.PoliceChaseHudOnScreen = true

  const setUnits = () => { try { hud.units(bridge.units.speed(1).unit === "mph" ? "imperial" : "metric") } catch (e) { /* stays km/h */ } }
  setUnits()
  // In Beam for Speed the display goes on after a chase, so the game's gauges must not flash up when the last message of the chase comes
  on.PoliceChaseHud = data => { if (!(mode && data && data.on === false)) wantHide = !!(data && data.hideStock); hud.feed(data); makeRoom() }
  on.BeamForSpeedHud = data => { mode = !!(data && data.on); hud.car(data) } // nitrous, fuel, lamps, places: part of this display
  on.BeamForSpeedPose = data => hud.pose(data) // where the car is, with every picture of the game
  on.BeamForSpeedResultShown = yes => hud.result(yes) // said by ../beamforspeed/index.js: the page with the result is there, so no final screen here
  on.PoliceChaseRoads = list => hud.roads(list)
  on.onStreamsUpdate = data => listening && hud.streams(data)
  on.SettingsChanged = () => setTimeout(setUnits, 0) // after the page has taken over the new settings itself
  on.UiAppsRouteUpdate = data => data && typeof data.shown === "boolean" && hud.allow(data.shown) // away while a menu is open
  for (const name in on) bridge.events.on(name, on[name])
}

export function onUnload() {
  if (!host) return
  for (const name in on) { bridge.events.off(name, on[name]); delete on[name] }
  hud.destroy() // also gives the gauges and the streams back
  host.remove()
  host = hud = null
  window.PoliceChaseHudOnScreen = false
}
