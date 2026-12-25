// Pictures of dev_tests/bfs_preview.html with the Edge that comes with Windows, and errors on the page.
// Run: node dev_tests/bfs_shots.mjs <folder for the pictures> [1920x1080] [scene,scene...]
import { spawn } from "node:child_process"
import { mkdirSync, writeFileSync, mkdtempSync, readFileSync, rmSync } from "node:fs"
import { join, dirname } from "node:path"
import { tmpdir } from "node:os"
import { fileURLToPath, pathToFileURL } from "node:url"
const [, , out, size = "1920x1080", names = "drive,boost,low,pump,spray,take,busted,chase,chasepump"] = process.argv
const [W, H] = size.split("x").map(Number), here = dirname(fileURLToPath(import.meta.url)), later = ms => new Promise(r => setTimeout(r, ms))
mkdirSync(out, { recursive: true })
const profile = mkdtempSync(join(tmpdir(), "_edge_"))
const edge = spawn("C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe", ["--headless=new", "--remote-debugging-port=0", "--allow-file-access-from-files", "--no-first-run", "--disable-extensions", "--hide-scrollbars", "--mute-audio", `--window-size=${W},${H}`, `--user-data-dir=${profile}`, "about:blank"], { stdio: "ignore" })
let ws, id = 0
const waiting = new Map(), problems = new Set()
const send = (method, params = {}) => new Promise(ok => { waiting.set(++id, ok); ws.send(JSON.stringify({ id, method, params })) })
async function finish(code) { // ends the browser it started, and only that one
  try { await Promise.race([send("Browser.close"), later(1500)]) } catch {}
  try { edge.kill() } catch {}
  await later(800)
  try { rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }) } catch { console.log("left over: " + profile) }
  process.exit(code)
}
setTimeout(() => { console.log("too slow, stopped"); finish(1) }, 55000).unref()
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
}
await send("Page.enable"); await send("Runtime.enable"); await send("Log.enable")
await send("Emulation.setDeviceMetricsOverride", { width: W, height: H, deviceScaleFactor: 1, mobile: false })
for (const scene of names.split(",")) {
  if (scene === "entry") { // the test of the file that puts the display on the screen
    await send("Page.navigate", { url: pathToFileURL(join(here, "bfs_entry_test.html")).href })
    await later(9500)
    console.log((await send("Runtime.evaluate", { expression: "window.RESULT || 'no result'" })).result.value)
    continue
  }
  await send("Page.navigate", { url: `${pathToFileURL(join(here, "bfs_preview.html"))}?scene=${scene}` })
  await later(1700)
  const name = `bfs_${scene}_${W}x${H}.png`
  writeFileSync(join(out, name), Buffer.from((await send("Page.captureScreenshot", { format: "png" })).data, "base64")); console.log(name)
}
console.log(problems.size ? "PROBLEMS\n" + [...problems].join("\n") : "no errors on the page")
await finish(0)
