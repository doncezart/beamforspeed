// Pictures and tests of the title screen with the Edge that comes with Windows.
//   node dev_tests/menu_shots.mjs <folder for the pictures> [1920x1080] [scene,scene...]
//   node dev_tests/menu_shots.mjs serve      only the server, to try it by hand (Ctrl+C ends it)
// A small local server puts our ui folder over the game's own one (only read) and takes maps and cars from <folder>/vfs (or VFS=folder).
//   JS=/path  shows another menu.js, to compare. Scenes smooth (fast keys, presses while something moves, layout, frame times) and film (what a move looks like)
import { spawn } from "node:child_process"
import { createServer } from "node:http"
import { mkdirSync, writeFileSync, mkdtempSync, readFileSync, rmSync, existsSync, statSync, readdirSync } from "node:fs"
import { join, resolve, dirname, extname, normalize, relative } from "node:path"
import { fileURLToPath } from "node:url"
const here = dirname(fileURLToPath(import.meta.url)), GAME = "C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive"
const [, , out = "serve", size = "1920x1080", names = "home,play,career,rts,free,garage,gend,versions,search,slots,ask,maps,cars,message,keys"] = process.argv
const [W, H] = size.split("x").map(Number), later = ms => new Promise(r => setTimeout(r, ms))
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".json": "application/json", ".svg": "image/svg+xml", ".png": "image/png", ".jpg": "image/jpeg", ".webp": "image/webp", ".ttf": "font/ttf", ".otf": "font/otf", ".woff2": "font/woff2", ".wasm": "application/wasm" }
const roots = [join(here, "../policecommand"), process.env.VFS || (out === "serve" ? null : join(out, "vfs")), GAME].filter(Boolean)
const missing = new Set()
const server = createServer((q, a) => {
  const path = normalize(decodeURIComponent(q.url.split("?")[0])).replace(/\\/g, "/")
  if (path === "/__files") { // what the game answers when the page asks for the files of a folder
    const root = new URL(q.url, "http://x").searchParams.get("root"), found = new Set()
    for (const r of [join(here, "../policecommand"), GAME]) {
      const walk = d => { let all = []; try { all = readdirSync(d, { withFileTypes: true }) } catch { return } for (const e of all) e.isDirectory() ? walk(join(d, e.name)) : found.add("/" + relative(r, join(d, e.name)).replace(/\\/g, "/")) }
      walk(join(r, root))
    }
    a.writeHead(200, { "content-type": "application/json" })
    return a.end(JSON.stringify([...found]))
  }
  const tries = path.startsWith("/dev_tests/") ? [join(here, "..", path)] : roots.map(r => join(r, path))
  const file = path.includes("..") ? null : tries.find(f => existsSync(f) && statSync(f).isFile())
  if (!file) { missing.add(path); a.writeHead(404); return a.end() }
  a.writeHead(200, { "content-type": TYPES[extname(file).toLowerCase()] || "application/octet-stream", "cache-control": "no-store" })
  a.end(readFileSync(file))
})
await new Promise(ok => server.listen(0, "127.0.0.1", ok))
const site = `http://127.0.0.1:${server.address().port}`
if (out === "serve") console.log(`${site}/dev_tests/menu_preview.html`)
else await shoot()

