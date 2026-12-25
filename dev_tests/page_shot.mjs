// One picture of any page in this folder with the Edge that comes with Windows: node dev_tests/page_shot.mjs <page.html[?query]> <out.png> [1920x1080] [ms to wait]
import { spawn } from "node:child_process"
import { mkdtempSync, writeFileSync, readFileSync, rmSync } from "node:fs"
import { join, resolve } from "node:path"
import { tmpdir } from "node:os"
import { pathToFileURL } from "node:url"
const [, , page, out, size = "1920x1080", wait = "900"] = process.argv, [W, H] = size.split("x").map(Number), later = ms => new Promise(r => setTimeout(r, ms)), profile = mkdtempSync(join(tmpdir(), "_edge_"))
const edge = spawn("C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe", ["--headless=new", "--remote-debugging-port=0", "--allow-file-access-from-files", "--no-first-run", "--disable-extensions", "--hide-scrollbars", "--mute-audio", `--user-data-dir=${profile}`, "about:blank"], { stdio: "ignore" })
let ws, id = 0; const waiting = new Map(), bad = new Set(), send = (method, params = {}) => new Promise(ok => { waiting.set(++id, ok); ws.send(JSON.stringify({ id, method, params })) })
async function finish(code) { try { await Promise.race([send("Browser.close"), later(1500)]) } catch {} try { edge.kill() } catch {} await later(600); try { rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }) } catch {} process.exit(code) }
setTimeout(() => { console.log("too slow, stopped"); finish(1) }, 40000).unref()
let port; for (let i = 0; i < 100 && !port; i++) { await later(150); try { port = readFileSync(join(profile, "DevToolsActivePort"), "utf8").split("\n")[0].trim() } catch {} }
if (!port) { console.log("the browser did not start"); await finish(1) }
ws = new WebSocket((await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(p => p.type === "page").webSocketDebuggerUrl); await new Promise(ok => (ws.onopen = ok))
ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id) waiting.get(m.id)?.(m.result ?? m); else if (m.method === "Runtime.exceptionThrown") bad.add(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text) }
await send("Page.enable"); await send("Runtime.enable"); await send("Emulation.setDeviceMetricsOverride", { width: W, height: H, deviceScaleFactor: 1, mobile: false })
const [file, query = ""] = page.split("?"); await send("Page.navigate", { url: pathToFileURL(resolve(file)) + (query && "?" + query) }); await later(Number(wait))
writeFileSync(out, Buffer.from((await send("Page.captureScreenshot", { format: "png" })).data, "base64")); console.log(bad.size ? [...bad].join("\n") : "no errors on the page"); await finish(0)
