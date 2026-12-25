// Pictures and tests of the tuning garage with the Edge that comes with Windows.
//   node dev_tests/garage_shots.mjs <folder for the pictures> [1920x1080] [scene,scene...] [picture to put behind it]
// The scenes are in garage_preview.html. "keys" tries the keys, the stick and the mouse, "real" runs our page inside the menu code of the game.
import { spawn } from "node:child_process"
import { createServer } from "node:http"
import { mkdirSync, writeFileSync, mkdtempSync, readFileSync, rmSync, existsSync, statSync, readdirSync } from "node:fs"
import { join, resolve, dirname, extname, normalize, relative } from "node:path"
import { fileURLToPath } from "node:url"
const here = dirname(fileURLToPath(import.meta.url)), GAME = "C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive"
const [, , out, size = "1920x1080", names = "cats,bumpers,wheels,paint,setup,leave,load,keys", bg = ""] = process.argv
const [W, H] = size.split("x").map(Number), later = ms => new Promise(r => setTimeout(r, ms))
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".json": "application/json", ".svg": "image/svg+xml", ".png": "image/png", ".jpg": "image/jpeg", ".webp": "image/webp", ".ttf": "font/ttf", ".otf": "font/otf", ".woff2": "font/woff2", ".wasm": "application/wasm" }
const roots = [join(here, "../policecommand"), GAME]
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
const picture = async name => { const file = `garage_${name}_${W}x${H}.png`; writeFileSync(join(out, file), Buffer.from((await send("Page.captureScreenshot", { format: "png" })).data, "base64")); console.log(file) }
const page = async (scene, more = "") => { await send("Page.navigate", { url: `${site}/dev_tests/garage_preview.html?scene=${scene}&fonts=/ui/common/${bg ? "&bg=/__bg" : ""}${more}` }); await later(700) }
const check = (ok, text) => { if (!ok) bad++; console.log((ok ? "  ok    " : "  FAIL  ") + text) }
const mouse = async (type, x, y, more = {}) => send("Input.dispatchMouseEvent", { type, x, y, button: type === "mouseMoved" ? (more.buttons ? "left" : "none") : "left", clickCount: 1, ...more })
const middle = async css => JSON.parse(await run(`(() => { const r = document.querySelector(${JSON.stringify(css)}).getBoundingClientRect(); return JSON.stringify([r.left + r.width / 2, r.top + r.height / 2]) })()`))
const click = async css => { const [x, y] = await middle(css); await mouse("mousePressed", x, y); await mouse("mouseReleased", x, y); await later(120) }

for (const scene of names.split(",")) {
  if (scene === "keys") { await keys(); continue }
  if (scene === "real") { await (await import("./garage_real.mjs")).default({ site, run, later, picture, check, said, problems, send }); continue }
  await page(scene.replace("+pad", ""), scene.endsWith("+pad") ? "&pad=1" : "")
  await later(scene === "bought" ? 1000 : 1500)
  await picture(scene.replace("+", "_"))
}

async function keys() {
  const calls = async () => JSON.parse(await run("JSON.stringify(calls)")), lastCall = async name => (await calls()).filter(c => c[0] === name).pop()
  const nav = async l => { for (const k of l.split(" ")) { await run(`press("${k}")`); await later(60) } }
  await page("cats")
  await nav("focus_r"); check((await lastCall("cat"))?.[1] === "hood", "right: the next category")
  await nav("ok focus_d"); check(String(await lastCall("look")) === String(["look", await run("N.hood[0].n"), 2]), "a part is looked at when one gets to it")
  await nav("back"); check((await lastCall("look"))[2] === 0, "going back takes it off again")
  await nav("ok focus_d focus_d ok"); check((await lastCall("choose"))?.[2] === 3 && await run("G.info().state.bill.total") === 1800, "ok puts it into the basket")
  await later(200)
  await nav("back"); await later(200); await nav("back"); await later(80); check(await run("G.info().state.ask.what") === "leave", "leaving asks about what is not paid for")
  await later(200); await nav("back"); await later(80); check(await run("!G.info().state.ask && G.info().state.phase === 'look'"), "back stays")
  await run("G.nav('focus_ud', 1)"); await later(900); await run("G.nav('focus_ud', 0)"); check(await run("G.info().zone") === "parts", "the stick opens the category too")
  await later(200); await nav("back")
  const n = (await calls()).length; await later(300); check((await calls()).length === n, "nothing goes on when everything is let go")
  await run("G.nav('rotate_h_cam', 0.8)"); await later(300); await run("G.nav('rotate_h_cam', 0)"); await later(60)
  const turned = (await calls()).filter(c => c[0] === "orbit"); check(turned.length > 5 && turned.pop()[1] < 0, "the right stick turns the camera"); const m = (await calls()).length; await later(150); check((await calls()).length === m, "and stops")
  await click(".cat[data-cat='8']"); await later(150); check((await lastCall("cat"))[1] === "wheels" && await run("G.info().zone") === "parts", "a click opens a category")
  await click(".row[data-row='3']"); check((await lastCall("look"))[2] === 4 && (await lastCall("choose"))[2] !== 4, "one click on a part shows it")
  await click(".row[data-row='3']"); check((await lastCall("choose"))[2] === 4, "the second click takes it")
  await mouse("mousePressed", W * .6, H * .4); await mouse("mouseMoved", W * .6 + 100, H * .4 + 20, { buttons: 1 }); await mouse("mouseReleased", W * .6 + 100, H * .4 + 20)
  check((await lastCall("orbit"))[1] < 0 && (await lastCall("orbit"))[2] > 0, "pulling with the mouse turns the camera")
  await click(".cat[data-cat='18']"); await later(150); await click("[data-line='3']"); check((await lastCall("slide"))?.[1] === "$3", "a click on a slider moves it: " + (await lastCall("slide")))
  await run("G.destroy()"); check(await run("!document.querySelector('.bfsg')"), "and it leaves nothing behind")
}
const wrong = [...problems].filter(p => !/favicon/.test(p))
console.log(wrong.length ? "PROBLEMS\n" + wrong.join("\n") : "no errors on the page")
if (bad) console.log(bad + " failed")
await finish(bad || wrong.length ? 1 : 0)
