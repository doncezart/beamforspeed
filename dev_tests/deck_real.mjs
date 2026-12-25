// Our page with the cards inside the game's own menu code, without the game: node dev_tests/deck_shots.mjs <folder> 1920x1080 real
// The page of the game is loaded as it is; the engine behind it is played by fake() of menu_real.mjs, deck.lua by the few messages here.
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
  check(await run("window.ROUTES.some(r => r.name === 'beamforspeed-deck')"), "the page has its address")
  await run("window.ROUTES.find(r => r.name === 'beamforspeed-deck').meta.luaRoute.scopeTree = { 'beamforspeed-deck': {} }; window.CALLS.length = 0; window.GO('beamforspeed-deck')")
  check(await until("document.querySelector('.bfs-deck .bfsd')", 6000), "Lua opens it, it is on the screen")
  check(await until("window.CALLS.some(c => c.includes('beamforspeed_deck.ready()'))", 1500), "and says that it is ready")
  await run(`window.TELL = d => window.multihookUpdate([["BeamForSpeedDeck", [d]]]);
    TELL({ kind: "page", page: "cars", title: "Your cars", sub: "Every car has its own heat", money: 5000, at: 1, cards: [{ id: "car1", name: "Ibishu Covet", icon: "car", heat: 3, heatPart: .5, heatName: "Known", actions: [{ id: "plates", text: "New plates", price: 420 }] }, { id: "car2", name: "Ibishu 200BX", icon: "car", actions: [{ id: "drive", text: "Drive it" }, { id: "sell", text: "Sell it", gain: 900, sure: true }] }] })`)
  await later(1200)
  check(await run("document.querySelectorAll('.bfsd .card').length") === 2, "what Lua says is drawn")
  const last = async name => await run(`window.CALLS.filter(c => c.includes('beamforspeed_deck.${name}(')).pop() || ''`)
  const press = async n => { await run(`window.PRESS("${n}")`); await later(220) }
  await press("focus_r"); await press("ok"); check((await last("act")).includes('act("car2","drive")'), "right and ok: " + await last("act"))
  await picture("real")
  await press("back"); check((await last("back")).includes("back()") && await run("window.ROUTE === 'beamforspeed-deck'"), "back asks Lua, the page waits for it")
  await run('window.CALLS.length = 0; TELL({ kind: "key", name: "back" })'); await later(300)
  check((await last("heard")).includes("heard()") && (await last("back")).includes("back()"), "Escape from Lua: answered, and one step back")
  await run("window.GO('menu')"); check(await until("!document.querySelector('.bfsd')", 4000), "when Lua leaves, the page is gone")
  check((await last("gone")).includes("gone()"), "and says so")
  const ours = said.filter(s => /^(error|warning)/.test(s) && /beamforspeed-?deck|BeamForSpeedDeck|bfsd/i.test(s))
  console.log(ours.length ? "ABOUT US:\n" + ours.slice(0, 12).join("\n").slice(0, 3000) : "the page says nothing bad about us")
  const mine = [...problems].filter(p => /beamforspeed-?deck|BeamForSpeedDeck/i.test(p))
  problems.clear(); mine.forEach(p => problems.add(p))
}
