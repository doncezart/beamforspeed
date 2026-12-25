// The page with the cards (your cars, the crew, the rivals) gets its own address in the menus of the game. beamforspeed/deck.lua opens and leaves it,
// Screen.vue draws it. It is opened at a garage and from the phone.
import { useBridge } from "@/bridge"
import Screen from "./Screen.vue"

const SOURCE = "beamforspeed.deck", NAME = "beamforspeed-deck" // the same name as ROUTE in deck.lua
const routes = [{
  path: "/beamforspeed-deck",
  name: NAME,
  component: Screen,
  meta: {
    infoBar: { visible: false, showSysInfo: false },
    topBar: { visible: false },
    uiApps: { shown: false },
    luaRoute: { title: "Beam for Speed", backTarget: "play", scopeTree: { "beamforspeed-deck": {} } },
  },
}]
let added = false

export async function onLoad() {
  const { lua } = useBridge()
  try {
    window.bngRoutes.add([{ path: SOURCE, routes }])
    const result = await lua.extensions.ui_router_routeManager.registerModRoutes(SOURCE, routes.map(({ name, path, meta }) => ({ name, path, meta })))
    if (!result || !result.success) throw new Error(JSON.stringify(result && result.errors))
    added = true
  } catch (e) {
    console.error("Beam for Speed: the page with the cards could not be added.", e) // deck.lua sees that the screen does not come and lets the player out
    try { window.bngRoutes.remove([SOURCE]) } catch (e2) { /* it was never there */ }
  }
}

export async function onUnload() {
  if (!added) return
  added = false
  const { lua } = useBridge()
  try { window.bngRoutes.remove([SOURCE]) } catch (e) { /* gone already */ }
  try { await lua.extensions.ui_router_routeManager.unregisterModRoutes(SOURCE, { fallbackRoute: "play" }) } catch (e) { /* gone already */ }
}
