// Beam for Speed in the main menu, only through the places the game has for mods (its ui/ui-vue/mods/README.md):
//   Tile.vue    sits in the slot "mainmenu.top" and shows the big button
//   here        our page gets its own address, menu.beamforspeed, and a second button under "More"
// Nothing of the game's own menu is changed. If one of these places is gone after an update, the others still work.
import { useBridge } from "@/bridge"
import { SCREEN, go } from "./career.js"
import Screen from "./Screen.vue"

const SOURCE = "beamforspeed.routes"
const routes = [{
  path: "/beamforspeed",
  name: SCREEN,
  component: Screen,
  meta: {
    infoBar: { visible: false, showSysInfo: false },
    topBar: { visible: false },
    uiApps: { shown: false },
    luaRoute: { title: "Beam for Speed", backTarget: "menu", scopeTree: { "beamforspeed-title": {} } },
  },
}]

let added = false
const moreButton = add => { try { add({ title: "Beam for Speed", iconId: "raceFlag", action: () => go(SCREEN) }) } catch (e) { /* the tile is still there */ } }

export async function onLoad() {
  const { events, lua } = useBridge()
  try {
    window.bngRoutes.add([{ path: SOURCE, routes }])
    const result = await lua.extensions.ui_router_routeManager.registerModRoutes(SOURCE, routes.map(({ name, path, meta }) => ({ name, path, meta })))
    if (!result || !result.success) throw new Error(JSON.stringify(result && result.errors))
    added = true
  } catch (e) {
    console.error("Beam for Speed: the title screen could not be added to the menu.", e)
    try { window.bngRoutes.remove([SOURCE]) } catch (e2) { /* it was never there */ }
    return // without the page a button would lead nowhere
  }
  window.BeamForSpeedMenuReady = true // the tile looks for this
  events.on("MainMenuButtons", moreButton)
  events.emit("BroadcastMainMenuButtons")
}

export async function onUnload() {
  const { events, lua } = useBridge()
  window.BeamForSpeedMenuReady = false
  events.off("MainMenuButtons", moreButton)
  if (!added) return
  added = false
  try { window.bngRoutes.remove([SOURCE]) } catch (e) { /* gone already */ }
  try { await lua.extensions.ui_router_routeManager.unregisterModRoutes(SOURCE, { fallbackRoute: "menu" }) } catch (e) { /* gone already */ }
}
