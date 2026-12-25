// Does the title screen move well? Part of menu_shots.mjs:  node dev_tests/menu_shots.mjs <folder> 1920x1080 smooth   (or film)
// The numbers come from a browser without a real graphics card: good to compare two versions, not to say how many frames the game shows.
import { writeFileSync } from "node:fs"
import { join } from "node:path"
const PAGE = "/dev_tests/menu_preview.html?scene=full"

export async function smooth({ open, run, later, check, send, port, old }) {
  const on = () => run("[...document.querySelectorAll('.on[data-do]')].map(e => e.innerText.trim().split('\\n')[0].toLowerCase())[0]"), calls = () => run("JSON.stringify(CALLS)")
  const numbers = async () => Object.fromEntries((await send("Performance.getMetrics")).metrics.map(m => [m.name, m.value]))
  await send("Performance.enable")

  await open(PAGE, 1200)
  await run("(async () => { for (let i = 0; i < 40; i++) { menu.nav('down'); await new Promise(r => setTimeout(r, 16)) } })()")
  check(await on() === "how to play", `40 presses, one each 16 ms, in a list of 3: the second one is marked (${await on()})`)
  if (!old) {
    await later(260)
    check(await run("(() => { const a = document.querySelector('.bfsm-cur').getBoundingClientRect(), b = document.querySelector('.on[data-do]').getBoundingClientRect(); return Math.abs(a.top - b.top) < 1.5 && Math.abs(a.left - b.left) < 1.5 })()"), "and the marker stands on it")
    await run("menu.nav('up'); menu.nav('up')"); await later(50)
    const way = await run("(async () => { const y = () => document.querySelector('.bfsm-cur').getBoundingClientRect().top, all = [y()]; menu.nav('down'); all.push(y()); for (let i = 0; i < 3; i++) { await new Promise(requestAnimationFrame); all.push(y()) } return JSON.stringify(all) })()")
    check(Math.abs(JSON.parse(way)[1] - JSON.parse(way)[0]) < 8, "turned round half way: it goes on from where it is, without a jump " + JSON.parse(way).map(Math.round))
  }

  await open(PAGE)
  await run("(async () => { for (const c of ['ok', 'right', 'ok', 'down', 'right', 'ok', 'right', 'ok', 'ok', 'right', 'ok']) { menu.nav(c); if (c === 'ok') await new Promise(r => setTimeout(r, 460)) } })()"); await later(200)
  check(await calls() === '[["new",1,"west_coast_usa","bx",true]]', "new game over an old save, ten presses half a second apart: each one counts " + await calls())
  await open(PAGE)
  await run("(async () => { for (const c of ['ok', 'ok', 'back', 'right', 'ok', 'back', 'left', 'ok', 'ok']) { menu.nav(c); await new Promise(r => setTimeout(r, 25)) } })()"); await later(200)
  check(await calls() === '[["free","italy","bx","200bx_base_M","realistic"]]', "there and back while pages still move, then a freeplay start " + await calls())
  check(await run("document.querySelectorAll('.bfsm-page').length") === 1, "one page is left")
  await open(PAGE)
  await run("menu.nav('down'); menu.nav('down', 'key'); menu.nav('down', 'key'); menu.nav('down')")
  check(await on() === "main menu", `a press that comes from the browser and the game, twice: two steps (${await on()})`)
  await open(PAGE)
  await run("menu.nav('ok'); menu.nav('back', 'key'); menu.nav('back'); menu.nav('back', 'scope')"); await later(300)
  check(await calls() === "[]" && await run("!!document.querySelector('.bfsm-list')"), "one back that comes three ways goes one page back, not out")
  await open(PAGE)
  await send("Input.dispatchMouseEvent", { type: "mouseMoved", x: 300, y: 700 }); await run("for (const c of ['down', 'down']) menu.nav(c)")
  const kept = await on(); await later(300); check(await on() === kept, "a mouse that lies still does not take the marker away")

  // what a press costs: the browser must not have to lay the page out again, and nothing may shift
  await open(PAGE, 1300)
  console.log("  measured: " + await run("[...document.scripts].map(e => e.getAttribute('src')).filter(Boolean).join()"))
  await run("window.SHIFT = []; window.LONG = 0; new PerformanceObserver(l => { for (const e of l.getEntries()) { SHIFT.push(e.value); for (const q of e.sources || []) { const n = q.node && (q.node.nodeType === 3 ? q.node.parentNode : q.node); (window.WHO = window.WHO || {})[n ? n.tagName + '.' + n.className + ' in ' + (n.parentNode && n.parentNode.className) : 'gone'] = 1 } } }).observe({ type: 'layout-shift', buffered: false }); new PerformanceObserver(l => { LONG += l.getEntries().length }).observe({ type: 'longtask', buffered: false })")
  const cost = async (name, script) => {
    const a = await numbers(), frames = JSON.parse(await run(`(async () => { let last = performance.now(), all = [], go = true; const f = t => { all.push(t - last); last = t; if (go) requestAnimationFrame(f) }; requestAnimationFrame(f); const wait = ms => new Promise(r => setTimeout(r, ms)); ${script}; go = false; all = all.slice(2).sort((a, b) => a - b); return JSON.stringify({ n: all.length, p95: all[Math.floor(all.length * .95)], worst: all[all.length - 1], late: all.filter(v => v > 25).length }) })()`)), b = await numbers()
    const d = k => b[k] - a[k], r = { layouts: d("LayoutCount"), layoutMs: d("LayoutDuration") * 1000, styleMs: d("RecalcStyleDuration") * 1000, scriptMs: d("ScriptDuration") * 1000, taskMs: d("TaskDuration") * 1000 }
    console.log(`  ${name}: ${r.layouts} layouts, ${r.layoutMs.toFixed(1)} ms layout, ${r.styleMs.toFixed(1)} ms style, ${r.scriptMs.toFixed(1)} ms script, ${r.taskMs.toFixed(0)} ms main thread; ${frames.n} frames, 95% under ${frames.p95.toFixed(1)} ms, worst ${frames.worst.toFixed(1)} ms, ${frames.late} late`)
    return r
  }
  const list = await cost("30 steps in the first list", "for (let i = 0; i < 30; i++) { menu.nav('down'); await wait(70) }")
  check(list.layouts <= 20 && list.layoutMs < 5, "moving the marker needs hardly any layout")
  await run("menu.setState(state); for (const c of ['ok', 'ok', 'up', 'left', 'ok']) menu.nav(c)"); await later(700)
  await cost("30 steps in the list of maps, it scrolls", "for (let i = 0; i < 30; i++) { menu.nav('down'); await wait(70) }")
  await run("menu.setState(state); for (const c of ['ok', 'ok', 'up', 'ok']) menu.nav(c)"); await later(1200)
  await cost("30 rows down and 30 up in the list of cars", "for (let i = 0; i < 30; i++) { menu.nav('up'); await wait(40) } for (let i = 0; i < 30; i++) { menu.nav('down'); await wait(40) }")
  await run("menu.setState(state); menu.nav('ok')"); await later(700)
  await cost("30 times to the next of the three modes", "for (let i = 0; i < 30; i++) { menu.nav('right'); await wait(70) }")
  await run("menu.setState(state)"); await later(700)
  await cost("10 times one page deeper and back", "for (let i = 0; i < 10; i++) { menu.nav('ok'); await wait(110); menu.nav('back'); await wait(110) }")
  await later(300)
  const shift = await run("SHIFT.reduce((a, b) => a + b, 0)"), long = await run("LONG")
  if (shift) console.log("  shifted: " + await run("Object.keys(window.WHO || {}).join('; ')"))
  check(shift < 0.001, `nothing shifts while it moves (${Number(shift).toFixed(4)})`)
  check(long === 0, `no long task (${long})`)

  // and when nobody touches anything
  const ws = new WebSocket((await (await fetch(`http://127.0.0.1:${port}/json/version`)).json()).webSocketDebuggerUrl); await new Promise(ok => (ws.onopen = ok))
  const cpu = () => new Promise(ok => { ws.onmessage = e => ok(JSON.parse(e.data).result.processInfo); ws.send(JSON.stringify({ id: 1, method: "SystemInfo.getProcessInfo" })) })
  await later(1000)
  const a = await cpu(); await later(3000); const b = await cpu(), used = type => b.filter(p => p.type === type).reduce((n, p) => n + p.cpuTime - (a.find(q => q.id === p.id)?.cpuTime || 0), 0) / 3 * 100
  const gpu = used("GPU"), page = used("renderer")
  console.log(`  left alone for 3 s: drawing ${gpu.toFixed(1)} % of a core, page ${page.toFixed(1)} %`)
  check(gpu < 5, "left alone it draws nothing")
  await run("menu.setState(state); menu.nav('ok')")
  for (const mode of ["Freeplay", "Career", "Police RTS"]) {
    await later(900); const c = await cpu(); await later(2500); const d = await cpu(), took = type => d.filter(p => p.type === type).reduce((n, p) => n + p.cpuTime - (c.find(q => q.id === p.id)?.cpuTime || 0), 0) / 2.5 * 100
    console.log(`  the moving picture of ${mode}: drawing ${took("GPU").toFixed(1)} % of a core, page ${took("renderer").toFixed(1)} %`)
    await run("menu.nav('right')")
  }
  ws.close()
}

