// Tests the circle, the alerts, the instrument in Beam for Speed and the display outside a chase, without a browser. Run: node dev_tests/hud_ring_test.mjs
import { readFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"
let clock = 1000, frames = [], all = 0, failed = 0
const check = (ok, text) => { all++; if (!ok) failed++; console.log((ok ? "  ok    " : "  FAIL  ") + text) }
const made = []
function element(tag) {
  const calls = []
  const c = new Proxy({ canvas: null }, {
    get: (t, k) => k in t ? t[k] : k === "measureText" ? s => ({ width: String(s).length * 9 }) : k.startsWith?.("create") ? (...a) => { if (a.some(v => v !== v)) throw new Error("not a number in a gradient"); return { addColorStop() {} } }
      : (...a) => { for (const v of a) if (typeof v === "number" && v !== v) throw new Error("not a number in " + String(k)); if (calls.length > 4000) calls.length = 0; calls.push([k, ...a]) },
    set: (t, k, v) => { if (typeof v === "string" && /NaN|undefined/.test(v)) throw new Error("bad value for " + String(k) + ": " + v); t[k] = v; return true }, has: () => true,
  })
  const el = { tag, style: {}, children: [], appendChild(e) { this.children.push(e) }, insertBefore(e) { this.children.push(e) }, remove() {}, getContext: () => c, calls, clientWidth: 1920, clientHeight: 1080, width: 1, height: 1 }
  made.push(el)
  return el
}
globalThis.window = globalThis
globalThis.document = { createElement: element, fonts: null }
globalThis.Path2D = class { moveTo() {} lineTo() {} }
globalThis.addEventListener = globalThis.removeEventListener = () => {}
globalThis.performance = { now: () => clock }
globalThis.requestAnimationFrame = f => { frames.push(f); return frames.length }; globalThis.cancelAnimationFrame = () => {}
const here = dirname(fileURLToPath(import.meta.url))
for (const f of ["BeamForSpeedStyle/style.js", "PoliceChaseHud/hud.js", "BeamForSpeedHud/hud.js"]) new Function(readFileSync(join(here, `../policecommand/ui/modules/apps/${f}`), "utf8"))()
const { bearing, spread, merge, Alerts, carState } = PoliceChaseHud, PI = Math.PI, near = (a, b, e = 0.002) => Math.abs(a - b) < e

console.log("Directions")
check(near(bearing(0, 0, 0, 0, 9), 0) && near(bearing(0, 0, 0, 9, 0), PI / 2) && near(bearing(0, 0, 0, -9, 0), -PI / 2) && near(Math.abs(bearing(0, 0, 0, 0, -9)), PI), "ahead, right, left, behind")
check(near(bearing(100, 50, PI / 2, 200, 50), 0) && near(bearing(100, 50, PI / 2, 100, 150), -PI / 2), "it turns with the car")

console.log("Neighbours")
const gaps = list => { const l = list.map(i => ({ half: i.half, p: ((i.p % (2 * PI)) + 2 * PI) % (2 * PI) })).sort((a, b) => a.p - b.p); let least = 9; l.forEach((A, i) => { const B = l[(i + 1) % l.length]; if (l.length > 1) least = Math.min(least, B.p - A.p + (i === l.length - 1 ? 2 * PI : 0) - A.half - B.half) }); return least }
let l = spread([{ a: 1, half: 0.05 }, { a: 2, half: 0.05 }])
check(near(l[0].p, 1) && near(l[1].p, 2), "with room they stand where they belong")
l = spread([{ a: 1, half: 0.05 }, { a: 1.02, half: 0.05 }])
check(gaps(l) > -0.001 && near((l[0].p + l[1].p) / 2, 1.01), "two on one spot: both step aside")
l = spread([{ a: 1, half: 0.05, pri: 9, id: 1 }, { a: 1, half: 0.05, pri: 1 }])
check(near(l.find(i => i.id).p, 1, 0.012) && gaps(l) > -0.001, "the danger hardly moves")
l = spread([{ a: 0.01, half: 0.05 }, { a: -0.01, half: 0.05 }, { a: 6.28, half: 0.05 }])
check(gaps(l) > -0.003, "also across straight ahead")
let worst = 9; for (let n = 0; n < 200; n++) worst = Math.min(worst, gaps(spread(Array.from({ length: 16 }, () => ({ a: Math.random() * 1.5 - 0.7, half: 0.03 + Math.random() * 0.04, pri: 1 + Math.floor(Math.random() * 6) })))))
check(worst > -0.02, `16 on a quarter of the circle, 200 times: at worst ${(-worst * 514).toFixed(1)} points of overlap`)
check(spread([]).length === 0 && spread([{ a: -1, half: 1 }])[0].p > 0, "none, one")
l = merge([{ a: 3.1, d: 40 }, { a: -3.1, d: 20 }, { a: 1, d: 30 }], 0.1)
check(l[0].d === 20 && l[0].n === 2 && !l[0].lead && l.find(i => i.d === 40).lead === l[0] && l.find(i => i.d === 30).n === 1, "police cars behind each other are one mark, the nearest leads")

console.log("Words at the top")
const A = (n, tone, text) => ({ n, text: text || "news " + n, tone })
let q = Alerts()
check(q.push("p", A(1), 0) && !q.push("p", A(1), 10) && q.at(10).text === "News 1", "each number once")
check(q.push("c", A(1), 20), "the same number from the other side is something else")
check(q.at(1400) === null && q.at(1600).id === "c1", "one at a time, quicker when somebody waits")
check(q.at(3300) !== null && q.at(3800) === null, "about 2 s")
q = Alerts(); q.push("p", A(1), 0); q.at(0); for (let i = 2; i < 8; i++) q.push("p", A(i), 1)
check(q.size() === 3, "three wait at most")
q.push("p", A(9, "danger"), 100); q.at(100)
check(q.at(300).tone === "danger", "danger does not wait for news")
q = Alerts(); q.push("p", A(1, "danger"), 0); q.at(0); q.push("p", A(2, "danger"), 10); q.push("p", A(3), 10)
check(q.at(300).id === "p1", "but one danger lets the other one finish"); q.at(1400)
check(q.at(1600).id === "p2" , "danger before news")
q = Alerts(); for (const bad of [null, undefined, {}, { n: 1 }, { text: "x" }, []]) q.push("p", bad, 0)
check(q.at(1) === null, "half an alert is none")

console.log("What the mode sends")
let s = carState({ nitro: { left: 0.5, on: true }, fuel: { left: 2, low: true }, tyres: { fl: 1, rr: 2 }, parts: { engine: 0.4 }, lamps: { engine: 1 }, marks: { 1: { kind: "fuel", x: 1, y: 2 } } })
check(s.nitro.left === 0.5 && s.nitro.on && s.fuel.left === 1 && s.tyres.FL === 1 && s.tyres.RR === 2 && s.tyres.FR === 0 && s.parts.engine === 0.4 && s.parts.body === 0 && s.marks.length === 1, "the new names")
s = carState({ nitro: 0.3, push: true, full: 0.2, warn: "low", word: "DRIFT", arrows: { 1: { kind: "fuel", dist: 5, angle: 1 } } })
check(s.nitro.left === 0.3 && s.nitro.on && s.fuel.left === 0.2 && s.fuel.low && s.nitro.word === "DRIFT" && s.marks.length === 1 && s.tyres === null && s.lamps === null, "the old names")
s = carState({ nitro: {}, fuel: {}, lamps: {}, tyres: {}, parts: {}, marks: {} })
check(s.nitro.left === 0 && s.lamps === null && s.tyres === null && s.parts === null && s.marks.length === 0, "empty tables")

console.log("The display")
let shown = false
const host = element("div"), hud = PoliceChaseHud.create(host, { now: () => clock, onShown: v => { shown = v } }), mode = BeamForSpeedHud.create(element("div"), {})
const layer = name => { const e = made.find(e => e.part === name); if (!e) throw new Error("no layer " + name); return e }
const heat = layer("heat"), dial = layer("dial"), map = layer("map"), radio = layer("radio"), card = layer("card")
const run = (ms, f) => { for (let t = 0; t < ms; t += 16) { clock += 16; if (f && t % 48 === 0) f(); const now = frames; frames = []; for (const g of now) g() } }
const me = (o = {}) => ({ x: 0, y: 0, h: 0, v: 0, vx: 0, vy: 0, ...o }), idle = (o = {}) => ({ v: 1, on: true, idle: true, st: "idle", t: 1, bust: 0, esc: 0, me: me(), units: {}, blocks: {}, news: {}, warn: {}, count: {}, ...o })
const U = (id, x, y, o) => ({ id, n: "Alpha " + id, s: "chase", x, y, h: 0, v: 0, ...o }), chase = (o = {}) => ({ ...idle(), idle: undefined, st: "pursuit", heat: { l: 5, p: 0.5, top: 5 }, count: { on: 1, down: 0 }, radio: { id: 1, who: "A", text: "Hello" }, ...o })
const op = e => Number(e.style.opacity), marks = type => hud.info().marks.filter(m => (!type || m.type === type) && m.alpha > 0.1 && !m.lead), at = key => hud.info().marks.find(m => String(m.key) === key)?.at
const angle = a => { a = ((a % (2 * PI)) + 2 * PI) % (2 * PI); return a > PI ? a - 2 * PI : a }
run(900, () => hud.feed(idle()))
check(shown && op(dial) === 1 && op(map) === 1 && op(heat) === 0 && op(radio) === 0, "outside a chase: instrument and map, no heat bar, no radio")
run(500, () => hud.feed({ on: true, idle: true, me: me() }))
check(shown && op(dial) === 1, "with nearly nothing in the message")
const car = o => ({ on: true, money: 100, nitro: { left: 0.5, on: true }, fuel: { left: 0.05, low: true }, tyres: { fl: 1, fr: 2, rl: 0, rr: 0 }, parts: { tyres: 1, engine: 0.5, drive: 0.2, body: 0.9 }, lamps: { engine: 2, lights: 1, left: true }, ...o })
run(900, () => { hud.feed(idle()); hud.car(car({ marks: [{ kind: "fuel", x: 90, y: 0 }, { kind: "job", x: 0, y: 95 }, { kind: "repair", x: 0, y: -90 }, { kind: "nonsense", x: 1, y: 1 }, null] })) })
check(marks("place").length === 3 && near(angle(at("fuel1")), PI / 2) && near(angle(at("job1")), 0) && near(Math.abs(angle(at("repair1"))), PI), "places at 90, 0 and 180 degrees")
run(900, () => hud.feed(idle({ me: me({ h: PI / 2 }) })))
check(near(angle(at("fuel1")), 0, 0.01) && near(angle(at("job1")), -PI / 2, 0.01), "the car turns right: they turn left")
run(900, () => { hud.feed(idle()); hud.car(car({ marks: {} })) })
check(marks().length === 0, "no places: nothing on the circle")

console.log("Places: near only, each one once")
const place = PoliceChaseHud.places, F = (x, y, o) => ({ kind: "fuel", x, y, ...o }), seen = l => { run(1200, () => { hud.feed(idle()); hud.car(car({ marks: l })) }); return marks("place") }
check(place([F(0, 0), F(30, 0), F(60, 0), { kind: "repair", x: 10, y: 0 }], 60).length === 2, "three pumps are one gas station, the garage next to it stays")
check(place([F(0, 0), F(100, 0), F(50, 0)], 60).length === 1 && place([F(0, 0), F(100, 0)], 60).length === 2, "in any order, and two stations stay two")
check(place([null, 3, {}, { kind: "fuel" }, { kind: "x", x: 1, y: 1 }], 60).length === 1, "nonsense is left out")
const show = PoliceChaseHud.showing
check(show(300) === 0 && show(290) > 0.1 && show(290) < 0.2 && show(200) > show(250) && show(100) > 0.89 && show(20) === show(100), "nothing at 300 m, faint inside, full from 100 m")
check(seen([F(310, 0)]).length === 0 && seen([F(0, 90), F(0, 120), F(0, 150)]).length === 1, "on the circle as well")
check(seen([F(900, 0, { asked: true })]).length === 1 && seen([{ kind: "goal", x: 2000, y: 0 }]).length === 1, "the goal of a job and what was asked for show from anywhere")
run(1200, () => hud.car(car({ marks: [] })))

console.log("Directions, powers, speed")
const R = (n, a, b) => ({ n, now: { kind: a, name: a, dist: 400 }, next: { kind: b, name: b, dist: 900 }, left: 1 })
run(300, () => { hud.feed(idle()); hud.car(car({ route: null })) })
check(hud.info().route === null, "no picker"); hud.car(car({ route: R(1, "fuel", "repair") }))
const pickEl = layer("pick"), wrote = e => e.calls.filter(c => c[0] === "fillText").map(c => c[1])
check(op(pickEl) === 1 && wrote(pickEl).includes("fuel") && wrote(pickEl).includes("repair") && wrote(pickEl).includes("T"), "a tap is on the screen before the next frame, with the next one and the key")
for (let n = 2; n < 6; n++) { pickEl.calls.length = 0; hud.car(car({ route: R(n, "k" + n, "off"), alert: { n: 100 + n, text: "Showing the way" } })); if (!wrote(pickEl).includes("k" + n)) check(false, "tap " + n) }
check(hud.info().route.now.kind === "k5", "four quick taps, each at once"); run(300, () => hud.feed(idle()))
check(hud.info().alert === null, "and no words at the top that come limping behind")
run(1500, () => { hud.feed(idle()); hud.car(car({ route: R(9, "fuel", "off") })) }); run(1200, () => { hud.feed(idle()); hud.car(car({ marks: [F(900, 0)] })) })
check(op(pickEl) === 0 && marks("place").length === 1, "closed: it goes, and the picked place stays on the circle")
run(1500, () => { hud.feed(idle()); hud.car(car({ marks: [F(900, 0)], guide: false })) })
check(marks("place").length === 0, "until the mode says there are no directions any more")
const powersEl = layer("powers"); check(op(powersEl) === 0, "no powers: no slots")
const POW = (pick, o = {}) => ({ powersKey: "x", powersNextKey: "u", powers: [{ id: "oil", name: "Oil", icon: "oil", ready: 0.4, count: 1, max: 2 }, { id: "smoke", name: "Smoke", icon: "smoke", ready: 1, count: 2, max: 2 }, { id: "jammer", name: "Jammer", icon: "jammer", ready: 0.6, count: 0, max: 1 }, { id: "s", icon: "what", ready: 0.4 }].map((p, i) => ({ ...p, pick: i === pick })), ...o })
run(600, () => { hud.feed(idle()); hud.car(car(POW(0, { powersN: 4 }))) })
check(op(powersEl) === 1 && wrote(powersEl).includes("X") && wrote(powersEl).includes("1") && wrote(powersEl).includes("2") && wrote(powersEl).includes("0"), "the row of powers: the key, and how many of each")
check(op(pickEl) === 0 && hud.info().power === null, "no alert for the number that is there at the start")
run(200, () => { hud.feed(idle()); hud.car(car(POW(1, { powersN: 4 }))) })
check(hud.info().power === null, "nor when the pick changes by itself")
const tap = (pick, n, o) => { pickEl.calls.length = 0; hud.car(car(POW(pick, { powersN: n, ...o }))); return wrote(pickEl) }
let w = tap(1, 5)
check(op(pickEl) === 1 && w.includes("Smoke") && w.includes("2 of 2") && w.includes("U"), "next power: on the screen before the next frame, with its name, how many, and the key")
w = tap(2, 6); check(w.includes("Jammer") && w.includes("recharging 60%") && !w.includes("Smoke"), "tapped again: the picture changes at once; none left: how far it is")
w = tap(0, 7); check(w.includes("Oil") && w.includes("1 of 2"), "and again, one of two left while the other one comes back")
clock += 16; hud.car(car({ ...POW(2, { powersN: 8 }), powers: POW(2).powers.map(p => ({ ...p, wait: 11.4 })) })); check(wrote(pickEl).includes("ready in 12 s"), "with the seconds, if they are sent")
run(1000, () => { hud.feed(idle()); hud.car(car(POW(2, { powersN: 8 }))) }); check(op(pickEl) === 1, "it stays for a moment")
run(650, () => { hud.feed(idle()); hud.car(car(POW(2, { powersN: 8 }))) }); check(op(pickEl) < 0.1 && hud.info().power === null, "gone about 1.4 s after the last tap")
run(400, () => { hud.feed(idle()); hud.car(car(POW(2, { powersN: 0 }))) }); check(hud.info().power === null, "counting starts again: no alert")

console.log("The place at the top")
const apart = () => { const l = Object.values(hud.info().top).filter(Boolean).sort((a, b) => a[0] - b[0]); return l.every((v, i) => !i || l[i - 1][1] <= v[0]) }
const chased = (o = {}) => ({ ...idle(), idle: undefined, st: "pursuit", heat: { l: 5, p: 0.5, top: 5 }, count: { on: 1, down: 0 }, ...o }), search = { search: { sus: 0.5, x: 0, y: 0, r: 90 }, st: "searching", esc: 0.4 }
for (const [name, msg] of [["driving", idle], ["a chase", chased], ["a search", o => chased({ ...search, ...o })]]) {
  let ok = true, both = 0, n = 0; const words = { n: "w" + name, text: "Spikes ahead", tone: "danger" }
  run(1500, () => hud.feed(msg())); run(150, () => hud.feed(msg({ alert: words })))
  const see = () => { if (!apart()) ok = false; const T = hud.info().top; if (T.pick && T.alert) both++ }
  const alone = hud.info().top.alert[0]; hud.car(car(POW(1, { powersN: 20 }))); hud.car(car(POW(2, { powersN: 21 }))); see()
  const place_ = hud.info().top.pick[0]
  for (let i = 0; i < 160; i++) { run(16, () => hud.feed(msg())); see() }
  check(ok && both > 5 && Math.abs(place_ - alone) < 1, name + ": the picker stands exactly where the alert was, the alert below it, nothing on top of each other")
  run(300, () => { hud.feed(idle()); hud.car(car(POW(0, { powersN: 0 }))) })
}
run(1500, () => { hud.feed(idle()); hud.car(car(POW(0, { powersN: 0 }))) })
hud.car(car(POW(1, { powersN: 1, route: R(50, "fuel", "repair") })))
check(hud.info().power && !hud.info().route || hud.info().route && !hud.info().power, "never both at once")
hud.car(car(POW(1, { powersN: 1, route: R(51, "repair", "job") }))); check(hud.info().route && hud.info().route.now.kind === "repair" && wrote(pickEl).includes("repair"), "directions after a power: directions")
pickEl.calls.length = 0; hud.car(car(POW(2, { powersN: 2, route: R(51, "repair", "job") }))); check(hud.info().power && !hud.info().route && wrote(pickEl).includes("Jammer"), "a power after directions: the power")
run(1900, () => { hud.feed(idle()); hud.car(car(POW(2, { powersN: 2, route: R(51, "repair", "job") }))) }); check(op(pickEl) < 0.02 && !hud.info().route, "and the older one does not come back")
hud.car(car(POW(2, { powersN: 2, route: R(52, "job", "off") }))); check(op(pickEl) === 1 && hud.info().route.now.kind === "job", "until its key is tapped again"); run(900, () => { hud.feed(idle()); hud.car(car(POW(2, { powersN: 2 }))) })

console.log("The switches of the car, and the bar of a chase")
{
  const SW = (pick, n = 3, o = {}) => ({ controlsKey: "rbracket", controlsNextKey: "lbracket", controls: [["ESC", "Sport", ""], ["ABS", "Off", "off"], ["DIFF", "Locked", "on"], ["DRIVE", "4WD", "on"], ["RANGE", "High", ""], ["LAUNCH", "On", "on"]].slice(0, n).map((p, i) => ({ id: "x" + i, name: p[0], state: o[p[0]] || p[1], tone: p[2], pick: i === pick })) })
  const sw = layer("controls"), near_ = layer("near"), bar_ = layer("chase"), state_ = layer("state"), bottom = el => parseFloat(el.style.top) + parseFloat(el.style.height)
  run(500, () => { hud.feed(idle()); hud.car(car()) }); check(op(sw) === 0, "a car without switches: nothing there")
  const place0 = near_.style.top
  run(500, () => { hud.feed(idle()); hud.car(car(SW(0))) }); let s_ = wrote(sw)
  check(op(sw) === 1 && ["[", "]", "ESC", "Sport", "ABS", "Off", "DIFF", "Locked"].every(x => s_.includes(x)), "a car with three: their names, how they stand, and the two keys as they are on the keyboard: " + s_)
  sw.calls.length = 0; run(300, () => { hud.feed(idle()); hud.car(car(SW(0))) }); check(!sw.calls.some(c => c[0] === "clearRect"), "nothing changes: it is not painted again")
  run(50, () => { hud.feed(idle()); hud.car(car(SW(0, 3, { ESC: "Off" }))) }); check(wrote(sw).includes("Off") && sw.calls.some(c => c[0] === "clearRect"), "switched: it is there in the next picture")
  sw.calls.length = 0; run(600, () => { hud.feed(idle()); hud.car(car(SW(5, 6))) }); s_ = wrote(sw); check(s_.includes("LAUNCH") && s_.includes("DIFF") && !s_.includes("ESC"), "six of them: four at a time, the picked one among them")
  check(near_.style.top !== place0, "what the police do stands above the switches then")
  run(900, () => { hud.feed(chased({ bust: 0.4, esc: 0 })); hud.car(car(SW(0))) }); const T = hud.info().top
  check(op(bar_) === 1 && wrote(bar_).includes("ESCAPE") && wrote(bar_).includes("BUSTED") && parseFloat(bar_.style.top) < 200 && op(state_) === 0, "busted and escape: at the top, nothing of it at the bottom")
  check(T.chase && T.chase[0] >= T.heat[1] && apart(), "right below the heat, and nothing on top of it"); check(op(near_) === 1 && op(sw) === 1 && Math.abs(bottom(near_) - bottom(sw)) > 50, "the switches and the police: one above the other")
  run(900, () => { hud.feed(idle()); hud.car(car()) }); check(op(bar_) === 0 && near_.style.top === place0, "no chase, another car: both gone, and everything back in its place")
  check(PoliceChaseHud.carState({ controls: {} }).controls.length === 0 && PoliceChaseHud.carState({ controls: { 1: { id: "a", name: "abs", state: "On" } }, controlsKey: "btn_a" }).controls[0].name === "ABS", "an empty Lua table, and one that comes as an object")
}

console.log("How it is painted: the game draws its page without the graphics card, so big things that change are what costs")
check(made.every(e => !e.style.perspective && !/perspective|rotate3d|rotateY|blur\(/.test((e.style.cssText || "") + (e.style.transform || ""))), "nothing is turned or blurred by the browser")
{
  const hadPath = globalThis.Path2D; globalThis.Path2D = hadPath || class { moveTo() {} lineTo() {} }
  hud.roads([0, -500, 0, 9000, 2, -300, 100, 300, 100, 1]); run(100, () => { hud.feed(idle()); hud.car(car()) }); const n0 = hud.info().sheets; check(n0 > 0, "the streets are painted onto their own picture")
  let q_ = 0; run(1000, () => { q_ += 0.512; hud.feed(idle({ me: me({ y: q_, v: 32, vy: 32 }) })); hud.car(car()) })
  check(hud.info().sheets - n0 <= 5, `the streets are painted ${hud.info().sheets - n0} times in a second of driving, not 60 times`)
  // the pose of every picture counts more than the message that comes later
  const at_ = hud.info(); clock += 16; hud.pose([clock / 1000, 5, q_ + 0.5, 0.7, 0.9, 0, 32]); hud.feed(idle({ me: me({ x: 0, y: q_ - 3, v: 32, vy: 32 }) }))
  run(48, () => {}); const p_ = hud.info().pose; check(at_.pose && Math.abs(p_.h - 0.7) < 0.45 && Math.abs(p_.x - 5) < 5, "the place of the car comes with every picture, the big message does not pull it back")
  hud.pose(null); hud.pose([1]); hud.pose({}); check(hud.info().faults === undefined || !Object.keys(hud.info().faults || {}).length || hud.info().faults === 0, "a broken one does nothing")
  run(1500, () => { hud.feed(idle()); hud.car(car()) })
}

console.log("The instrument and the map")
const geo = hud.info(), far = (x, y) => Math.max(...made.flatMap(e => e.calls.filter(c => c[0] === "arc" && c[1] === x && c[2] === y).map(c => c[3])))
run(200, () => { hud.feed(idle()); hud.car(car({ lamps: { engine: 1, lights: 2 } })) })
check(geo.dial.r <= geo.map.r && geo.dial.r > geo.map.r - 8, `the instrument is not bigger than the map: ${geo.dial.r * 2} and ${geo.map.r * 2} points`)
check(geo.dial.side === geo.map.side && geo.dial.bottom === geo.map.bottom, "the same height and the same distance from the edge")
check(geo.dial.reach <= geo.map.r + 35, "and the small instrument next to it is the only thing that reaches further")
run(96, () => hud.feed(idle())); map.calls.length = 0; run(112, () => hud.feed(idle())); check(map.calls.filter(c => c[0] === "clearRect").length <= 2, "standing still: the map is not painted 60 times a second"); check(far(184, 152) <= 151 && far(165, 206) === 150, "nothing is drawn further out than that")

const fx = (v, on, power) => { hud.fx(power === undefined ? true : power); run(4000, () => { hud.feed(idle({ me: me({ v: v / 3.6 }) })); hud.car(car({ nitro: { left: 0.5, on } })) }); return hud.info().fx }
const f120 = fx(120, false), f200 = fx(200, false), f300 = fx(300, false), n200 = fx(200, true), half = fx(300, true, 0.5), none = fx(300, true, false)
check(f120.level === 0 && f200.level > 0.05 && f300.level > f200.level && f300.level < 0.55, "effects of speed: from 130 km/h, more the faster, never much without nitrous")
check(n200.level > f200.level * 1.5 && n200.blue > 0.9 && f300.blue === 0, "nitrous: stronger and blue")
check(half.level > 0 && half.level < n200.level && none.level === 0 && none.blue === 0, "half, and switched off"); hud.fx(true)

const pics = d => { clock += 50; hud.feed(d) }
run(1200, () => pics(chase({ units: [U(1, -20, 0), U(2, -60, 1), U(3, 140, 0), U(4, 0, 400), U(5, 30, 0, { s: "out" })] })))
check(op(heat) === 1 && op(radio) === 1 && marks("cop").length === 2, "a chase: one mark for the two on the left, one for the far one, none for a wreck or 400 m")
const a20 = marks("cop").find(m => m.key === 1).alpha, a140 = marks("cop").find(m => m.key === 3).alpha
check(a20 > 0.6 && a140 < 0.45, `stronger when near: ${a20.toFixed(2)} at 20 m, ${a140.toFixed(2)} at 140 m`)
run(1200, () => pics(chase({ units: [U(1, 0, -20)], warn: [{ k: "ram", l: 0.9, a: PI, d: 20, id: 1 }, { k: "block", l: 0.3, a: 0, d: 300 }, { k: "what", l: 1, a: 1 }, {}] })))
check(marks("danger").length === 2 && marks("cop").length === 0, "a car that attacks is only shown as the danger, unknown kinds are left out")
run(900, () => pics(chase({ warn: {} })))
check(marks().length === 0, "over: gone")

console.log("The warning at the bottom")
const radar = layer("radar")
check(op(radar) === 0, "nobody near: not there")
run(900, () => pics(chase({ units: [U(1, 0, -20), U(2, 0, -90)] })))
check(op(radar) === 1 && marks("cop").length === 1 && Math.abs(angle(marks("cop")[0].at)) < 2.9, "somebody close behind: the radar comes up, that car is not on the circle twice, the one further back steps to its side")
run(900, () => pics(chase({ units: [U(1, 0, -12)], threat: { k: "pit", n: "Alpha 1", d: 3, c: 2, side: -1, ph: "soon", lv: 0.8 }, warn: [{ k: "ram", l: 0.9, a: PI, d: 3, id: 1 }] })))
check(op(radar) === 1 && marks("danger").length === 0, "a PIT from behind stands at the bottom, not on the circle as well")
run(1700, () => pics(chase({ units: [] })))
check(op(radar) === 0, "over: gone")

run(600, () => pics(chase({ units: [U(1, 0, -9)], threat: { k: "hooked", n: "Alpha 1", d: 3, c: 0, side: 0, ph: "now", lv: 0.6, tip: "NITROUS", wheel: "RL" } })))
check(op(radar) === 1 && hud.info().tip === "NITROUS" && wrote(radar).includes("NITROUS"), "the net is on: what to do stands there")
run(200, () => pics(chase({ units: [U(1, 0, -9)], threat: { k: "hooked", n: "Alpha 1", ph: "now", lv: 0.3, tip: "WEAVE" } }))); check(hud.info().tip === "WEAVE", "and it changes with it")
run(1700, () => pics(chase({ units: [] })))

console.log("From chase to chase")
hud.feed({ on: false, how: "escaped", t: 10, top: 7, down: 1 })
run(500, () => hud.feed(idle()))
check(op(card) === 1, "got away with the mode on: the big screen at once")
run(700, () => hud.feed(idle()))
check(op(card) === 1 && op(dial) === 1 && op(heat) === 0, "and the instrument stays")
run(6000, () => hud.feed(idle()))
check(op(card) === 0 && op(dial) === 1 && hud.info().ending === null && hud.info().status === "" && shown, "then the drive goes on")
run(800, () => hud.feed(chase({ radio: { id: 1, who: "B", text: "Again" } })))
check(op(radio) === 1 && op(heat) === 1, "the next chase counts its radio lines from 1 again")
hud.feed({ on: false, how: "busted", t: 10, top: 7, down: 1 })
let off = false; run(5000, () => { hud.feed(idle()); if (!shown) off = true })
check(op(dial) === 0 && !off, "busted: only the final screen"); run(2500, () => { hud.feed(idle()); if (!shown) off = true })
check(op(dial) === 1 && op(card) === 0 && !off, "then the instrument is back, it never switches off in between")
hud.feed(idle({ alert: { n: 1, text: "Hello" } })); run(300, () => hud.feed(idle({ alert: { n: 1, text: "Hello" } })))
check(hud.info().alert === "Hello", "words at the top without a chase"); run(3000, () => hud.feed(idle({ alert: { n: 1, text: "Hello" } })))
check(hud.info().alert === null, "once")
hud.car(car({ noteId: 5, note: "Midnight blue" })); run(300, () => hud.feed(idle()))
check(hud.info().alert === "Midnight blue", "the old note is shown the same way")

console.log("The page with the result")
run(500, () => hud.feed(chase())); hud.feed({ on: false, how: "escaped", t: 10, top: 7, down: 1 }); run(300, () => hud.feed(idle())); hud.result(true); run(900, () => hud.feed(idle()))
let twice = false; run(1500, () => { hud.feed(idle()); if (op(card) > 0.02) twice = true }); hud.result(false); run(5000, () => { hud.feed(idle()); if (op(card) > 0.02) twice = true })
check(!twice && op(dial) === 1, "it is there: no second final screen, not even when it closes")
run(500, () => hud.feed(chase())); hud.feed({ on: false, how: "busted", t: 10, top: 7, down: 1 }); run(500, () => hud.feed(idle())); const had = op(card); hud.result(true); run(600, () => hud.feed(idle()))
check(had === 1 && op(card) < 0.02 && op(dial) === 1, "busted: the page takes over from the card, and the instrument is back"); hud.result(false)
twice = false; run(6000, () => { hud.feed(idle()); if (op(card) > 0.02) twice = true }); check(!twice, "busted: closing the page early does not bring the big screen back")

console.log("Race, event, patrol on the circle")
const K = (kind, x, y, o) => ({ kind, x, y, ...o })
check(seen([K("race", 900, 0), K("event", 0, 200), K("patrol", -200, 0)]).length === 3, "all three have a mark; the goal of a race from anywhere")
check(seen([K("patrol", 260, 0)]).length === 0 && seen([K("patrol", 90, 0)]).length === 1 && seen([K("event", 320, 0)]).length === 0, "a patrol car only within 250 m, an event within 300 m")
run(1200, () => { hud.feed(idle()); hud.car(car({ marks: [], event: { title: "Ride", x: 0, y: 800 } })) })
check(marks("place").length === 1, "where the running event wants you: from anywhere, also when it is not in the list")
run(1200, () => { hud.feed(idle()); hud.car(car({ marks: [K("event", 0, 790)], event: { title: "Ride", x: 0, y: 800 } })) })
check(marks("place").length === 1, "and once when it is"); run(1500, () => { hud.feed(idle()); hud.car(car({ marks: [] })) })

console.log("Pull over, laws")
const stopEl = layer("stop"), STOP = { text: "PULL OVER", fine: 1180, part: 0.4, laws: ["Speeding 94 in 50", "Ran a red light"] }
check(op(stopEl) === 0, "nothing to stop for: no plate")
for (const [name, msg] of [["driving", idle], ["a chase", chased]]) {
  let ok = true, all3 = 0; const words = { n: "s" + name, text: "Take the next exit" }
  run(1500, () => { hud.feed(msg()); hud.car(car({ ...POW(0, { powersN: 0 }) })) }); stopEl.calls.length = 0
  run(300, () => { hud.feed(msg({ alert: words })); hud.car(car({ stop: STOP, ...POW(0, { powersN: 0 }) })) })
  if (name === "driving") check(op(stopEl) > 0.9 && wrote(stopEl).includes("PULL OVER") && wrote(stopEl).includes("$1,180") && wrote(stopEl).some(w => w.includes("Speeding 94 in 50")), "what to do, what it costs, why")
  hud.car(car({ stop: STOP, ...POW(1, { powersN: 30 }) }))
  run(1200, () => { hud.feed(msg({ alert: words })); hud.car(car({ stop: STOP, ...POW(2, { powersN: 31 }) })); if (!apart()) ok = false; const T = hud.info().top; if (T.stop && T.alert && T.pick) all3++ })
  check(ok && all3 > 5, name + ": plate, picker and words, nothing on top of each other")
  run(1500, () => { hud.feed(msg()); hud.car(car({ ...POW(1, { powersN: 0 }) })) }); check(op(stopEl) === 0, "over: gone")
}
hud.car({ on: false }); run(300, () => { hud.feed(idle()); hud.car(car({ law: { n: 4, text: "Hit a car", seen: true } })) }); check(hud.info().alert === null, "a law that is there in the very first message is no news"); run(3000, () => { hud.feed(idle()); hud.car(car({ law: { n: 4, text: "Hit a car", seen: true } })) })
run(300, () => { hud.feed(idle()); hud.car(car({ law: { n: 5, text: "Ran a red light", seen: true, by: "police" } })) }); check(hud.info().alert === "Ran a red light", "the police saw it: one line at the top")
run(3500, () => { hud.feed(idle()); hud.car(car({ law: { n: 5, text: "Ran a red light", seen: true } })) })
const newsEl = layer("news"); newsEl.calls.length = 0
run(300, () => { hud.feed(idle()); hud.car(car({ law: { n: 6, text: "Drove on the wrong side", seen: false } })) })
check(hud.info().alert === null && op(newsEl) > 0.9 && wrote(newsEl).includes("Drove on the wrong side") && !wrote(newsEl).some(w => /^\+/.test(w)), "nobody saw it: only a dim line above the powers"); run(6000, () => { hud.feed(idle()); hud.car(car({})) })

console.log("Rewards, race, event, a chance")
const L2 = {}
for (const k of ["rewards", "task", "live", "count", "prompt", "purse", "menu"]) L2[k] = layer(k)
const says = (k, ms, o) => { L2[k].calls.length = 0; run(ms, () => mode.feed({ on: true, money: 100, ...o })); return wrote(L2[k]).join(" ") }
run(300, () => mode.feed({ on: true, money: 100 }))
const E1 = { text: "DRIFT", value: 86, unit: "m", money: 25 }, E2 = { text: "NEAR MISS", value: 0.4, unit: "m", money: 9 }, E3 = { text: "AIR TIME", value: 1.4, unit: "s", money: 12 }, E4 = { text: "J-TURN", money: 14 }
const fresh = BeamForSpeedHud.fresh, names = l => l.map(e => e.text).join()
check(names(fresh([E1, E2], [E1, E2, E3], 1)) === "AIR TIME" && names(fresh([E1, E2, E3], [E2, E3, E4], 1)) === "J-TURN", "the newest last") 
check(names(fresh([E2, E1], [E3, E2, E1], 1)) === "AIR TIME" && names(fresh([E3, E2, E1], [E4, E3, E2], 1)) === "J-TURN" && names(fresh([E1], [E3, E2, E1], 2)) === "NEAR MISS,AIR TIME", "or first: found out by itself")
mode.feed({ on: false }); run(100); check(!says("rewards", 100, { rewards: { n: 3, list: [E1], combo: 1 } }).includes("Drift"), "what was paid before the display came up is not shown")
let r_ = says("rewards", 300, { rewards: { n: 4, list: [E1, E3], combo: 1.2 }, money: 112 })
check(r_.includes("Air time") && r_.includes("+$12") && r_.includes("×1.2") && !r_.includes("Drift"), "a new one: what, how much, the combo")
check(!says("purse", 200, { money: 112 }).includes("+"), "and not a second time under the money"); check(says("purse", 200, { money: 512 }).includes("+"), "other money still is")
says("rewards", 5000, {}); check(mode.info().paid === 0, "gone after a few seconds")
mode.feed({ on: false }); run(100); says("rewards", 200, {}); check(says("rewards", 300, { rewards: { n: 9, list: [E4], combo: 1 } }).includes("J-turn"), "life.lua sends the field only when there is something: the first one after a start shows"); says("rewards", 5000, {})
check(says("live", 300, { rewards: { n: 4, list: [], live: { text: "DRIFT", value: 42, unit: "m", part: 0.4 } } }).includes("Drift") && mode.info().live === "DRIFT", "one that is still going on"); run(500, () => mode.feed({ on: true, money: 100 })); check(!mode.info().live, "it goes with it")
const race = { kind: "sprint", title: "SPRINT", text: "Be first", place: 2, of: 2, gap: -1.4, left: 1400, leftText: "1.4 km", part: 0.4, prize: 340 }
r_ = says("task", 300, { race }); r_ = r_.replace(/ /g, ""); check(r_.includes("SPRINT") && r_.includes("$340") && r_.includes("/2") && r_.includes("–") && r_.includes("km"), "the race: place, gap, what is left, the prize"); check(!/quit/i.test(r_), "no way out offered: no line about it")
r_ = says("task", 300, { race: { ...race, quit: { key: "t", part: 0 } } }); check(r_.includes("Hold: quit the race") && r_.includes("T") && r_.includes("SPRINT"), "how to quit, with the key"); check(says("task", 300, { race: { ...race, quit: { key: "t", part: 0.5 } } }).includes("Quitting the race"), "and it says so while the key is held")
check(says("task", 300, { race: { ...race, countdown: 2, quit: { key: "t", part: 0 } } }).includes("Hold: quit"), "during the countdown too"); check(!/quit/i.test(says("task", 300, { race: { ...race, quit: {} } })), "an empty table is nothing")
check(says("count", 300, { race: { ...race, countdown: 2 } }) === "2" && says("count", 300, { race }) .includes("GO"), "3, 2, 1, go"); run(1500, () => mode.feed({ on: true, money: 100, race })); check(!says("count", 200, { race }), "and nothing after it")
says("count", 200, { race: { ...race, countdown: 2 } }); check(!says("count", 200, {}), "called off during the countdown: no GO")
check(says("task", 300, { event: { title: "Bank convoy", text: "Loading", left: 81, part: 0.4, tone: "bad" } }) === "" , "an event has no card in the corner"); check(!says("task", 300, {}), "nothing going on: no plate")
check(says("prompt", 300, { prompt: { text: "Follow and flash to race", key: "n" } }).includes("N") && says("prompt", 300, { prompt: { text: "Stay on him", part: 0.3 } }).includes("Stay on him") && says("prompt", 300, { prompt: "Hold {key} to refuel", can: true }).includes("Hold"), "a chance as a table, with and without a key, and the old text")
const top0 = L2.task.style.top; mode.chase(true); const top1 = L2.task.style.top; mode.chase(false); check(top0 === top1 && parseFloat(top0) >= 88, "it stands below the money, in a chase too")

console.log("Patrol cars, risk, the way the camera looks")
{
  const P = (id, x, y, o) => ({ kind: "patrol", id, x, y, vx: 0, vy: 0, range: 100, sees: false, ...o }), feed = (ms, o) => run(ms, () => { hud.feed(idle()); hud.car(car(o)) }), arcs = r => map.calls.filter(c => c[0] === "arc" && Math.abs(c[3] - r) < 0.6).length
  const last = f => { map.calls.length = 0; f(); return map.calls }
  feed(3000, { marks: [P(1, -9, 90), P(2, 9, 110)] })
  check(marks("place").length === 2 && marks("place").every(m => /^patrol:/.test(m.key)), "two patrol cars side by side stay two, each with its own number")
  const k = (150 - 16) / 120; last(() => feed(112, { marks: [P(1, -9, 90), P(2, 9, 110)] })); check(arcs(100 * k) >= 2 && arcs(100 * k) % 2 === 0, "each with a circle as big as its range")
  last(() => feed(112, { marks: [P(1, -9, 90, { range: 0 }), P(2, 0, 110, { range: 0 })] })); check(arcs(100 * k) === 0, "range 0: no circle")
  const before_ = at("patrol:1"); feed(400, { marks: [P(2, 9, 110), P(1, -9, 90)] }); check(near(angle(at("patrol:1")), angle(before_), 0.01), "another order in the list changes nothing")
  feed(900, { marks: [P(1, 0, 600), P(2, 90, 0, { sees: true })], risk: { text: "Speeding", near: 1 } }); check(marks("place").length === 1 && near(angle(at("patrol:2")), PI / 2, 0.03), "with a risk: the one who sees it")
  feed(900, { marks: [P(1, 0, 600)], risk: { text: "Speeding", near: 0.3 } }); check(marks("place").length === 1, "a risk shows its patrol car however far it is")
  feed(2000, { marks: [P(1, 0, 600)] }); check(marks("place").length === 0, "no risk any more: gone")
  feed(900, { marks: [P(1, 0, 600)], risk: { text: "Speeding", near: 0 } }); check(marks("place").length === 0, "near 0 is no risk")
  feed(300, { marks: [], risk: { near: 1 } }); feed(300, { marks: [{ kind: "patrol", x: 5, y: 5 }], risk: {}, look: 1 }); check(shown, "without any of the new fields")
  { // where he looks
    const fan = h => { last(() => feed(900, { marks: [P(1, 0, 90, { h, fan: 1.2, near: 22 })] })); map.calls.length = 0; feed(112, { marks: [P(1, 0, 90, { h, fan: 1.2, near: 22 })] }); return map.calls.filter(c => c[0] === "arc" && Math.abs(c[3] - 100 * k) < 0.6).pop() }, f = fan(0), g = fan(PI / 2)
    check(f && near(f[5] - f[4], 2.4, 0.01) && near(angle((f[4] + f[5]) / 2), angle(-PI / 2), 0.02) && near(angle((g[4] + g[5]) / 2), angle(0), 0.02), "a fan the way he looks, and it turns with him")
    check(map.calls.some(c => c[0] === "arc" && near(c[3], 22 * k, 0.6)), "a small round behind his back")
  }
  const cone = look => { feed(600, { marks: [], look }); map.calls.length = 0; feed(112, { marks: [], look }); const n = map.calls.findIndex(c => c[0] === "drawImage" && c[1].key && c[1].key.startsWith("cone")); return n < 0 ? null : map.calls.slice(0, n).filter(c => c[0] === "rotate").pop()[1] }
  check(near(angle(cone(1.2)), 1.2, 0.01) && near(angle(cone(-3.1)), -3.1, 0.01) && cone(undefined) === null, "the cone points where the camera looks, also across the back; no direction, no cone")
}
{ // one clock
  const { Clock, take, put } = PoliceChaseHud, c = Clock(); c(1, 5000); check(near(c(1.05, 5080), 5050, 1) && near(c(1.1, 5100), 5100, 1) && c(undefined, 7) === 7, "a late message counts from when it was sent")
  const o = {}; for (let t = 0; t <= 200; t += 50) take(o, { x: t * 0.05, y: 0, vx: 50, vy: 0 }, t, t, 1); put(o, 240, 0.016); check(near(o.sx, 12, 0.01), "between messages it drives on")
  const a = {}; for (let t = 0; t <= 400; t += 50) take(a, { x: -t * 0.01, y: 0, h: PI / 2, v: 10 }, t, t, 1), put(a, t, 0.05); put(a, 420, 0.016); check(near(a.sx, -4.2, 0.05), "a car that reverses goes backwards on the map")
}
{
  await import("node:fs"); new Function(readFileSync(join(here, "../policecommand/ui/modules/apps/BeamForSpeedHud/result.js"), "utf8"))()
  const S = BeamForSpeedResult.sort, R = (name, value, note) => ({ name, value, note }), names = l => l.map(r => r.name).join()
  let r = S({ how: "escaped", money: 90, rows: [R("Laws broken", 31), R("Near misses", 4), R("Time", "3:00")], groups: [{ name: "Driving", rows: [R("Time", "3:00"), R("Top speed", "200 km/h", "New record")] }, { name: "Laws broken", rows: [R("Speeding", 9)] }] })
  check(names(r.main) === "Time,Top speed,Laws broken" && r.main[1].best && !r.main[1].note, "escaped: time and top speed first, then what is sent")
  check(names([].concat(...r.lines)) === "Near misses,Speeding", "nothing is said twice")
  r = S({ how: "fined", money: -180, rows: [R("Fine", "$180"), R("Laws broken", "1")], groups: [{ name: "Laws broken", rows: [R("Speeding", "1", "94 in 50")] }] }); check(r.main.length === 0 && r.say === "Speeding 94 in 50" && r.lines.length === 0, "fined: only the reason")
  r = S({ how: "race", money: 0, groups: { 1: { name: "Too late", rows: {} } }, rows: { 1: R("Rival", "Vik"), 2: R("Time", "0:40") } }); check(names(r.main) === "Time" && r.say === "Too late" && names(r.lines[0]) === "Rival", "race: Lua tables too")
  r = S({}); check(!r.main.length && !r.lines.length && r.say === "", "nothing sent")
  r = S({ how: "escaped", groups: Array.from({ length: 7 }, (_, i) => ({ name: "G" + i, rows: Array.from({ length: 9 }, (_, k) => R(i + "x" + k, k + 1, i === 6 && k === 8 ? "New record" : "")) })) }); check(r.lines.length === 4 && r.lines.every(l => l.length <= 5) && r.lines.some(l => l.some(c => c.best)), "never more than four grey lines, and a record is among them")
}
console.log("Round L: speed over ground, laws, hideouts, the heavy one, the phone, freeplay")
{
  const num = ms => { dial.calls.length = 0; run(ms || 200, () => { hud.feed(idle({ me: me({ v: 20 }) })); hud.car(car({ v: 20 })) }); return dial.calls.filter(c => c[0] === "fillText" && c[3] === 249).map(c => c[1]).slice(-2).join("") }
  for (let i = 0; i < 12; i++) { hud.streams({ engineInfo: [800, 7000, 0, 0, 3000, 2], electrics: { wheelspeed: 70, airspeed: 10 } }); run(50, () => { hud.feed(idle()); hud.car(car({ v: 20 })) }) }
  dial.calls.length = 0; hud.streams({ electrics: { wheelspeed: 70, airspeed: 11 } }); run(32, () => {}); check(dial.calls.filter(c => c[0] === "fillText" && c[3] === 249).map(c => c[1]).slice(-2).join("") === "40", "the wheels spin at 252 km/h, the car drives 40: it says 40")
  hud.streams({ electrics: { wheelspeed: 70 } }); num(900); run(900, () => { hud.feed(idle()); hud.car(car({ v: 21 })) }); dial.calls.length = 0; hud.units("imperial"); run(100, () => { hud.feed(idle()); hud.car(car({ v: 21 })) }); hud.units("metric")
  check(dial.calls.filter(c => c[0] === "fillText" && c[3] === 249).map(c => c[1]).slice(0, 2).join("") === "47", "without the game's own speed: the one of the mode, 21 m/s are 47 mph")
  const words = layer("alert"), law = (n, o) => { run(3500, () => { hud.feed(idle()); hud.car(car({ law: { n: n - 1, text: "x" } })) }); words.calls.length = 0; run(300, () => { hud.feed(idle()); hud.car(car({ law: { n, text: "Speeding", ...o } })) }); return hud.info().alert ? wrote(words) : null }
  check(/Police saw it/.test(law(100, { seen: true, by: "police" })) && /Somebody called it in/.test(law(102, { by: "witness" })) && law(104, { seen: false }) === null && law(106, { seen: true }) === null, "police, a witness, nobody")
  const H = (x, y, o) => ({ kind: "hideout", x, y, r: 40, asked: true, ...o }), feed = (ms, marks_) => run(ms, () => { hud.feed({ ...chased(), st: "searching", esc: 0.4, escIn: 31 }); hud.car(car({ marks: marks_ })) })
  feed(1500, [H(0, 1200), H(700, 0)]); check(marks("place").length === 2 && marks("place").some(m => m.alpha > 0.85), "hideouts show from 1200 m, the nearest one clearly")
  heat.calls.length = 0; feed(600, [H(5, 5, { inside: true }), H(700, 0)]); check(/LAYING LOW/.test(wrote(heat)) && marks("place").length === 1, "inside: laying low, and no mark for the place one stands on")
  heat.calls.length = 0; run(600, () => { hud.feed(chased()); hud.car(car({ marks: [H(5, 5, { inside: true })] })) }); check(!/LAYING LOW/.test(wrote(heat)), "seen there: it does not help")
  run(900, () => { hud.feed(chased({ units: [U(12, 0, 200, { ram: true })], warn: [{ k: "rammer", l: 0.3, a: 0, d: 200, id: 12 }] })); hud.car(car()) }); const seen = marks("danger").length + marks("cop").length; run(900, () => { hud.feed(chased({ units: [U(12, 0, 20, { ram: true })] })); hud.car(car()) }); check(marks("cop").length === 0, "the heavy one from ahead has no mark on the circle, also when it is there")
  // the phone
  const PH = o => ({ title: "Phone", time: "14:05", rows: [{ text: "Mechanic", icon: "mechanic" }, { text: "Fuel", icon: "fuel", off: true }, { text: "Map", icon: "nothing like that" }], at: 1, hold: 0, use: "t", key: "o", ...o }), M = (ms, o) => run(ms, () => { hud.feed(idle()); mode.feed({ on: true, money: 5, prompt: "Hold {key} to refuel", can: true, ...o }) }), up = () => mode.info().phone
  M(300, {}); check(up().up === 0, "no phone, nothing there"); M(900, { phone: PH() }); check(up().up === 1 && up().at === 1, "it comes up"); M(60, { phone: PH({ at: 3 }) }); check(up().at === 3 && up().hold === 0, "the next row")
  M(60, { phone: PH({ at: 3, hold: 0.5 }) }); check(up().hold > 0 && up().hold <= 0.5, "held: the row fills"); M(60, { phone: PH({ say: "Mechanic: on my way" }) }); check(up().call, "a call"); M(5000, { phone: PH({ say: "Mechanic: on my way" }) }); check(!up().call && up().up === 1, "after some seconds the list is back"); M(1200, {}); check(up().up === 0, "put away")
  M(600, { fade: 1 }); check(mode.info().dark === 1, "black"); run(12000, () => {}); check(mode.info().dark === 0, "nobody is left in the dark when the messages stop")
  const purse = made.filter(e => e.tag === "canvas" && e.calls.some(c => c[0] === "fillText" && c[1] === "$")); purse.forEach(e => { e.calls.length = 0 }); M(300, { free: true, money: 1000000, menu: { title: "REPAIR", rows: [{ name: "tyres", price: 180, can: true }] } }); check(purse.length > 0 && !made.some(e => e.calls.some(c => c[0] === "fillText" && c[1] === "$" && false)) && purse.every(e => !e.calls.some(c => c[0] === "fillText" && c[1] === "$")), "freeplay: no money, no prices")
  const N = BeamForSpeedResult.noMoney({ money: 90, rows: [{ name: "Fine", value: "$180" }, { name: "Time", value: "3:00", note: "+$20" }], groups: [{ name: "Costs", rows: [{ name: "Tow", value: "-$5" }] }], best: {} }); check(N.money === null && N.rows.length === 1 && N.rows[0].note === "" && N.groups[0].name === "", "and none on the page with the result")
  mode.feed({ on: true, money: 5 }); run(300, () => { hud.feed(idle()); hud.car(car()) })
}
console.log("After an escape")
{
  const quiet = console.error; console.error = () => {}
  const before = hud.info().faults, alive = f => { let n = 0; for (let v = 20; v < 60; v += 4) { made.forEach(e => { e.calls.length = 0 }); hud.streams({ electrics: { airspeed: v, wheelspeed: v } }); run(100, f); n += made.some(e => e.calls.length > 0) } return n > 7 }
  const wild = () => car({ v: 48, risk: { text: "Speeding", near: 1 }, marks: [] })
  const roads_ = { me: { x: 0, y: 0, h: 0, v: 48 } }
  run(1200, () => { hud.feed(chased()); hud.car(wild()) })
  hud.feed({ on: false, how: "escaped", t: 90, top: 5, down: 1 }); run(1500, () => hud.car(wild()))
  check(hud.info().faults === before, "away, and still speeding: every frame of the final screen is drawn")
  run(6500, () => { hud.feed(idle()); hud.car(wild()) }); const moves = alive(() => { hud.feed(idle()); hud.car(wild()) })
  check(hud.info().shown && !hud.info().ending && moves && hud.info().faults === before, "then the drive goes on")
  // whatever breaks in a drawing: the picture goes on
  const all_ = made.filter(e => e.tag === "canvas").map(e => e.getContext()); all_.forEach(c => { c.save = () => { throw new Error("test") }; c.fillText = c.save })
  const was = hud.info().faults; alive(() => { hud.feed(idle()); hud.car(wild()) }); all_.forEach(c => { delete c.save; delete c.fillText })
  run(300, () => { hud.feed(idle()); hud.car(car()) })
  check(alive(() => { hud.feed(idle()); hud.car(car()) }) && hud.info().faults > was, `a drawing that fails (${hud.info().faults - was} times) does not stop it`)
  console.error = quiet
}
const faultsBefore = hud.info().faults
console.log("Nonsense")
let error = null
const odd = [{}, [], null, 0, "x", undefined, { 1: {} }, { 1: null }, [null], [{}], true, -1, 1e9]
try {
  for (const v of odd) for (const k of ["units", "warn", "blocks", "news", "count", "heat", "route", "air", "threat", "zap", "search", "radio", "alert", "cond", "me", "lookout"]) { hud.feed({ ...chase(), [k]: v }); run(32) }
  for (const v of odd) for (const k of ["nitro", "fuel", "lamps", "tyres", "parts", "marks", "route", "powers", "powersKey", "powersN", "powersNextKey", "guide", "fx", "alert", "arrows", "job", "menu", "prompt", "progress", "money", "fade", "rewards", "race", "event", "stop", "law", "phone", "v", "free"]) { const d = { ...car(), [k]: v }; hud.car(d); mode.feed(d); hud.feed(idle()); run(32) }
  for (const v of odd) for (const [a, k] of [["rewards", "n"], ["rewards", "list"], ["rewards", "live"], ["rewards", "combo"], ["race", "countdown"], ["race", "gap"], ["race", "part"], ["race", "text"], ["event", "left"], ["event", "part"], ["event", "x"], ["stop", "laws"], ["stop", "fine"], ["stop", "part"], ["prompt", "text"], ["prompt", "key"], ["law", "n"], ["phone", "rows"], ["phone", "at"], ["phone", "say"], ["phone", "hold"], ["phone", "use"]]) { const d = { ...car(), [a]: { title: "T", text: "x", n: 1e6, ...(k === "x" ? { y: 1 } : {}), [k]: v } }; hud.car(d); mode.feed(d); hud.feed(idle()); run(32) }
  for (const v of odd) { hud.streams(v); hud.streams({ engineInfo: v, electrics: v }); hud.roads(v); run(32) }
} catch (e) { error = e }
check(hud.info().faults === faultsBefore, "and no drawing fails on it: " + (hud.info().faults - faultsBefore))
check(!error, "whatever comes in, it goes on" + (error ? ": " + error.stack.split("\n").slice(0, 4).join(" ") : ""))
console.log(`${all} checks, ${failed} failed`)
process.exit(failed ? 1 : 0)
