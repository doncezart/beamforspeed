// How much work is the display for the game's browser? The game starts its browser with --disable-gpu --disable-gpu-compositing (they stand in its exe, and
// its own count has "UIpixelsToGPU"): everything on the page is drawn by the processor. So this runs Edge the same way and counts pictures and processor time.
// Run: node dev_tests/hud_perf.mjs [scene,scene...] [1920x1080] [folder with another ui/modules/apps]
// MENU=<folder with vfs> MENUJS=/dev_tests/... : the title screen instead, while somebody goes through its pages. The first argument is then home,play,garage,maps
import { spawn } from "node:child_process"
import { mkdtempSync, readFileSync, rmSync } from "node:fs"
import { join, dirname } from "node:path"
import { tmpdir } from "node:os"
import { fileURLToPath, pathToFileURL } from "node:url"
const [, , names = "idle:city=1,pursuit,busting,hide", size = "1920x1080", apps = ""] = process.argv, [W, H] = size.split("x").map(Number), here = dirname(fileURLToPath(import.meta.url))
const later = ms => new Promise(r => setTimeout(r, ms)), profile = mkdtempSync(join(tmpdir(), "_edge_"))
const edge = spawn("C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe", ["--headless=new", "--remote-debugging-port=0", "--allow-file-access-from-files", "--no-first-run", "--disable-extensions", "--hide-scrollbars", "--mute-audio",
  "--disable-gpu", "--disable-gpu-compositing", "--disable-gpu-early-init", "--disable-software-rasterizer", `--window-size=${W},${H}`, `--user-data-dir=${profile}`, "about:blank"], { stdio: "ignore" })