// one picture per moment of a move. The clock of every animation is set by hand, so the pictures are exact
export async function film({ open, run, later, send, out, W, H, old }) {
  const at = [0, 30, 60, 90, 130, 190], file = (n, t) => join(out, `film_${n}_${String(t).padStart(3, "0")}.png`)
  const shoot = async (name, before, press) => {
    await open(PAGE, 1300); if (before) { await run(before); await later(900) }
    await run(press)
    await run("document.body.offsetWidth; window.MOVES = document.getAnimations({ subtree: true }).filter(a => a.effect.getComputedTiming().duration < 5000); MOVES.forEach(a => a.pause())")
    for (const t of at) {
      await run(`MOVES.forEach(a => { a.currentTime = Math.min(${t}, a.effect.getComputedTiming().endTime - .01) })`)
      writeFileSync(file(name, t), Buffer.from((await send("Page.captureScreenshot", { format: "png", clip: { x: 0, y: 0, width: W, height: H, scale: 0.5 } })).data, "base64"))
    }
  }
  await shoot("select", "", "menu.nav('down')")
  await shoot("open", "", "menu.setState(state)")
  await shoot("page", "", "menu.nav('ok')")
  await shoot("slide", "menu.nav('ok')", "menu.nav('right')")
  await shoot("maps", "for (const c of ['ok', 'ok', 'up', 'left', 'ok']) menu.nav(c)", "menu.nav('down')")
  console.log("film_*.png, moments in ms: " + at)
}
