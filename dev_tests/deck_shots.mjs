// Pictures and tests of the page with the cards with the Edge that comes with Windows.
//   node dev_tests/deck_shots.mjs <folder for the pictures> [1920x1080] [scene,scene...] [picture to put behind it]
// The scenes are in deck_preview.html. "keys" tries the keys, the stick and the mouse, "real" runs our page inside the menu code of the game.
import { spawn } from "node:child_process"
import { createServer } from "node:http"
import { mkdirSync, writeFileSync, mkdtempSync, readFileSync, rmSync, existsSync, statSync, readdirSync } from "node:fs"
import { join, resolve, dirname, extname, normalize, relative } from "node:path"
import { fileURLToPath } from "node:url"
const here = dirname(fileURLToPath(import.meta.url)), GAME = "C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive"
const [, , out, size = "1920x1080", names = "cars,shop,crew,rivals,keys", bg = ""] = process.argv
const [W, H] = size.split("x").map(Number), later = ms => new Promise(r => setTimeout(r, ms))
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".json": "application/json", ".svg": "image/svg+xml", ".png": "image/png", ".jpg": "image/jpeg", ".webp": "image/webp", ".ttf": "font/ttf", ".otf": "font/otf", ".woff2": "font/woff2", ".wasm": "application/wasm" }
const roots = [join(here, "../policecommand"), GAME, ...(process.env.VFS ? [process.env.VFS] : [])]
const server = createServer((q, a) => {
  const path = normalize(decodeURIComponent(q.url.split("?")[0])).replace(/\\/g, "/")
  if (path === "/__files") { // what the game answers when the page asks for the files of a folder
    const root = new URL(q.url, "http://x").searchParams.get("root"), found = new Set()
    for (const r of roots) {
      const walk = d => { let all = []; try { all = readdirSync(d, { withFileTypes: true }) } catch { return } for (const e of all) e.isDirectory() ? walk(join(d, e.name)) : found.add("/" + relative(r, join(d, e.name)).replace(/\\/g, "/")) }
      walk(join(r, root))
    }
    a.writeHead(200, { "content-type": "application/json" })
    return a.end(JSON.stringify([...found]))
  }
  const tries = path === "/__bg" ? [bg] : path.startsWith("/dev_tests/") || path.startsWith("/policecommand/") ? [join(here, "..", path)] : roots.map(r => join(r, path))
  const file = path.includes("..") ? null : tries.find(f => f && existsSync(f) && statSync(f).isFile())
  if (!file) { a.writeHead(404); return a.end() }
  a.writeHead(200, { "content-type": TYPES[extname(file).toLowerCase()] || "application/octet-stream", "cache-control": "no-store" })
  a.end(readFileSync(file))
})
await new Promise(ok => server.listen(0, "127.0.0.1", ok))
const site = `http://127.0.0.1:${server.address().port}`
mkdirSync(out, { recursive: true })
const profile = mkdtempSync(join(resolve(out), "_edge_"))
const edge = spawn("C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe", ["--headless=new", "--remote-debugging-port=0", "--no-first-run", "--disable-extensions", "--hide-scrollbars", "--mute-audio", `--window-size=${W},${H}`, `--user-data-dir=${profile}`, "about:blank"], { stdio: "ignore" })
process.on('uncaughtException', e => { console.log(e); finish(1) }); process.on('unhandledRejection', e => { console.log(e); finish(1) })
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
setTimeout(() => { console.log("too slow, stopped"); finish(1) }, 58000).unref()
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
await send("Emulation.setDeviceMetricsOverride", { width: W, height: H, deviceScaleFactor: 1, mobile: false })
const run = async expression => { const r = await send("Runtime.evaluate", { expression, awaitPromise: true }); if (r.exceptionDetails) problems.add(r.exceptionDetails.exception?.description || "?"); return r.result?.value }
const picture = async name => { const file = `deck_${name}_${W}x${H}.png`; writeFileSync(join(out, file), Buffer.from((await send("Page.captureScreenshot", { format: "png" })).data, "base64")); console.log(file) }
const page = async (scene, more = "") => { await send("Page.navigate", { url: `${site}/dev_tests/deck_preview.html?scene=${scene}&fonts=/ui/common/${bg ? "&bg=/__bg" : ""}${more}` }); await later(700) }
const check = (ok, text) => { if (!ok) bad++; console.log((ok ? "  ok    " : "  FAIL  ") + text) }
const mouse = async (type, x, y, more = {}) => send("Input.dispatchMouseEvent", { type, x, y, button: type === "mouseMoved" ? (more.buttons ? "left" : "none") : "left", clickCount: 1, ...more })
const middle = async css => JSON.parse(await run(`(() => { const r = document.querySelector(${JSON.stringify(css)}).getBoundingClientRect(); return JSON.stringify([r.left + r.width / 2, r.top + r.height / 2]) })()`))
const click = async css => { const [x, y] = await middle(css); await mouse("mousePressed", x, y); await mouse("mouseReleased", x, y); await later(120) }