let port
async function finish(code) { try { await Promise.race([call(top, "Browser.close"), later(1500)]) } catch {} try { edge.kill() } catch {} await later(800); try { rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 200 }) } catch { console.log("left over: " + profile) } process.exit(code) }
setTimeout(() => { console.log("too slow, stopped"); finish(1) }, 110000).unref()
for (let i = 0; i < 100 && !port; i++) { await later(150); try { port = readFileSync(join(profile, "DevToolsActivePort"), "utf8").split("\n") } catch {} }
let id = 0
const waiting = new Map(), problems = [], traced = []
let traceDone
async function open(url) { const ws = new WebSocket(url); await new Promise(ok => (ws.onopen = ok)); ws.onmessage = e => { const m = JSON.parse(e.data); if (m.id) waiting.get(m.id)?.(m.result ?? m); else if (m.method === "Tracing.dataCollected") traced.push(...m.params.value); else if (m.method === "Tracing.tracingComplete") traceDone?.(); else if (m.method === "Runtime.exceptionThrown") problems.push(m.params.exceptionDetails.exception?.description) }; return ws }
const call = (ws, method, params = {}) => new Promise(ok => { waiting.set(++id, ok); ws.send(JSON.stringify({ id, method, params })) })
const top = await open(`ws://127.0.0.1:${port[0]}${port[1]}`), page = await open((await (await fetch(`http://127.0.0.1:${port[0]}/json`)).json()).find(p => p.type === "page").webSocketDebuggerUrl)
await call(page, "Page.enable"); await call(page, "Runtime.enable")
await call(page, "Emulation.setDeviceMetricsOverride", { width: W, height: H, deviceScaleFactor: 1, mobile: false })
const cpu = async () => (await call(top, "SystemInfo.getProcessInfo")).processInfo.reduce((o, p) => (o[p.type] = (o[p.type] || 0) + p.cpuTime, o), {})
if (process.env.MENU) {
  const server = spawn(process.execPath, [join(here, "menu_shots.mjs"), "serve"], { env: { ...process.env, VFS: process.env.MENU }, stdio: ["ignore", "pipe", "ignore"] })
  const site = await new Promise(ok => server.stdout.on("data", d => ok(String(d).trim())))
  // how to get there, and what is pressed then, every 350 ms
  const TOURS = { home: [[], ["down", "down", "up", "up"]], pages: [[], ["ok", "back"]], play: [["ok"], ["right", "right", "left", "left"]], free: [["ok", "ok"], ["right", "left"]], garage: [["ok", "ok", "right", "ok"], ["right", "right", "right", "left", "left"]], maps: [["ok", "ok", "ok"], ["down", "down", "down", "up"]], slots: [["ok", "right", "ok"], ["right", "right", "left", "left"]] }
  console.log("page                           pictures/s  longest gap  late pictures  processor per picture (page + drawing)")
  for (const name of names.split(",")) {
    await call(page, "Page.navigate", { url: site + "?scene=full" + (process.env.MENUJS ? "&js=" + process.env.MENUJS : "") + (process.env.STYLEJS ? "&style=" + process.env.STYLEJS : "") }); await later(1800)
    const [to, tour] = TOURS[name]
    for (const c of to) { await call(page, "Runtime.evaluate", { expression: `menu.nav("${c}")` }); await later(700) }
    if (process.env.HIDE) await call(page, "Runtime.evaluate", { expression: process.env.HIDE })
    const a = await cpu(), v = (await call(page, "Runtime.evaluate", { returnByValue: true, awaitPromise: true, expression: `(async () => { const tour = ${JSON.stringify(tour)}; let n = 0; const go = setInterval(() => menu.nav(tour[n++ % tour.length]), 350)
      const at = []; await new Promise(done => { const f = t => { at.push(t); t - at[0] < 5000 ? requestAnimationFrame(f) : done() }; requestAnimationFrame(f) }); clearInterval(go)
      const d = at.slice(1).map((t, i) => t - at[i]).sort((a, b) => a - b); return { fps: d.length / (at.at(-1) - at[0]) * 1000, gap: d.at(-1), late: d.filter(x => x > 20).length, n: d.length } })()` })).result.value, b = await cpu()
    console.log(`${name.padEnd(30)} ${v.fps.toFixed(1).padStart(6)} ${v.gap.toFixed(0).padStart(11)} ms ${String(v.late).padStart(10)}      ` + Object.keys(b).map(k => [k, ((b[k] - (a[k] || 0)) * 1000 / v.n)]).filter(k => k[1] > 0.3).map(k => `${k[0]} ${k[1].toFixed(1)} ms`).join(", "))
  }
  server.kill(); if (problems.length) console.log("PROBLEMS\n" + [...new Set(problems)].join("\n")); await finish(0)
}
console.log("scene                          pictures/s  longest gap  script/picture  processor per picture (page + drawing)")
for (const item of names.split(",")) {
  const [scene, own = ""] = item.split(":")
  await call(page, "Page.navigate", { url: `${pathToFileURL(join(here, "hud_preview.html"))}?clean=1&bare=1&scene=${scene}&${own}${apps ? "&apps=" + apps : ""}` })
  await later(2500)
  if (process.env.LIST) console.log((await call(page, "Runtime.evaluate", { returnByValue: true, expression: `[...document.querySelectorAll("#hud canvas, #hud div")].filter(e => e.checkVisibility({ opacityProperty: true })).map((e, i) => { const b = e.getBoundingClientRect(), s = getComputedStyle(e); return b.width * b.height > 400 && (e.tagName === "CANVAS" || s.willChange !== "auto") ? [e.tagName, e.dataset.part || e.className || e.part || "", Math.round(b.left), Math.round(b.top), Math.round(b.width), Math.round(b.height), e.width || "", e.height || "", s.willChange].join(" ") : 0 }).filter(Boolean).join("\\n")` })).result.value)
  if (process.env.HIDE) await call(page, "Runtime.evaluate", { expression: process.env.HIDE }) // to find out what costs so much: some script that takes things away
  const a = await cpu(), r = await call(page, "Runtime.evaluate", { returnByValue: true, awaitPromise: true, expression: `(async () => {
    const real = window.requestAnimationFrame; let n = 0, sum = 0
    window.requestAnimationFrame = f => real.call(window, t => { const a = performance.now(); f(t); if (f.name === "frame") { n++; sum += performance.now() - a } })
    const at = []; await new Promise(done => { const f = t => { at.push(t); t - at[0] < 5000 ? real(f) : done() }; real(f) }); window.requestAnimationFrame = real
    const d = at.slice(1).map((t, i) => t - at[i]).sort((a, b) => a - b)
    return { fps: d.length / (at.at(-1) - at[0]) * 1000, gap: d.at(-1), js: sum / Math.max(1, n), n: d.length } })()` }), b = await cpu(), v = r.result.value
  console.log(`${item.padEnd(30)} ${v.fps.toFixed(1).padStart(6)} ${v.gap.toFixed(0).padStart(11)} ms ${v.js.toFixed(2).padStart(11)} ms    ` + Object.keys(b).map(k => [k, ((b[k] - (a[k] || 0)) * 1000 / v.n)]).filter(k => k[1] > 0.3).map(k => `${k[0]} ${k[1].toFixed(1)} ms`).join(", "))
}
if (process.env.TRACE) { // where the time goes, by the names the browser gives its steps (own time, without what they call)
  await call(top, "Tracing.start", { traceConfig: { includedCategories: ["viz", "cc", "blink", "skia", "gpu", "toplevel", "devtools.timeline", "disabled-by-default-viz.quads", "disabled-by-default-cc.debug"] }, transferMode: "ReportEvents" })
  await later(2000); const over = new Promise(ok => (traceDone = ok)); await call(top, "Tracing.end"); await over
  const names = {}, sum = {}, threads = {}, pics = traced.filter(e => e.name === "DirectRenderer::DrawFrame" && e.ph === "X").length || 120
  for (const e of traced) if (e.ph === "M" && e.name === "thread_name") names[e.pid + "/" + e.tid] = e.args.name
  for (const e of traced) if (e.ph === "X") (threads[e.pid + "/" + e.tid] ||= []).push(e)
  for (const t in threads) { const open = []; for (const e of threads[t].sort((a, b) => a.ts - b.ts || b.dur - a.dur)) { while (open.length && open.at(-1).ts + open.at(-1).dur <= e.ts) open.pop(); const key = (names[t] || t) + " | " + e.name; (sum[key] ||= { own: 0, n: 0 }).own += e.dur || 0; sum[key].n++; if (open.length) sum[open.at(-1).key].own -= e.dur || 0; e.key = key; open.push(e) } }
  console.log(Object.entries(sum).sort((a, b) => b[1].own - a[1].own).slice(0, 28).map(([k, v]) => (v.own / 1000 / pics).toFixed(2).padStart(7) + " ms " + (v.n / pics).toFixed(1).padStart(6) + "x  " + k).join("\n"))
}
if (problems.length) console.log("PROBLEMS\n" + [...new Set(problems)].join("\n"))
await finish(problems.length ? 1 : 0)
