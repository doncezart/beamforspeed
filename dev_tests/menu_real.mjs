// Our button and page inside the game's own menu code, without the game: node dev_tests/menu_shots.mjs <folder> 1920x1080 real
// The page of the game is loaded as it is; only the engine behind it is played by the few answers in fake().
export default async function real({ open, run, later, picture, check, said, missing, send, problems }) {
  await send("Page.addScriptToEvaluateOnNewDocument", { source: `(${fake})()` })
  await send("Emulation.setFocusEmulationEnabled", { enabled: true })
  await open("/ui/entrypoints/main/index.html", 500)
  const tick = check; check = (ok, name) => { said.push('AFTER ' + name); return tick(ok, name) }
  const until = async (test, ms) => { for (let t = 0; t < ms; t += 250) { if (await run(`!!(${test})`)) return true; await later(250) } return false }
  let here = false // the engine sends the address again when nothing happens
  for (let i = 0; i < 7 && !here; i++) { here = await until("document.querySelector('.mainmenu-container')", 3500); if (!here) await run("window.ROUTE && window.multihookUpdate && window.GO('menu')") }
  check(here, "the game's main menu is drawn")
  if (here) {
    check(await until("document.querySelector('.stage > .primary > .bfs-tile.wide')", 6000), "our button is a row in it")
    await run("for (const e of document.querySelectorAll('#ui-boot, .app-splashscreen')) e.style.display = 'none'") // the start screen waits for an engine. Hidden, not removed: the page still works with it
    await later(1500)
    await picture("real_mainmenu")
    check(await run("window.ROUTES.some(r => r.name === 'menu.beamforspeed') && window.CALLS.every(c => !/registerModRoutes.*error/.test(c))"), "our page has its address")
    await run("document.querySelector('.stage > .primary').classList.replace('primary', 'secondary')")
    check(await until("document.querySelector('.mods-top .bfs-tile:not(.wide)')", 3000), "a menu that looks different: our button waits small at the top left")
    await picture("real_unknown")
    await run("document.querySelector('.stage > .secondary').classList.replace('secondary', 'primary')")
    check(await until("document.querySelector('.stage > .primary > .bfs-tile.wide')", 3000), "and goes back into the row when it is there again")
    await run("document.querySelector('.bfs-tile').click()")
    check(await until("document.querySelector('.bfs-title .bfsm .bfsm-list')", 5000), "a click on it opens the title screen")
    check(await run("!document.querySelector('.mainmenu-container')"), "and the main menu is gone")
    await later(1300)
    await picture("real_title")
    const pad = async name => { await run(`window.PRESS("${name}")`); await later(150) }
    const text = () => run("document.querySelector('.bfsm .on[data-do]')?.innerText.replace(/\\s+/g, ' ').trim().toLowerCase() || ''")
    const before = await text()
    await pad("focus_d")
    check(before === "play" && await text() === "how to play", `the gamepad moves one down: ${before} -> ${await text()}`)
    await pad("focus_u"); await pad("ok"); check(await until("document.querySelector('.bfsm-modes')", 1500), "ok opens the three modes"); await later(1200); await picture("real_play")
    await pad("back"); check(await until("document.querySelector('.bfsm-list')", 1500) && await run("window.ROUTE === 'menu.beamforspeed'"), "back goes one page back and stays on the title screen")
    await pad("back"); check(await until("window.ROUTE === 'menu' && document.querySelector('.mainmenu-container')", 4000), "back again: the main menu")
    check(await until("document.querySelectorAll('.bfs-tile').length === 1 && document.querySelector('.stage > .primary > .bfs-tile.wide')", 4000), "with exactly one button of ours")
    await run("window.GO('menu.others')"); await later(1500)
    check(await run("!document.querySelector('.bfs-tile')"), "no button of ours while More is open")
    check(await run("[...document.querySelectorAll('.mainmenu-container *')].some(e => e.children.length === 0 && /Beam for Speed/i.test(e.textContent))"), "but one more way in under More")
    await picture("real_more")
    await run("window.GO('menu')"); await later(4500)
    if (process.env.SHOW) console.log("nav", await run(`(async () => { const c = await window.__bngRuntime.loadModule("/ui/ui-vue/src/services/crossfire.js"), t = document.querySelector(".bfs-tile"), r = t.getBoundingClientRect(); return JSON.stringify({ nav: c.isNavigable(t), fast: c.isVisibleFast(t), avail: c.isAvailable(t), noOcc: c.isAvailable(t, true), occluded: c.isOccluded(t), rect: [r.left, r.top, r.width, r.height], at: document.elementFromPoint(r.left + 300, r.top + 40)?.className, n: document.querySelectorAll(".bfs-tile").length, down: c.collectRects("down").down.map(l => l.dom.className.slice(0, 40)) }) })()`))
    let steps = 0
    for (; steps < 8 && !await run("document.activeElement?.classList.contains('bfs-tile')"); steps++) { await run('window.PRESS("focus_' + "dlrdludd"[steps] + '")'); await later(200); if (process.env.SHOW) console.log("   on", await run("document.activeElement?.className + ' | ' + document.activeElement?.innerText?.trim().slice(0, 30)")) }
    check(await run("document.activeElement?.classList.contains('bfs-tile')"), `the gamepad reaches our button (${steps} times down)`); await later(300); await picture("real_focus")
    await run('window.PRESS("ok")')
    check(await until("window.ROUTE === 'menu.beamforspeed'", 3000), "ok on it opens the title screen")
    await run("window.GO('menu')"); await later(800)
    await run("window.WANTS = true; window.GO('menu.others')"); await later(500); await run("window.GO('menu')")
    check(await until("window.ROUTE === 'menu.beamforspeed'", 4000), "back from a game: the title screen opens by itself")
    check(await until("document.querySelector('.bfsm .bfsm-list')", 4000), "with its list"); await later(1200)
    await pad("ok"); await pad("focus_r"); await pad("ok"); check(await until("document.querySelector('.bfsm-slots')", 1500), "and the gamepad still works there: the saves of the career")
  }
  for (const card of ["PauseCard", "KeysCard", "OptionsCard"]) check(await run(`window.__bngRuntime.loadModule("/ui/ui-vue/mods/beamforspeedmenu/${card}.vue").then(m => !!m.default, e => String(e))`) === true, `${card}.vue for the pause menu can be used`)
  // the cards of the pause menu, side by side: freeplay, career, options
  await run(`(async () => {
    const load = p => window.__bngRuntime.loadModule(p), dir = "/ui/ui-vue/mods/beamforspeedmenu/", { createApp } = await load("vue")
    const page = document.createElement("div"); page.style.cssText = "position:fixed;inset:0;z-index:99999;background:#1b1f24;display:grid;grid-template-columns:repeat(3,30rem);gap:3rem;padding:4rem;align-items:start"; document.body.append(page)
    for (const [card, mode] of [["PauseCard", "freeplay"], ["PauseCard", "career"], ["OptionsCard", ""], ["KeysCard", ""]]) { window.MODE = mode; const e = document.createElement("div"); e.style.background = "#0008"; page.append(e); createApp((await load(dir + card + ".vue")).default).mount(e); await new Promise(r => setTimeout(r, 500)) }
  })().catch(e => { window.CARDS = String(e && e.stack || e) })`)
  await later(700); await picture("real_cards"); { const e = await run("window.CARDS || ''"); check(!e, "the cards of the pause menu are drawn " + e) }
  await run("for (const q of ['.bfs-pause .bng-button', '.bfs-options .bng-switch']) document.querySelector(q).classList.add('focus-visible')"); await later(300); await picture("real_cards_focus")
  const ours = said.filter(s => /^(error|warning)/.test(s) && /beamforspeed|bfs|Beam for Speed|\[MOD\]/i.test(s))
  console.log(ours.length ? "ABOUT US:\n" + ours.slice(0, 12).join("\n").slice(0, 4000) : "the page says nothing bad about us")
  if (process.env.SHOW) console.log('WHEN', said.filter(s => /^(AFTER|error)/.test(s)).map(s => s.slice(0, 110).split('\n')[0]).join('\n     '))
  const other = said.filter(s => /^error/.test(s) && !ours.includes(s))
  console.log(`other errors on the page, most of them because no engine is there: ${other.length}`)
  if (process.env.SHOW) console.log(other.join('\n').slice(0, 5000), '\n', said.filter(s => /boot/i.test(s)).join('\n').slice(0, 2000))
  if (!here) console.log(said.slice(-30).join("\n").slice(0, 6000), "\n404:", [...missing].slice(0, 30).join(" "), "\n", [...problems].slice(0, 8).join("\n").slice(0, 3000), "\nASKED\n", await run("[...new Set(window.CALLS)].slice(-50).join('\\n').slice(0, 5000)"))
  const mine = [...problems].filter(p => /beamforspeed|BeamForSpeed/i.test(p))
  problems.clear(); mine.forEach(p => problems.add(p))
}

