// Tests hud.js without a browser: what is drawn on the map and what is not, jumps, and how the display ends. Run: node dev_tests/hud_map_test.mjs
import { readFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"
let clock = 1000, frame = null, all = 0, failed = 0
const check = (ok, text) => { all++; if (!ok) failed++; console.log((ok ? "  ok    " : "  FAIL  ") + text) }
const made = []
function element(tag) {
  const calls = []
  const c = new Proxy({ canvas: null }, { // takes every drawing call and remembers it
    get: (t, k) => k in t ? t[k] : k === "measureText" ? s => ({ width: String(s).length * 9 }) : k === "createRadialGradient" || k === "createLinearGradient" ? (...a) => { if (a.some(v => !(v === v))) throw new Error("not a number in a gradient"); return { addColorStop() {} } }
      : (...a) => { for (const v of a) if (typeof v === "number" && v !== v) throw new Error("not a number in " + String(k)); calls.push([k, ...a, t.globalAlpha]) },
    set: (t, k, v) => { t[k] = v; return true }, has: () => true,
  })
  const el = { tag, style: {}, children: [], appendChild(e) { this.children.push(e) }, remove() {}, getContext: () => c, calls, clientWidth: 1920, clientHeight: 1080, width: 1, height: 1 }
  made.push(el)
  return el
}
globalThis.window = globalThis
globalThis.document = { createElement: element, fonts: null }
globalThis.Path2D = class { moveTo() {} lineTo() {} }
globalThis.addEventListener = () => {}; globalThis.removeEventListener = () => {}
globalThis.requestAnimationFrame = f => { frame = f; return 1 }; globalThis.cancelAnimationFrame = () => { frame = null }
for (const f of ["BeamForSpeedStyle/style.js", "PoliceChaseHud/hud.js"]) new Function(readFileSync(join(dirname(fileURLToPath(import.meta.url)), "../policecommand/ui/modules/apps/" + f), "utf8"))()

let shown = false
const hud = PoliceChaseHud.create(element("div"), { now: () => clock, onShown: s => { shown = s } })
const canvases = made.filter(e => e.tag === "canvas"), map = canvases.find(e => e.part === "map")
if (!map) throw new Error("no map")
const run = (ms, data) => { for (let t = 0; t < ms; t += 16) { clock += 16; if (data && t % 48 === 0) hud.feed(data()); map.calls.length = 0; if (frame) { const f = frame; frame = null; f() } } }
// marks of the last frame: on the map, and on the ring (at 143 of 150, the middle is 165, 206). Further out are only the two lamps and the sign
const marks = () => {
  const on = [], ring = []; ring.arrows = []
  map.calls.forEach((c, i) => {
    if (c[0] !== "translate" || c[1] === 165 && c[2] === 206) return
    const d = Math.hypot(c[1] - 165, c[2] - 206)
    if (Math.abs(d - 142) < 0.01 && map.calls[i + 1]?.[0] === "rotate") ring.arrows.push({ a: Math.atan2(c[1] - 165, 206 - c[2]), head: map.calls[i + 1][1], alpha: map.calls[i + 2].at(-1) })
    else if (Math.abs(d - 143) < 0.01 && map.calls[i + 2]?.[0] === "scale") ring.push(Math.atan2(c[1] - 165, 206 - c[2])); else if (d < 150) on.push({ x: c[1] - 165, y: 206 - c[2], d })
  })
  return { on, ring }
}
const me = (h = 0) => ({ x: 1000, y: 2000, h, v: 0, vx: 0, vy: 0 }), U = (id, x, y, o) => ({ id, n: "Alpha " + id, s: "chase", x: 1000 + x, y: 2000 + y, h: 0, v: 0, ...o })
const msg = (units, o) => () => ({ v: 1, on: true, t: 10, st: "pursuit", me: me(), units, blocks: [], news: [], count: { on: 1, down: 0 }, heat: { l: 5, p: 0.5, top: 7 }, ...o })

console.log("On the map")
run(9000, msg([U(1, 0, 60)])) // it zooms to 120 m
let m = marks()
check(m.on.length === 1 && m.ring.length === 0 && m.on[0].x === 0 && Math.abs(m.on[0].y - 67) < 1, "60 m ahead: half way up, nothing on the ring")
const wrap = a => Math.atan2(Math.sin(a), Math.cos(a))
for (const h of [0, 1, 2.5, -2]) {
  run(400, msg([U(1, 0, 150, { h: 0.7 }), U(2, -310, 0), U(3, 0, -5000), U(4, 700, 700)], { me: me(h) }))
  m = marks()
  const w = m.ring.arrows[0];
  check(m.on.length === 0 && m.ring.length === 0 && m.ring.arrows.length === 1 && Math.abs(wrap(w.a + h)) < 0.03 && Math.abs(wrap(w.head - 0.7 + h)) < 0.03, `heading ${h}: 150 m away is an arrow on the ring where the car is, and it points the way it goes. More than 2.5 maps away is nothing`)
}
const seen = d => { run(900, msg([U(1, 0, d, { h: 2 })])); const w = marks().ring.arrows[0]; return w ? w.alpha : 0 }
const row = [130, 160, 200, 240, 280, 310].map(seen)
check(row[0] > 0.9 && row.every((v, i) => !i || v < row[i - 1]) && row[5] === 0 && row[4] < 0.25, "the nearer to the edge of the map, the stronger: " + row.map(v => Math.round(v * 100) + " %").join(", "))
run(400, msg([], { blocks: [{ k: "spikes", x: 1000, y: 2400, h: 0, w: 4 }], air: { x: 1000, y: 2600, h: 0, sees: true } }))
m = marks()
check(m.on.length === 0 && m.ring.length === 0 && !m.ring.arrows.length, "a strip and the helicopter far away: not there")
run(400, msg([], { blocks: [{ k: "block", x: 1000, y: 2050, h: 0, w: 4 }], air: { x: 1000, y: 2140, h: 1, sees: false } }))
m = marks()
check(m.on.length === 1 && m.ring.arrows.length === 1 && Math.abs(m.ring.arrows[0].head - 1) < 0.01, "roadblock 50 m away on the map, helicopter 140 m away on the ring with its own way")

console.log("Jumps")
run(600, msg([U(1, 0, -100)]))
run(16, msg([U(1, 0, 60)]))
check(Math.abs(marks().on[0].y - 67) < 1, "the same car 160 m further: there at once")
run(600, msg([U(1, 0, 40)]))
run(16, msg([U(1, 0, 70, { n: "Alpha 7" })]))
check(Math.abs(marks().on[0].y - 78.2) < 1.5, "another car with the same number: there at once")
run(16, msg([U(1, 0, 60, { n: "Alpha 7" })]))
let y = marks().on[0].y
check(y < 78 && y > 68, "10 m: smooth")

console.log("Search")
run(600, msg([U(1, 0, 60, { see: 80, fan: 0.5 })], { st: "searching", esc: 0.3, search: { sus: 0.8, by: "Alpha 1" }, lookout: { x: 1000, y: 2000, r: 150 } }))
check(map.calls.some(c => c[0] === "setLineDash" && c[1].length) && map.calls.filter(c => c[0] === "arc" && Math.abs(c[5] - c[4] - 1) < 0.001).length === 1, "circle and one cone")
run(300, msg([U(1, 0, 60)], { st: "searching", search: { sus: 0 } }))
check(!map.calls.some(c => c[0] === "setLineDash" && c[1].length), "no circle without a place")
run(300, msg([U(1, 0, 60)], { st: "searching" }))
check(shown, "and without any of it")

console.log("Search area")
{
  const dashes = () => map.calls.some(c => c[0] === "setLineDash" && c[1].length), said = s => map.calls.some(c => c[0] === "fillText" && String(c[1]).includes(s)), L = (x, y, r) => ({ st: "searching", lookout: { x, y, r } })
  run(1500, msg([U(1, 0, 60)], L(1040, 2060, 150))); map.calls.length = 0; run(16, msg([U(1, 0, 60)], L(1040, 2060, 150))); check(dashes() && said("Last seen"), "a dashed circle, and the place where they saw it last")
  map.calls.length = 0; run(16, msg([U(1, 0, 60)])); check(!dashes() && !said("Last seen"), "they see it again: gone in the same picture")
  run(1500, msg([], L(1900, 2000, 150))); const with_ = () => { map.calls.length = 0; run(16, msg([], L(1900, 2000, 150))); return map.calls.filter(c => c[0] === "scale" && c[1] === 1.45).length }; check(with_() === 1 && !dashes(), "far outside of the map: an arrow on its rim")
  run(400, msg([U(1, 0, 60)]))
}

console.log("The end")
const card = canvases.find(e => e.part === "card")
run(1000, msg([U(1, 0, 5)], { st: "busted", bust: 1 }))
check(Number(card.style.opacity) > 0.9 && hud.info().ending === null, "arrest: the title is there")
hud.feed({ on: false, how: "busted", t: 10, top: 7, down: 1 })
run(3000)
check(hud.info().ending === "busted" && shown && Number(card.style.opacity) === 1 && Number(map.style.opacity) === 0, "the end: only the final screen")
hud.feed(msg([], { st: "busted" })())
check(hud.info().ending === "busted", "a late message does not bring the chase back")
run(2600)
check(Number(card.style.opacity) < 0.3, "gone after 5 s")
run(2000)
check(!shown && !frame && hud.info().status === "", "everything away, no work left")
run(500, msg([U(1, 0, 60)]))
check(shown && hud.info().ending === null && marks().on.length === 1, "the next chase")
hud.feed({ on: false, how: "busted", t: 10, top: 7, down: 1 })
run(500)
check(Number(card.style.opacity) > 0.9, "busted without the arrest before it")
run(7000, msg([U(1, 0, 60)], { st: "pursuit" }))
hud.feed({ on: false, how: "stopped" })
run(1500)
check(!shown, "stopped: away at once")
console.log(`${all} checks, ${failed} failed`)
process.exit(failed ? 1 : 0)
