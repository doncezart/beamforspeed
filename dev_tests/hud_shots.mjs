// Takes pictures of dev_tests/hud_preview.html with the Edge that comes with Windows, and reports errors on the page.
// Run: node dev_tests/hud_shots.mjs <folder for the pictures> [1920x1080] [scene,scene...] [more for the address, like day=1]
// Or: node dev_tests/hud_shots.mjs <folder> entry   tests the file that puts the display on the screen in the game.
// JPG=1 in front of it: jpeg, needed for a photo behind the loading screen at 3440x1440 (a png of some megabytes never arrives).
// A scene can carry its own settings: pursuit:heat=8&at=2  (at = seconds after it starts). COST=1 also measures the time per frame.
import { spawn } from "node:child_process"
import { mkdirSync, writeFileSync, mkdtempSync, readFileSync, rmSync } from "node:fs"
import { join, dirname } from "node:path"
import { tmpdir } from "node:os"
import { fileURLToPath, pathToFileURL } from "node:url"

const [, , out, size = "1920x1080", names = "pursuit,ram,emp", extra = ""] = process.argv
const entry = size === "entry" // instead of pictures: run dev_tests/hud_entry_test.html
const [W, H] = (entry ? "1920x1080" : size).split("x").map(Number), here = dirname(fileURLToPath(import.meta.url))
mkdirSync(out, { recursive: true })
const profile = mkdtempSync(join(tmpdir(), "_edge_"))
const edge = spawn("C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe", ["--headless=new", "--remote-debugging-port=0", "--allow-file-access-from-files", "--no-first-run", "--disable-extensions", "--hide-scrollbars", "--mute-audio", `--window-size=${W},${H}`, `--user-data-dir=${profile}`, "about:blank"], { stdio: ["ignore", "ignore", "ignore"] })
const later = ms => new Promise(r => setTimeout(r, ms))
let ws, id = 0
const waiting = new Map(), problems = []
const send = (method, params = {}) => new Promise(ok => { waiting.set(++id, ok); ws.send(JSON.stringify({ id, method, params })) })
async function finish(code) { // ends the browser it started, and only that one
  try { await Promise.race([send("Browser.close"), later(1500)]) } catch {}
  try { edge.kill() } catch {}
  await later(800)
  try { rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }) } catch { console.log("left over: " + profile) }
  process.exit(code)
}
setTimeout(() => { console.log("too slow, stopped"); finish(1) }, 110000).unref()

// the program that is started may hand over to another one, so the port is read from its folder
let port
for (let i = 0; i < 100 && !port; i++) { await later(150); try { port = readFileSync(join(profile, "DevToolsActivePort"), "utf8").split("\n")[0].trim() } catch {} }
if (!port) { console.log("the browser did not start"); await finish(1) }
const page = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(p => p.type === "page")
ws = new WebSocket(page.webSocketDebuggerUrl)
await new Promise(ok => (ws.onopen = ok))
ws.onmessage = e => {
  const m = JSON.parse(e.data)
  if (m.id) waiting.get(m.id)?.(m.result ?? m)
  else if (m.method === "Runtime.exceptionThrown") problems.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text)
  else if (m.method === "Log.entryAdded" && m.params.entry.level === "error") problems.push(m.params.entry.text + " " + (m.params.entry.url || ""))
}
await send("Page.enable"); await send("Runtime.enable"); await send("Log.enable")
await send("Emulation.setDeviceMetricsOverride", { width: W, height: H, deviceScaleFactor: 1, mobile: false })

if (entry) {
  await send("Page.navigate", { url: String(pathToFileURL(join(here, "hud_entry_test.html"))) })
  for (let i = 0; i < 60; i++) { await later(500); if ((await send("Runtime.evaluate", { expression: "document.title" })).result?.value === "done") break }
  console.log((await send("Runtime.evaluate", { expression: "window.RESULT" })).result?.value ?? "no result")
}
for (const item of entry ? [] : names.split(",")) {
  const [scene, own = ""] = item.split(":"), at = Number(new URLSearchParams(own).get("at") || 1.6)
  await send("Page.navigate", { url: `${pathToFileURL(join(here, "hud_preview.html"))}?clean=1&scene=${scene}&${own}&${extra}` })
  await later(at * 1000 + 250)
  const shot = await send("Page.captureScreenshot", process.env.JPG ? { format: "jpeg", quality: 92 } : { format: "png" })
  const name = [scene, own, extra, H].filter(Boolean).join("_").replace(/[^\w.]+/g, "-") + (process.env.JPG ? ".jpg" : ".png")
  writeFileSync(join(out, name), Buffer.from(shot.data, "base64")); console.log(name)
}
if (process.env.COST) { // the work of one frame of the display alone, without the made-up background
  const r = await send("Runtime.evaluate", { returnByValue: true, awaitPromise: true, expression: `(async () => {
    const real = window.requestAnimationFrame; let n = 0, sum = 0, worst = 0
    window.requestAnimationFrame = f => real.call(window, t => { const a = performance.now(); f(t); const b = performance.now() - a; if (f.name === "frame") { n++; sum += b; worst = Math.max(worst, b) } })
    await new Promise(r => setTimeout(r, 5000)); window.requestAnimationFrame = real
    return { frames: n, msPerFrame: +(sum / n).toFixed(3), worstMs: +worst.toFixed(2) } })()` })
  console.log(JSON.stringify(r.result?.value ?? r))
}
console.log(problems.length ? "PROBLEMS\n" + [...new Set(problems)].join("\n") : "no errors on the page")
await finish(0)