for (const scene of names.split(",")) {
  if (scene === "keys") { await keys(); continue }
  if (scene === "real") { await (await import("./deck_real.mjs")).default({ site, run, later, picture, check, said, problems, send }); continue }
  await page(scene.replace("+pad", ""), scene.endsWith("+pad") ? "&pad=1" : "")
  await later(scene === "bought" ? 1000 : 1500)
  await picture(scene.replace("+", "_"))
}

async function keys() {
  const calls = async () => JSON.parse(await run("JSON.stringify(calls)")), info = async () => JSON.parse(await run("JSON.stringify(D.info())"))
  const nav = async l => { for (const k of l.split(" ")) { await run(`press("${k}")`); await later(60) } }
  await page("cars")
  check((await info()).at === 1, "it opens at the car he drives")
  await nav("focus_r"); check((await info()).at === 2, "right: the next card")
  await nav("ok"); check(String((await calls()).pop()) === "act,car3,drive", "ok does the first thing: " + (await calls()).pop())
  await nav("focus_d focus_r"); check((await info()).act === 2 && (await info()).low, "down: the other things")
  const n = (await calls()).length
  await nav("ok"); check((await calls()).length === n && (await info()).sure === "sell", "selling asks once more")
  await nav("back"); check(!(await info()).sure && (await info()).low, "back: not sold")
  await nav("ok ok"); check(String((await calls()).pop()) === "act,car3,sell", "twice sells it")
  await nav("back"); check(!(await info()).low, "back: to the cards"); await nav("back"); check(String((await calls()).pop()) === "back", "back again: leaves")
  await run("D.nav('focus_r', 1)"); await later(1100); await run("D.nav('focus_r', 0)"); const at = (await info()).at; check(at === (await info()).n - 1, "held: runs to the end"); await later(250); check((await info()).at === at, "and stops when let go")
  await run("D.nav('focus_lr', -0.9)"); await later(80); await run("D.nav('focus_lr', 0)"); check((await info()).at === at - 1, "the stick works too")
  await page("cars"); await later(400)
  await click(".card:nth-child(3)"); await later(400); check((await info()).at === 2, "a click on a card brings it to the front")
  await click(".do button:nth-child(2)"); check(String((await calls()).pop()) === "act,car3,plates", "a click on a button does it")
  await click(".do button:nth-child(3)"); await click(".do button:nth-child(3)"); check(String((await calls()).pop()) === "act,car3,sell", "a second click for selling")
  await page("shop"); await nav("focus_r focus_r focus_r focus_r focus_r"); const m = (await calls()).length; await nav("ok ok"); check((await calls()).length === m, "too dear: nothing is sent")
  await run("D.destroy()"); check(await run("!document.querySelector('.bfsd')"), "and it leaves nothing behind")
}
const wrong = [...problems].filter(p => !/favicon/.test(p))
console.log(wrong.length ? "PROBLEMS\n" + wrong.join("\n") : "no errors on the page")
if (bad) console.log(bad + " failed")
await finish(bad || wrong.length ? 1 : 0)
