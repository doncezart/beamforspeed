// How far are the marks on the map from where they belong? Drives a car at 200 km/h through bends, sends uneven messages like the game does and compares every
// drawn mark with the truth of the same moment. Run: node dev_tests/hud_lag_test.mjs [another hud.js to compare]
import { readFileSync } from "node:fs"
import { dirname, join, resolve } from "node:path"
import { fileURLToPath } from "node:url"
const here = dirname(fileURLToPath(import.meta.url)), NOW = join(here, "../policecommand/ui/modules/apps/PoliceChaseHud/hud.js"), { sin, cos, hypot, sqrt, max, round, PI } = Math
let clock = 0, frame = null, seed = 7
const random = () => (seed = (seed * 16807) % 2147483647) / 2147483647
globalThis.window = globalThis
globalThis.Path2D = class { moveTo() {} lineTo() {} }
globalThis.addEventListener = globalThis.removeEventListener = () => {}
globalThis.requestAnimationFrame = f => { frame = f; return 1 }; globalThis.cancelAnimationFrame = () => {}

function trial(file, { every, jitter, look, stamped, moving, marksClock = stamped, pace = 1 }) {
  seed = 7; clock = 5000; frame = null
  const made = []
  globalThis.document = { fonts: null, createElement(tag) {
    const calls = [], c = new Proxy({}, { get: (t, k) => k in t ? t[k] : k === "measureText" ? s => ({ width: String(s).length * 9 }) : String(k).startsWith("create") ? () => ({ addColorStop() {} }) : (...a) => { calls.push([k, ...a]) }, set: (t, k, v) => { t[k] = v; return true } })
    const el = { style: {}, appendChild() {}, insertBefore() {}, remove() {}, getContext: () => c, calls, clientWidth: 1920, clientHeight: 1080, width: 1, height: 1 }
    made.push(el); return el } }
  new Function(readFileSync(join(dirname(file), "../BeamForSpeedStyle/style.js"), "utf8"))()
  new Function(readFileSync(file, "utf8"))()
  const hud = PoliceChaseHud.create(document.createElement("div"), { now: () => clock }), map = made.find(e => e.part ? e.part === "map" : e.width === 330 && e.style.left === "44px")
  // the truth: s = metres along a road with bends (up to about 0.35 rad/s at 200 km/h)
  const V = 200 / 3.6, road = [[0, 0]], head = s => 0.9 * sin(s / 170) + 0.5 * sin(s / 410 + 1)
  for (let s = 1; s < 4000; s++) { const h = head(s); road.push([road[s - 1][0] + sin(h), road[s - 1][1] + cos(h)]) }
  const spot = s => { const i = Math.floor(s), f = s - i, a = road[i], b = road[i + 1]; return { x: a[0] + (b[0] - a[0]) * f, y: a[1] + (b[1] - a[1]) * f, h: head(s), v: V, vx: sin(head(s)) * V, vy: cos(head(s)) * V } }
  const START = 5000, mine = t => 200 + (t - START) / 1000 * V * pace, his = t => moving ? 255 + (t - START) / 1000 * V * pace + 18 * sin((t - START) / 2600 * pace) : 260 + Math.floor((mine(t) - 200) / 60) * 60
  const cut = v => Math.floor(v * 10) / 10, queue = []
  let nextA = START, nextB = START + 17, looked = -1e9, mark = null
  const off = [], jerk = []
  let old = null
  for (let n = 0; n < 60 * 20; n++) {
    clock = START + n * 1000 / 60
    const send = (due, make) => { while (due <= clock) { const s = due, d = make(s); queue.push([s + 6 + random() * jitter, d]); due += every * (0.85 + 0.3 * random()) } return due }
    nextA = send(nextA, s => () => hud.feed({ on: true, idle: true, st: "idle", clk: stamped ? round(s) / 1000 : undefined, t: s / 1000, me: spot(mine(s)), units: [], blocks: [], news: [], warn: [], count: {} }))
    nextB = send(nextB, s => {
      if (s - looked >= look) { looked = s; const p = spot(his(s)); mark = { kind: "patrol", id: moving ? 4 : 100 + Math.floor((mine(s) - 200) / 60), x: cut(p.x), y: cut(p.y) }; if (stamped) { mark.vx = moving ? p.vx : 0; mark.vy = moving ? p.vy : 0 } }
      const m = { ...mark }
      return () => hud.car({ on: true, clk: marksClock ? round(s) / 1000 : undefined, nitro: {}, fuel: {}, marks: [m] }) })
    queue.sort((a, b) => a[0] - b[0]); while (queue.length && queue[0][0] <= clock) queue.shift()[1]()
    map.calls.length = 0
    if (frame) { const f = frame; frame = null; f() }
    if (n < 420) continue // it needs a moment to get to know the clock and to zoom out
    const a = spot(mine(clock)), b = spot(his(clock)), rx = b.x - a.x, ry = b.y - a.y
    const right = rx * cos(a.h) - ry * sin(a.h), ahead = rx * sin(a.h) + ry * cos(a.h)
    const own = hud.info().onMap, old_ = !own && map.calls.filter(c => c[0] === "setTransform" && c[2] === 0 && c[5] !== 0 && c[5] !== undefined).pop() // before Round V: the mark is the only thing with a transform of its own
    const found = own ? own[0] : old_ && { x: old_[5] - 165, y: (map.part ? 206 : 208) - old_[6] }
    if (!found) { old = null; continue }
    const k = (150 - 16) / 260, x = found.x, y = found.y, ex = x - right * k, ey = y - ahead * k
    off.push(hypot(ex, ey) / k)
    if (old && (moving || old[2] === mark.id)) jerk.push(hypot(ex - old[0], ey - old[1]))
    old = [ex, ey, mark.id]
  }
  off.sort((a, b) => a - b)
  const mean = off.reduce((a, b) => a + b, 0) / off.length
  return { mean, p95: off[Math.floor(off.length * 0.95)], jerk: sqrt(jerk.reduce((a, b) => a + b * b, 0) / jerk.length), n: off.length }
}
const CASES = [
  ["Round J: places looked up 5 times a second, no speed, no clock", { every: 50, jitter: 30, look: 200, stamped: false, moving: true }, 6.5, 0.5],
  ["20 messages a second, speed, the clock only in the police message (main.lua without clk)", { every: 50, jitter: 30, look: 0, stamped: true, marksClock: false, moving: true }, 3, 0.5],
  ["20 messages a second, speed and clock", { every: 50, jitter: 30, look: 0, stamped: true, moving: true }, 1.2, 0.12],
  ["10 messages a second, speed and clock", { every: 100, jitter: 60, look: 0, stamped: true, moving: true }, 1.6, 0.2],
  ["in slow motion (0.25), speed and clock", { every: 50, jitter: 30, look: 0, stamped: true, moving: true, pace: 0.25 }, 1.2, 0.12],
]
const other = process.argv[2] && resolve(process.argv[2])
let failed = 0
console.log("Distance between a drawn mark and where it belongs, both cars at 200 km/h in bends. Jerk: how unevenly it moves from picture to picture (0 = perfectly smooth)")
for (const [name, how, most, rough] of CASES) {
  const say = r => `${r.mean.toFixed(2)} m on average, ${r.p95.toFixed(2)} m at worst (95 %), jerk ${r.jerk.toFixed(2)} points`
  if (other) console.log("  before  " + name + ": " + say(trial(other, how)))
  const r = trial(NOW, how), ok = r.n > 300 && r.p95 < most && r.jerk < rough
  if (!ok) failed++
  console.log((ok ? "  ok      " : "  FAIL    ") + name + ": " + say(r))
}