async function shoot() {
  mkdirSync(out, { recursive: true })
  const profile = mkdtempSync(join(resolve(out), "_edge_"))
  const edge = spawn("C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe", ["--headless=new", "--remote-debugging-port=0", "--no-first-run", "--disable-extensions", "--hide-scrollbars", "--mute-audio", `--window-size=${W},${H}`, `--user-data-dir=${profile}`, "about:blank"], { stdio: "ignore" })
  let ws, id = 0, bad = 0
  const waiting = new Map(), problems = new Set(), said = []
  const send = (method, params = {}) => new Promise(ok => { waiting.set(++id, ok); ws.send(JSON.stringify({ id, method, params })) })
  async function finish(code) { // ends the browser it started, and only that one
    try { await Promise.race([send("Browser.close"), later(1500)]) } catch {}
    try { edge.kill() } catch {}
    await later(800)
    try { rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }) } catch { console.log("left over: " + profile) }
    process.exit(code)
  }
  setTimeout(() => { console.log("too slow, stopped"); finish(1) }, 95000).unref()
  let port
  for (let i = 0; i < 100 && !port; i++) { await later(150); try { port = readFileSync(join(profile, "DevToolsActivePort"), "utf8").split("\n")[0].trim() } catch {} }
  if (!port) { console.log("the browser did not start"); await finish(1) }
  ws = new WebSocket((await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(p => p.type === "page").webSocketDebuggerUrl)
  await new Promise(ok => (ws.onopen = ok))
  ws.onmessage = e => {
    const m = JSON.parse(e.data)
    if (m.id) waiting.get(m.id)?.(m.result ?? m)
    else if (m.method === "Runtime.exceptionThrown") problems.add(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text)
    else if (m.method === "Log.entryAdded" && m.params.entry.level === "error") problems.add(m.params.entry.text + " " + (m.params.entry.url || ""))
    else if (m.method === "Runtime.consoleAPICalled") said.push(m.params.type + ": " + m.params.args.map(a => a.value ?? a.description ?? "").join(" "))
  }
  await send("Page.enable"); await send("Runtime.enable"); await send("Log.enable")
  await send("Emulation.setDeviceMetricsOverride", { width: W, height: H, screenWidth: W, screenHeight: H, deviceScaleFactor: 1, mobile: false })
  const run = async expression => { const r = await send("Runtime.evaluate", { expression, awaitPromise: true }); if (r.exceptionDetails) problems.add(r.exceptionDetails.exception?.description || "?"); return r.result?.value }
  const open = async (path, wait = 900) => { if (process.env.JS && path.includes("menu_preview")) path += "&js=" + process.env.JS; await send("Page.navigate", { url: site + path }); await later(wait) }
  const picture = async name => { const file = `menu_${name}_${W}x${H}.png`; writeFileSync(join(out, file), Buffer.from((await send("Page.captureScreenshot", { format: "png" })).data, "base64")); console.log(file) }
  let lastOk = 0 // a page that has just opened takes no second press: somebody who plays needs about half a second too
  const nav = async list => { for (const c of list.split(" ").filter(Boolean)) { if (c === "ok") { await later(Math.max(0, lastOk + 480 - Date.now())); lastOk = Date.now() } await run(`menu.nav("${c}")`); await later(70) } }
  const check = (ok, text) => { if (!ok) bad++; console.log((ok ? "  ok    " : "  FAIL  ") + text) }
  const key = async (k, text) => { await send("Input.dispatchKeyEvent", { type: "keyDown", key: k, code: k, ...(text ? { text } : {}) }); await send("Input.dispatchKeyEvent", { type: "keyUp", key: k, code: k }) }
  const type = async text => { await later(500); for (const c of text) await key(c, c); await later(150) }
  // how to get to each page from the first one
  const WAY = { home: ["full", ""], first: ["first", ""], play: ["full", "ok"], career: ["full", "ok right"], rts: ["full", "ok left"], free: ["full", "ok ok"], freefirst: ["first", "ok ok left"], garage: ["full", "ok ok up ok"], gend: ["full", "ok ok up ok up left left ok down down down"],
    slow: ["slow", "ok ok up ok"], nocars: ["nocars", "ok ok up ok"], versions: ["full", "ok ok up ok"], search: ["full", "ok ok up ok"], long: ["full", "ok ok up ok"], slots: ["full", "ok right ok"], own: ["full", "ok right ok down left ok right"], mini: ["full", "ok right ok down right"], old: ["old", "ok right ok"], ask: ["full", "ok right ok down right ok"], freemaps: ["full", "ok ok up left ok"], maps: ["full", "ok right ok right right ok down"], maps1: ["full&maps=1", "ok ok up left ok"], maps60: ["full&maps=60", "ok ok up left ok up"], cars: ["full", "ok right ok right right ok ok right"], help: ["full", "down ok"], message: ["message", ""] }
  for (const scene of names.split(",")) {
    if (scene[0] === "/") { await open(scene, 1500); await picture(scene.replace(/\W+/g, "")); continue } // any page of the server
    if (scene === "keys") { await keys(); continue }
    if (scene === "smooth" || scene === "film") { await (await import("./menu_smooth.mjs"))[scene]({ open, run, later, check, send, out, W, H, port, old: !!process.env.JS }); continue }
    if (scene === "real") { await (await import("./menu_real.mjs")).default({ open, run, later, picture, check, said, missing, problems, send }); continue }
    await open(`/dev_tests/menu_preview.html?scene=${WAY[scene][0]}`)
    await nav(WAY[scene][1])
    if (scene === "search") await type("cov race")
    if (scene === "long") { await later(300); await type("clubsport 7"); await nav("down down") }
    if (scene === "versions") { await later(300); await nav("ok right right down") }
    if (scene === "gend") { await later(300); for (let i = 0; i < 12; i++) await nav("down") }
    await later(1100)
    await picture(scene)
  }
  // the whole way by keys, the way the game sends them, and by mouse
  async function keys() {
    const calls = () => run("JSON.stringify(CALLS)"), text = () => run("document.querySelector('.on[data-do]')?.innerText.replace(/\\s+/g,' ').trim() || ''")
    const page = "/dev_tests/menu_preview.html?scene=", FREE = '[["free","italy","bx","200bx_base_M","realistic"]]'
    const real = async () => JSON.stringify(JSON.parse(await calls()).filter(c => c[0] !== "typing"))
    const has = q => run(`!!document.querySelector('${q}')`), mouse = async at => { for (const type of ["mouseMoved", "mousePressed", "mouseReleased"]) await send("Input.dispatchMouseEvent", { type, x: at[0], y: at[1], button: type === "mouseMoved" ? "none" : "left", clickCount: 1 }) }
    const middle = async q => JSON.parse(await run(`(() => { const r = document.querySelector('${q}').getBoundingClientRect(); return JSON.stringify([r.left + r.width / 2, r.top + r.height / 2]) })()`))
    await open(page + "full")
    check((await text()).toLowerCase() === "play" && !/continue|new game/i.test(await run("document.querySelector('.bfsm-list').innerText")), "the first page: Play is marked, no Continue, no New game")
    await nav("ok ok ok"); await later(150)
    check(await calls() === FREE, "three presses start freeplay with what was chosen last: " + await calls())
    await nav("up ok ok"); check(await calls() === FREE, "while it loads nothing else can be pressed")
    await open(page + "full"); await nav("ok left"); check(/^police rts/i.test(await text()), "left of the first mode is the last one"); await nav("ok ok"); await later(100)
    check(await calls() === "[]" && await has(".bfsm-modes"), "Police RTS cannot be started")
    await open(page + "career"); await nav("ok"); check(/^career/i.test(await text()), "whoever played career last finds it marked"); await nav("ok ok"); await later(150)
    check(await calls() === '[["play",1,null]]' || await calls() === '[["play",1]]', "and goes on with the last save: " + await calls())
    await open(page + "first"); await nav("ok ok left left ok"); check(await run("document.querySelectorAll('.bfsm-rule.yes').length === 1 && document.querySelector('.bfsm-rule.yes').dataset.v") === "arcade", "arcade is chosen")
    await nav("right ok"); check(/^No resets/.test(await run("document.querySelector('.bfsm-rules p').innerText")), "the text beside the rules is the one of the chosen rule"); await nav("right ok"); await later(150); check(await calls() === '[["free","west_coast_usa","covet","type_L_M","realistic"]]', "realistic, start: " + await calls())
    await open(page + "full"); await nav("ok ok up left ok up ok"); await later(300); check(/West Coast/i.test(await run("document.querySelector('.bfsm-pickcard').innerText")) && (await text()).toLowerCase() === "start", "another map, back on Start")
    await nav("up ok"); await later(500); check((await text()).startsWith("Ibishu BX"), "the list of cars opens on the last car: " + await text())
    await nav("ok"); await later(200); check((await text()).startsWith("200BX Base (M)"), "its versions, on the last one: " + await text())
    await nav("right ok"); await later(300); await nav("ok"); await later(150)
    check(/^\[\["free","west_coast_usa","bx","(?!200bx_base_M")[^"]+","realistic"\]\]$/.test(await real()), "another version: " + await real())
    await open(page + "full"); await nav("ok ok up ok"); await type("covet race"); check(await run("document.querySelector('.bfsm-search input').value") === "covet race", "just typing searches, every letter arrives")
    const seen = await run("document.querySelectorAll('.bfsm-cell').length"); await key("Enter"); await later(120); await key("Enter"); await later(300); await nav("ok"); await later(150)
    check(seen > 0 && seen < 12 && /"covet"/.test(await real()), `${seen} found, Enter takes the first: ` + await real())
    check(JSON.parse(await calls()).filter(c => c[0] === "typing").pop()[1] === false, "the keys go back to the game after typing")
    await open(page + "full"); await nav("ok ok up ok"); await type("zzz"); check(/No car like that/.test(await run("document.querySelector('.bfsm-none').innerText")), "nothing found says so")
    await key("Escape"); await later(100); check(await has(".bfsm-grid") && !await run("document.activeElement.tagName === 'INPUT'"), "Escape ends the typing first"); await key("Escape"); await later(350); check(await has(".bfsm-setup"), "then it goes back")
    await open(page + "full"); await run("window.WAITS = 2"); await nav("ok ok ok"); await later(1200); check(JSON.parse(await calls()).length === 3, "the game still reads its cars: it asks again by itself")
    await open(page + "full"); await nav("ok right ok right right ok ok ok"); await later(150)
    check(await calls() === '[["new",3,"west_coast_usa","covet",false]]', "new game in the empty save: " + await calls())
    await open(page + "full"); await nav("ok right ok down right ok ok"); await later(150)
    check(await calls() === "[]" && !await has(".bfsm-ask") && await has(".bfsm-slots"), "start over asks, and a hasty second press keeps the save")
    await nav("ok right ok ok ok"); await later(150)
    check(await calls() === '[["new",1,"west_coast_usa","covet",true]]', "after a yes it is overwritten: " + await calls())
    await open(page + "full"); await nav("ok right ok down right right ok right ok"); await later(400)
    check(await calls() === '[["remove",1]]' && await run("document.querySelectorAll('.bfsm-empty').length") === 2, "delete, after a yes: the slot is empty")
    await open(page + "full"); await nav("ok right ok down left ok right ok"); await later(200)
    check(await calls() === '[["play",1,null,"car2"]]', "another car of a save, on the row of cards: " + await calls())
    await open(page + "full"); await nav("ok right ok down left ok back"); await later(300); check(await has(".bfsm-slots") && !await has(".bfsm-p-own:not(.out)"), "back from the cars to the saves")
    await open(page + "old"); await nav("ok right ok ok down ok"); await later(150)
    check(await calls() === '[["play",1,"italy"]]', "the old save asks for a map once: " + await calls())
    await open(page + "first"); await nav("ok ok back back back"); await later(100)
    check(await calls() === '[["close"]]', "back goes one page at a time and then out")
    await open(page + "refuse"); await nav("ok ok ok"); await later(250)
    check(await run("document.querySelector('.bfsm-note')?.textContent") === "This map could not be loaded.", "when the game says no, it says why")
    await nav("up"); check(/Ibishu/i.test(await text()), "and goes on working")
    for (const wait of [30, 200, 400]) { // the same press once more, late: from a double click or from the game
      await open(page + "full"); await nav("ok ok up left"); await later(500); await run("menu.nav('ok')"); await later(wait); await run("menu.nav('ok', 'late')"); await later(100)
      check(await has(".bfsm-p-maps:not(.out)"), `the list of maps stays open when the press comes again after ${wait} ms`)
    }
    await open(page + "full"); await nav("ok")
    for (const k of ["ArrowRight", "Enter"]) { await send("Input.dispatchKeyEvent", { type: "keyDown", key: k, code: k }); await run(`menu.nav("${k === "Enter" ? "ok" : "right"}")`); await send("Input.dispatchKeyEvent", { type: "keyUp", key: k, code: k }); await later(90) }
    check(await has(".bfsm-slots"), "a key that arrives twice counts once")
    await open(page + "full"); await mouse(await middle('[data-do="modes"]')); await later(400); await mouse(await middle('[data-v="career"]')); await later(400); check(await has(".bfsm-slots"), "a click works too, also on a mode that is not marked")
    await mouse(await middle('.bfsm-minis [data-do="remove"]')); await later(200); check(await has(".bfsm-ask"), "and on the small buttons")
    await open(page + "full"); await nav("ok ok up ok"); await later(500); await mouse(await middle(".bfsm-cell.on")); await later(300); check(await run("document.querySelectorAll('.bfsm-cell').length > 5 && document.querySelector('.bfsm-p-garage:not(.out) h2').innerText.toLowerCase() !== 'choose a car'"), "and on a car")
    await run("menu.destroy()"); check(await run("!document.querySelector('.bfsm')"), "and it leaves nothing behind")
  }
  const wrong = [...problems].filter(p => !/404/.test(p) || !/favicon/.test(p))
  console.log(wrong.length ? "PROBLEMS\n" + wrong.join("\n") : "no errors on the page")
  if (bad) console.log(bad + " failed")
  await finish(bad || wrong.length ? 1 : 0)
}
