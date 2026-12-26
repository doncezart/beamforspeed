// Round W without a browser: the panel beside a racer's car, the money transport, running rewards, points, the wish of the police that moves to the side,
// the detector. Run: node dev_tests/hud_w_test.mjs
import { readFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"
let clock = 1000, frames = [], all = 0, failed = 0
const check = (ok, text) => { all++; if (!ok) failed++; console.log((ok ? "  ok    " : "  FAIL  ") + text) }
const made = []
function element(tag) {
  const calls = []
  const c = new Proxy({ canvas: null }, { get: (t, k) => k in t ? t[k] : k === "measureText" ? s => ({ width: String(s).length * 9 }) : k === "createRadialGradient" || k === "createLinearGradient" ? (...a) => { if (a.some(v => !(v === v))) throw new Error("not a number in a gradient"); return { addColorStop() {} } }
    : (...a) => { for (const v of a) if (typeof v === "number" && v !== v || v === undefined && k !== "clearRect") throw new Error("not a number in " + String(k)); if (k === "clearRect") calls.length = 0; calls.push([k, ...a]) }, set: (t, k, v) => { t[k] = v; return true }, has: () => true })
  const el = { tag, style: {}, children: [], appendChild(e) { this.children.push(e) }, insertBefore() {}, remove() {}, getContext: () => c, calls, clientWidth: 1920, clientHeight: 1080, width: 1, height: 1 }
  made.push(el); return el
}
globalThis.window = globalThis
globalThis.document = { createElement: element, fonts: null, body: null }
globalThis.Path2D = class { moveTo() {} lineTo() {} }
globalThis.addEventListener = globalThis.removeEventListener = () => {}
globalThis.requestAnimationFrame = f => frames.push(f); globalThis.cancelAnimationFrame = () => {}
Object.defineProperty(globalThis, "performance", { value: { now: () => clock }, configurable: true })
const base = join(dirname(fileURLToPath(import.meta.url)), "../policecommand/ui/modules/apps/")
for (const f of ["BeamForSpeedStyle/style.js", "BeamForSpeedHud/hud.js", "BeamForSpeedHud/result.js", "PoliceChaseHud/hud.js"]) new Function(readFileSync(join(base, f), "utf8"))()
const Z = BeamForSpeedStyle, hud = BeamForSpeedHud.create(element("div"), {}), big = PoliceChaseHud.create(element("div"), { now: () => clock })
const part = n => made.find(e => e.part === n), words = n => part(n).calls.filter(c => c[0] === "fillText").map(c => c[1]).join("")
const run = (ms, data, each) => { for (let t = 0; t < ms; t += 16) { clock += 16; if (each) each(t); if (data && t % 64 === 0) data(t); const f = frames; frames = []; f.forEach(g => g()) } }
const msg = o => ({ on: true, money: 1250, nitro: {}, fuel: {}, marks: [], ...o })

console.log("Points and dollars")
check(Z.sum(1250) === "$1,250" && Z.sum(-350) === "-$350" && Z.sum(25, true) === "+$25" && Z.sums("a $1,250 b") === "a $1,250 b", "career: dollars")
Z.unit("points")
check(Z.sum(1250) === "1,250 pts" && Z.sum(-350) === "-350 pts" && Z.sum(25, true) === "+25 pts", "freeplay: points")
check(Z.sums("You lost: -$1,250, race on for $30.") === "You lost: -1,250 pts, race on for 30 pts." && Z.sums("$4.5 a litre") === "4.5 pts a litre" && Z.sums(12) === 12, "in the sentences of others too")
run(200, () => hud.feed(msg({ free: true, unit: "points", money: -350, race: { title: "SPRINT", prize: 340, part: 0.2 }, prompt: { text: "{key}: refuel, $48", key: "T" } })))
run(2500, () => hud.feed(msg({ free: true, unit: "points", money: -350, race: { title: "SPRINT", prize: 340, part: 0.2 }, prompt: { text: "{key}: refuel, $48", key: "T" } })))
check(words("purse").includes("-350") && words("purse").includes("PTS") && !["purse", "task", "prompt"].some(n => words(n).includes("$")) && words("task").includes("340") && words("prompt").includes("48 pts"), "purse, card and prompt without a dollar: " + words("purse") + " | " + words("prompt"))
run(300, () => hud.feed(msg({ free: true, money: 0 })))
check(part("purse").style.display === "none", "freeplay without points: no sum, as before")
run(2500, () => hud.feed(msg({ money: 1250 }))); check(words("purse").includes("$") && words("purse").includes("1,250"), "back in the career: dollars")
Z.unit("points"); const p = BeamForSpeedResult.sort(BeamForSpeedResult.inPoints({ how: "race", money: 412, rows: [{ name: "Prize", value: "$412" }, { name: "Damage", value: "$1,300", note: "record $5" }], groups: [] })); Z.unit("$")
check(!JSON.stringify(p).includes("$") && JSON.stringify(p).includes("1,300 pts") && !JSON.stringify(p).includes('"412'), "the page with the result: the rows in points, the prize not said twice")

console.log("The panel above his car")
const card = { id: "7", name: "Bastion", style: "Reckless", his: { hp: 412, weight: 1480, top: 268, sprint: 4.3 }, mine: { hp: 356, weight: 1610, top: 251, sprint: 5.2 }, go: "Race him", goKey: "t", kind: "Any race", kindKey: "u" }
const pose = (how, x, y, m) => hud.pose([1, 0, 0, 0, 0, 0, 0, how, x, y, m]), R = () => hud.info().rival
run(500, () => hud.feed(msg({ card })), () => hud.pose([1, 0, 0, 0, 0, 0, 0])); check(!R().on, "a card without a place: nothing")
run(500, () => hud.feed(msg({ card })), () => pose(1, 0.5, 0.42, 20))
check(R().up === 1 && ["BASTION", "Reckless", "faster than you", "412", "356", "Race him", "Any race"].every(w => words("rival").includes(w)), "there, with his values and yours")
let off_ = 0, out_ = 0
for (const x of [0.2, 0.3, 0.45, 0.5, 0.55, 0.8]) for (const y of [0.3, 0.42, 0.7]) { run(700, () => hud.feed(msg({ card })), () => pose(1, x, y, 14)); const r = R(); off_ = Math.max(off_, Math.abs(r.x + r.w / 2 - x * 1920), Math.abs(r.y + r.h + 16 - y * 1080)) }
check(off_ < 1, `right above his roof wherever he is: ${off_.toFixed(1)} points off at most`)
for (const x of [0.02, 0.98]) for (const y of [0.05, 0.99]) { run(700, () => hud.feed(msg({ card })), () => pose(1, x, y, 14)); const r = R(); if (r.x < 48 || r.x + r.w > 1920 - 48 || r.y < 80 || r.y + r.h > 1080) out_++ }
check(!out_, "at the edges of the picture it stays inside")
run(700, () => hud.feed(msg({ card })), () => pose(1, 0.5, 0.42, 55)); check(R().big < 0.8 && R().big >= 0.7, "far away: smaller, " + R().big.toFixed(2)); run(700, () => hud.feed(msg({ card })), () => pose(1, 0.5, 0.42, 10)); check(R().big > 0.99, "close: full size")
let jerk = 0, was = null; const seedy = t => ((t * 7919) % 13) / 13 - 0.5
run(4000, () => hud.feed(msg({ card })), t => { pose(1, 0.6 + seedy(t) * 0.004, 0.42, 20); if (t > 1000) { if (was) jerk = Math.max(jerk, Math.abs(R().x - was)); was = R().x } }); check(jerk < 2, "his car shakes by 8 points: the panel by " + jerk.toFixed(1) + " a picture")
run(200, () => hud.feed(msg({ card })), () => pose(2, 0, 0.4, 5)); run(900, () => hud.feed(msg({ card })), () => pose(2, 0, 0.4, 5)); check(Math.abs(R().x - 48) < 1, "behind you: at the edge on his side")
run(400, () => hud.feed(msg({ card, race: { title: "SPRINT", countdown: 3 } })), () => pose(1, 0.5, 0.42, 20)); check(!R().on, "the countdown begins: gone, whatever is sent")
run(400, () => hud.feed(msg({ card })), () => pose(1, 0.5, 0.42, 20)); run(300, () => hud.feed(msg({}))); check(!R().on, "no card: gone")

console.log("Money transport and running rewards")
const target = { name: "Bank van", tier: 2, tiers: 4, reward: { lo: 8400, hi: 14200 }, guards: "2 cars", armour: 0.6, heat: 4, how: "Ram it until the doors open", near: 0.8 }
run(600, () => hud.feed(msg({ target }))); const van = words("target")
check(["BANK VAN", "$8,400", "14,200", "Armour", "2 cars", "Heat", "Ram it until"].every(w => van.includes(w)), "the card: " + van)
run(300, () => hud.feed(msg({ target: { name: "Van" } }))); check(words("target").includes("VAN"), "only a name: no error")
run(500, () => hud.feed(msg({}))); check(part("target").style.display === "none", "gone when he is away")
const items = [{ id: "a", name: "HIGH SPEED", value: 24, live: true }, { id: "b", name: "WRONG WAY", value: 12, live: true }]
run(600, () => hud.feed(msg({ rewards: { n: 0, list: [], mult: 2.4, chain: 0.6, items, live: { text: "DRIFT", value: 3 } } })))
check(["2.4", "×", "High speed", "+$24", "Wrong way"].every(w => words("combo").includes(w)) && part("live").style.display === "none", "the row: " + words("combo") + ", and not the old line as well")
run(600, () => hud.feed(msg({ rewards: { n: 0, list: [], live: { text: "DRIFT", value: 3 } } }))); check(part("combo").style.display === "none" && words("live").includes("Drift"), "the row is over: gone; the old line still works")

console.log("Pull over")
const me = v => ({ x: 0, y: 0, h: 0, v, vx: 0, vy: v }), police = v => ({ v: 1, on: true, t: 9, st: "pursuit", me: me(v), units: [], blocks: [], news: [], warn: [], count: {}, heat: { l: 1, p: 0.2, top: 1, n: "x" } })
const stop = { text: "PULL OVER", fine: 180, part: 0, laws: ["Speeding 94 in 50"] }, drive = (ms, v, o) => run(ms, t => { big.feed(police(typeof v === "function" ? v(t) : v)); big.car(msg({ v: typeof v === "function" ? v(t) : v, stop, ...o })) }), top = () => big.info().top, aside = () => big.info().aside
drive(300, 30, { stop: undefined }); drive(2000, 30); check(top().stop && !aside(), "2 s: in the middle")
drive(1700, 30); check(!top().stop && aside().k === 1 && aside().opacity < 0.8, "he drives on: at the side, dim")
drive(1200, t => Math.max(0, 30 - t / 1000 * 9)); check(aside().awake > 0.8 && aside().opacity > 0.9, "he brakes hard after all: it wakes up"); drive(500, 30, { stop: undefined }); check(!aside() && !top().stop, "over: gone")
drive(5000, t => Math.max(0, 30 - t / 1000 * 6)); check(top().stop && !aside(), "he obeys at once: it stays in the middle"); drive(500, 0, { stop: undefined })
drive(900, 30, { stop: { ...stop, phase: "aside" } }); check(aside() && aside().k === 1, "phase = aside: at once"); drive(600, 30, { stop: undefined })

console.log("Detector")
const detector = { kind: "laser", level: 0.8, left: 3.2, speed: 174, limit: 90, text: "Slow down" }
drive(500, 48, { stop: undefined, detector }); check(["LASER", "Slow down", "90 km/h", "4"].every(w => words("detector").includes(w)), "what it says: " + words("detector"))
drive(800, 48, { detector, alert: { n: 5, text: "Speed check", tone: "bad" } }); const T = top(), rows = [T.heat, T.chase, T.detector, T.stop, T.alert].filter(Boolean)
check(T.detector && T.stop && T.alert && rows.every((r, i) => !i || r[0] >= rows[i - 1][1]), "heat, detector, wish of the police and alert do not lie on each other: " + rows.map(r => r.map(Math.round).join("-")).join(", "))
big.units("imperial"); drive(300, 48, { stop: undefined, detector }); check(words("detector").includes("56 mph"), "in miles"); drive(500, 48, { stop: undefined }); check(!top().detector, "gone")
check(big.info().faults === 0 || !big.info().faults || !big.info().faults.length, "no drawing failed: " + JSON.stringify(big.info().faults))
console.log(all + " checks, " + failed + " failed")
process.exit(failed ? 1 : 0)