// Round V: hard steering in a town (up to 1.4 rad/s, the way the player really drives) and a camera that is turned. How far off is the map's direction, and how
// far off is the mark of a place on the circle that the car drives past? In degrees and in points on the screen
function steering(file, every, posed) {
  seed = 7; clock = 5000; frame = null
  globalThis.document = { fonts: null, createElement() { const c = new Proxy({}, { get: (t, k) => k in t ? t[k] : k === "measureText" ? s => ({ width: String(s).length * 9 }) : String(k).startsWith("create") ? () => ({ addColorStop() {} }) : () => {}, set: (t, k, v) => { t[k] = v; return true } }); return { style: {}, appendChild() {}, insertBefore() {}, remove() {}, getContext: () => c, clientWidth: 1920, clientHeight: 1080, width: 1, height: 1 } } }
  new Function(readFileSync(join(dirname(file), "../BeamForSpeedStyle/style.js"), "utf8"))(); new Function(readFileSync(file, "utf8"))()
  const hud = PoliceChaseHud.create(document.createElement("div"), { now: () => clock }), V = 18, way = [[0, 0, 0]], turns = s => 1.4 * Math.tanh(4 * sin(s / 9)) * (sin(s / 31) > -0.2 ? 1 : 0) // rad/s
  for (let ms = 1; ms < 14000; ms++) { const p = way[ms - 1], h = p[2] + turns(ms / 1000 * V) / 1000; way.push([p[0] + sin(h) * V / 1000, p[1] + cos(h) * V / 1000, h]) }
  const spot = t => { const p = way[Math.floor(t - 5000)]; return { x: p[0], y: p[1], h: p[2], v: V, vx: sin(p[2]) * V, vy: cos(p[2]) * V } }, looks = t => way[Math.floor(t - 5000)][2] + 0.5 * sin(t / 400), wrap = a => ((a + PI) % (2 * PI) + 2 * PI) % (2 * PI) - PI
  const queue = [], turn = [], cam = [], ring = []
  let due = 5000
  for (let n = 0; n < 60 * 13; n++) {
    clock = 5000 + n * 1000 / 60
    const s = clock, me = spot(s), delay = 6 + random() * 12, cut = v => round(v * 10000) / 10000, near = Math.floor((n / 60) / 3) * 3, P = way[Math.min(way.length - 1, (near + 1.5) * 1000 | 0)], place = { kind: "patrol", id: near, x: P[0] + 14, y: P[1] + 6, vx: 0, vy: 0 }
    if (posed) queue.push([s + delay, () => hud.pose([s / 1000, cut(me.x), cut(me.y), cut(me.h), cut(looks(s)), me.vx, me.vy])])
    if (clock >= due) { due = clock + every; queue.push([s + delay, () => { hud.feed({ on: true, idle: true, st: "idle", clk: s / 1000, t: s / 1000, me, units: [], blocks: [], news: [], warn: [], count: {} }); hud.car({ on: true, clk: s / 1000, nitro: {}, fuel: {}, marks: [place], look: looks(s) }) }]) }
    queue.sort((a, b) => a[0] - b[0]); while (queue.length && queue[0][0] <= clock) queue.shift()[1]()
    if (frame) { const f = frame; frame = null; f() }
    if (n < 60) continue
    const i = hud.info(), m = i.marks.find(m => m.key === "patrol:" + near)
    if (i.pose) { turn.push(Math.abs(wrap(i.pose.h - me.h)) * 180 / PI); cam.push(Math.abs(wrap(i.pose.look - looks(s))) * 180 / PI) }
    if (m && m.alpha > 0.3) ring.push(Math.abs(wrap(m.at - Math.atan2(place.x - me.x, place.y - me.y) + me.h)) * 514)
  }
  const of = l => { l.sort((a, b) => a - b); return [l.reduce((a, b) => a + b, 0) / l.length, l[Math.floor(l.length * 0.95)]] }
  return { turn: turn.length ? of(turn) : null, cam: cam.length ? of(cam) : null, ring: of(ring) }
}
const tell = r => (r.turn ? `map ${r.turn[0].toFixed(2)} (${r.turn[1].toFixed(2)}) degrees, camera ${r.cam[0].toFixed(2)} (${r.cam[1].toFixed(2)}) degrees, ` : "") + `mark on the circle ${r.ring[0].toFixed(1)} (${r.ring[1].toFixed(1)}) points`
console.log("Hard steering in a town: how far off on average (and in the worst 5 % of the pictures)")
if (other) console.log("  before  15 messages a second: " + tell(steering(other, 1000 / 15, false)))
const slow = steering(NOW, 1000 / 15, false), quick = steering(NOW, 1000 / 15, true), fine = quick.turn[1] < 2.2 && quick.cam[1] < 2.6 && quick.ring[1] < 24
console.log("  now     15 messages a second, no pose: " + tell(slow))
console.log((fine ? "  ok      " : "  FAIL    ") + "15 messages a second and the pose with every frame: " + tell(quick))
if (!fine) failed++
CASES.push(0)
console.log(`${CASES.length} checks, ${failed} failed`)
process.exit(failed ? 1 : 0)