function fake() {
  if (!location.pathname.includes("entrypoints/main")) return
  const files = root => { const x = new XMLHttpRequest(); x.open("GET", "/__files?root=" + encodeURIComponent(root), false); x.send(); return JSON.parse(x.responseText) }
  window.CALLS = []; window.ROUTES = []; window.ROUTE = null; window.WANTS = false
  let cfg = null, turn = 0, texts = null
  const event = (name, ...args) => window.multihookUpdate ? window.multihookUpdate([[name, args]]) : setTimeout(() => event(name, ...args), 50)
  const lists = { includes: [], excludes: [] }
  window.GO = name => {
    const page = window.ROUTES.find(r => r.name === name), meta = page ? page.meta : {}
    const resolved = { name, screenId: name, params: {}, ui: { uiTypes: ["vue"], uiTypesFilter: "only", infoBar: { visible: true }, topBar: { visible: true }, uiApps: { shown: false }, ...meta }, scopeTree: meta.luaRoute?.scopeTree || { root: {} }, meta: {} }
    window.ROUTE = name
    event("ui_router_routeChange", { request: { name, params: {} }, resolved, toRoute: { name, params: {} }, transitionId: "t" + ++turn })
    setTimeout(() => event("ui_router_routeData", { namespace: "menu", route: resolved, scopeTree: resolved.scopeTree, data: {}, status: "mounted-ready" }), 200)
  }
  const mods = () => { const out = {}; for (const f of files("/ui/ui-vue/mods")) { const p = f.split("/"); if (p.length >= 6) (out[p[4]] ||= { path: "/ui/ui-vue/mods/" + p[4], files: [] }).files.push(f.slice(("/ui/ui-vue/mods/" + p[4]).length)) } return out }
  const state = () => ({ slots: [{ n: 1, state: "ok", money: 18450, heat: 10, escaped: 14, busted: 2, jobs: 9, time: "3 h 12 min", car: "Ibishu 200BX", carPicture: "/vehicles/bx/200bx_base_M.jpg", map: "italy", mapTitle: "Italy", mapPicture: "/levels/italy/italy_preview0.jpg" }, { n: 2, state: "empty" }, { n: 3, state: "empty" }], last: 1, maps: [], cars: {}, start: 1500, keys: {} })
  const asJs = s => { // a Lua table of texts and lists, as the page writes it, back to an object
    try { return new Function("return " + s.replace(/\["([^"]+)"\]=/g, '"$1":').replace(/\bnil\b/g, "null").replace(/\{(?=\s*["{]?[^:{}]*(?:[,}]))(?![^{}]*":)([^{}]*)\}/g, "[$1]"))() } catch (e) { return null }
  }
  const answer = cmd => {
    if (cmd.includes("util_datastore")) return null // the page stores its compiled code there: the calls written in that code are not calls
    if (cmd.includes("setUiRuntimeBundled")) { const pick = n => (cmd.match(new RegExp(`${n}"?\\]?\\s*=\\s*\\{([^}]*)\\}`)) || [, ""])[1].split(",").map(s => s.trim().replace(/^"|"$/g, "")).filter(Boolean); cfg = { includes: pick("includes"), excludes: pick("excludes"), stat: pick("statExts"), style: pick("styleExts") }; return null }
    if (cmd.includes("getUiRuntimeFileList")) {
      if (!cfg) return []
      const ext = f => f.split(".").pop().toLowerCase(), under = (f, l) => l.some(p => f.startsWith(p))
      return cfg.includes.flatMap(r => files(r)).filter(f => cfg.stat.includes(ext(f)) && (under(f, cfg.excludes) || cfg.style.includes(ext(f)))).map(path => ({ path, mtime: 1 }))
    }
    if (cmd.includes("getUiRuntimeRevisions")) return {}
    if (cmd.includes("getVueMods")) return mods()
    if (cmd.includes("isLuaReady")) return true
    if (cmd.includes("registerModRoutes")) { const r = asJs(cmd.slice(cmd.indexOf(",") + 1, cmd.lastIndexOf(")"))); const name = (cmd.match(/\["name"\]="([^"]+)"/) || [])[1]; window.ROUTES.push({ name, meta: { infoBar: { visible: false }, topBar: { visible: false }, luaRoute: { scopeTree: { "beamforspeed-title": {} } } } }); return { success: true } }
    if (/routeChangeComplete/.test(cmd)) return { success: true }
    if (/ui_router\.navigate\(/.test(cmd)) { const n = (cmd.match(/navigate\("([^"]+)"/) || [])[1]; setTimeout(() => window.GO(n), 20); return { success: true } }
    if (/ui_router\.back\(|scopeBack|navigateBack/.test(cmd)) { setTimeout(() => window.GO("menu"), 20); return { success: true } }
    if (/uiReady\("vue"\)/.test(cmd)) { setTimeout(() => window.GO("menu"), 50); return null }
    if (/beamforspeed_career\.state\(/.test(cmd)) return state()
    if (/beamforspeed_career\.getRun\(/.test(cmd)) return window.MODE ? { mode: window.MODE, rules: window.MODE === "freeplay" ? "realistic" : "arcade", map: "Italy", money: 18450, time: "41 min", heat: 7, keys: {} } : null
    if (/beamforspeed_career\.debug\(/.test(cmd)) return false
    if (/beamforspeed_career\.wants\(/.test(cmd)) { const w = window.WANTS; window.WANTS = false; return w }
    if (/getLocale\(/.test(cmd)) return texts ||= Object.assign({}, ...files("/locales/translations/en-US").reverse().map(f => { const x = new XMLHttpRequest(); x.open("GET", f, false); x.send(); try { return JSON.parse(x.responseText.replace(/,(\s*[}\]])/g, "$1")) } catch { return {} } }))
    if (/hardwareinfo/.test(cmd)) return { globalState: "ok" }
    if (/isSimpleMenu|isActive|getCefDevConsoleOpen/.test(cmd)) return false
    return null
  }
  const lua = code => {
    const m = code.match(/^guihooks\.trigger\("onBNGAPICallback",(\d+),([\s\S]*)\)$/)
    window.CALLS.push((m ? m[2] : code).slice(0, 300))
    const a = answer(m ? m[2] : code)
    if (m) setTimeout(() => event("onBNGAPICallback", Number(m[1]), a), 0)
  }
  // a key of the gamepad, as the game hands it to the page
  window.PRESS = name => { for (const value of [1, 0]) event("UINavigation", name, value) }
  window.beamng = { shipping: true, product: "drive", version: "0.41", versionshort: "0.41", buildtype: "", buildinfo: "", language: "en-US", ingame: true, clientId: 1, sendEngineLua: lua, sendGameEngine() {}, sendActiveObjectLua() {}, queueAllObjectLua() {}, subscribeToEvents() {}, requestServiceProviderInfo() {}, uiUpdate() {}, uiDestroy() {}, loadURL() {} }
  window.WebSocket = class { constructor() { this.readyState = 0 } send() {} close() {} }
}
