// Our garage page inside the game's own menu code, without the game: node dev_tests/garage_shots.mjs <folder> 1920x1080 real
// The page of the game is loaded as it is; the engine behind it is played by fake() of menu_real.mjs, tuning.lua by the few messages here.
import { readFileSync } from "node:fs"
import { join, dirname } from "node:path"
import { fileURLToPath } from "node:url"

export default async function real({ site, run, later, picture, check, said, problems, send }) {
  const text = readFileSync(join(dirname(fileURLToPath(import.meta.url)), "menu_real.mjs"), "utf8"), at = text.indexOf("function fake()")
  await send("Page.addScriptToEvaluateOnNewDocument", { source: `(${text.slice(at)})()` })
  await send("Emulation.setFocusEmulationEnabled", { enabled: true })
  await send("Page.navigate", { url: site + "/ui/entrypoints/main/index.html" })
  const until = async (test, ms) => { for (let t = 0; t < ms; t += 250) { if (await run(`!!(${test})`)) return true; await later(250) } return false }
  let here = false
  for (let i = 0; i < 7 && !here; i++) { here = await until("document.querySelector('.mainmenu-container')", 3500); if (!here) await run("window.ROUTE && window.multihookUpdate && window.GO('menu')") }
  check(here, "the game's menu code runs")
  if (!here) return
  await run("document.querySelector('#ui-boot')?.remove(); document.querySelector('.app-splashscreen')?.remove(); document.body.style.background = '#4a5058'")
  await run('window.PRESS("focus_d")'); await later(300) // the start screen of the game keeps the first key for itself
  check(await run("window.ROUTES.some(r => r.name === 'beamforspeed-garage')"), "the garage has its address")
  await run("window.ROUTES.find(r => r.name === 'beamforspeed-garage').meta.luaRoute.scopeTree = { 'beamforspeed-garage': {} }; window.CALLS.length = 0; window.GO('beamforspeed-garage')")
  check(await until("document.querySelector('.bfs-garage .bfsg')", 6000), "Lua opens it, it is on the screen")
  check(await until("window.CALLS.some(c => c.includes('beamforspeed_tuning.ready()'))", 1500), "and says that it is ready")
  const stats = "{ now: { bars: { speed: .4, accel: .4, handling: .5, brakes: .4, tough: .5 }, power: 95000, kg: 1016, time: 7.6 }, new: { bars: { speed: .4, accel: .4, handling: .5, brakes: .4, tough: .5 }, power: 95000, kg: 1016, time: 7.6 } }"
  await run(`window.TELL = d => window.multihookUpdate([["BeamForSpeedGarage", [d]]]);
    TELL({ kind: "state", phase: "look", black: false, money: 5000, cat: "bumpers", car: "Ibishu Covet", ask: false, undo: false, bill: { total: 0, lines: {} }, stats: ${stats}, cats: [{ id: "paint", name: "Paint", group: "LOOKS" }, { id: "bumpers", name: "Bumpers", group: "LOOKS" }, { id: "hood", name: "Hood", group: "LOOKS" }] });
    TELL({ kind: "list", cat: "bumpers", items: [{ n: 3, name: "Front Bumper", chosen: 1, fitted: 1, options: [{ name: "Front Bumper", price: 300 }, { name: "Race Front Bumper", price: 900 }] }] })`)
  await later(2500)
  check(await run("document.querySelectorAll('.bfsg .cat').length") === 4, "what Lua says is drawn")
  const last = async name => await run(`window.CALLS.filter(c => c.includes('beamforspeed_tuning.${name}(')).pop() || ''`)
  const press = async n => { await run(`window.PRESS("${n}")`); await later(220) }
  await press("ok"); check((await last("look")).includes("look(3,1)"), "ok opens the category: " + await last("look"))
  await press("focus_d"); check((await last("look")).includes("look(3,2)"), "down: the next part is looked at: " + await last("look"))
  await picture("real")
  await press("ok"); check((await last("choose")).includes("choose(3,2)"), "ok takes it")
  await run(`window.multihookUpdate([["UINavigation", ["rotate_h_cam", 0.8]]])`); await later(300); await run(`window.multihookUpdate([["UINavigation", ["rotate_h_cam", 0]]])`); await later(100)
  check(/orbit\(-/.test(await last("orbit")), "the right stick turns the camera: " + await last("orbit"))
  await press("back"); check((await last("look")).includes("look(3,0)") && await run("window.ROUTE === 'beamforspeed-garage'"), "back: one step, and the page stays")
  await press("menu"); check((await last("leave")).includes("leave()") && await run("window.ROUTE === 'beamforspeed-garage' && !!document.querySelector('.bfsg')"), "Escape again: asks Lua to leave, the page waits for it")
  // in the running game Escape never gets to a page: its menu code calls Lua, and tuning.lua hands the key back to us
  await later(300); await run("window.bngIntroShown = true; window.CALLS.length = 0"); await press("menu")
  const angular = await run("!!window.globalAngularRootScope")
  check(!angular || (await run("window.CALLS.some(c => c.includes('toggleMenu'))")) && !(await last("leave")), "Escape in the game: goes to Lua and not to us" + (angular ? "" : " (not here, the old menu code is missing)"))
  await run('window.CALLS.length = 0; TELL({ kind: "key", name: "back" })'); await later(300)
  check((await last("heard")).includes("heard()") && (await last("leave")).includes("leave()"), "the key from Lua: answered, and one step back")
  await run("window.GO('menu')"); check(await until("!document.querySelector('.bfsg')", 4000), "when Lua leaves, the page is gone")
  check((await last("gone")).includes("gone()"), "and says so")
  const ours = said.filter(s => /^(error|warning)/.test(s) && /beamforspeed-?garage|BeamForSpeedGarage|bfsg/i.test(s))
  console.log(ours.length ? "ABOUT US:\n" + ours.slice(0, 12).join("\n").slice(0, 3000) : "the page says nothing bad about us")
  const mine = [...problems].filter(p => /beamforspeed-?garage|BeamForSpeedGarage/i.test(p))
  problems.clear(); mine.forEach(p => problems.add(p))
}
